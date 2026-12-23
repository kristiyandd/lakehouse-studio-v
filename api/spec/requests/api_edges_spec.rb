# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe "API edges" do
  let(:user) { create(:user) }
  let(:source) { create(:source, user_id: user.id) }
  let(:origin) { SignIn::ORIGIN }
  let(:csv) { "external_id,ordered_at,customer_email,amount,currency\nE-1,2026-01-02,a@b.co,1.00,EUR\n" }

  describe "sessions" do
    it "refuses a wrong password and shows the signed-in user" do
      post "/api/v1/session", params: { email: user.email, password: "wrong-password-123" }, as: :json, headers: origin
      expect(response).to have_http_status(:unauthorized)

      sign_in(user)
      get "/api/v1/session"
      expect(response.parsed_body["user"]).to eq("id" => user.id, "email" => user.email)
    end

    it "limits sign-in per account and, more loosely, per address, without the email in the cache key" do
      keys = []
      allow(Api::V1::SessionsController.cache_store).to receive(:increment) do |key, *|
        keys << key
        nil
      end
      [" Ann@B.co ", "ann@b.co"].each do |email|
        post "/api/v1/session", params: { email:, password: "wrong-password-123" }, as: :json, headers: origin
      end

      expect(keys.size).to eq(4)
      account = keys.grep(/:account:/).uniq
      expect(account.size).to eq(1)
      expect(account.sole).to match(%r{\Arate-limit:api/v1/sessions:account:\h{64}\z})
      expect(keys.grep(/:address:/).uniq).to eq(["rate-limit:api/v1/sessions:address:127.0.0.1"])
    end

    it "ends a session that sat idle too long, even if the cookie is replayed" do
      sign_in(user)
      session = Identity::Session.sole
      travel(Identity::Authenticator::IDLE_LIMIT + 1.minute) do
        expect(Identity::Authenticator.resume(session.id)).to be_nil
      end
      expect(Identity::Session.count).to eq(0)
    end
  end

  describe "with a session" do
    before { sign_in(user) }

    it "counts uploads per user, so people behind one address do not share a limit" do
      store = Api::V1::ImportsController.cache_store
      allow(store).to receive(:increment).and_call_original
      upload(source, csv)
      expect(store).to have_received(:increment).with("rate-limit:api/v1/imports:#{user.id}", 1, expires_in: 1.minute)
    end

    it "refuses a second source with the same name in another case" do
      post "/api/v1/sources", params: { name: source.name.upcase }, as: :json, headers: origin
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["details"]).to have_key("name")
    end

    it "lists sources with their import count" do
      upload(source, csv)
      get "/api/v1/sources"
      expect(response.parsed_body["sources"].first).to include("name" => source.name, "imports_count" => 1)
    end

    it "refuses an empty file, a missing file and a file over the limit" do
      upload(source, "")
      expect(response).to have_http_status(:unprocessable_content)

      post "/api/v1/sources/#{source.id}/imports", params: {}, headers: origin
      expect(response).to have_http_status(:unprocessable_content)

      stub_const("Imports::Upload::MAX_BYTES", 10)
      upload(source, csv)
      expect(response).to have_http_status(:content_too_large)
    end

    it "refuses writes without the app's Origin and bodies that are neither JSON nor multipart" do
      post "/api/v1/sources", params: { name: "X" }, as: :json
      expect(response).to have_http_status(:forbidden)

      form = origin.merge("CONTENT_TYPE" => "application/x-www-form-urlencoded")
      post("/api/v1/sources", params: "name=X", headers: form)
      expect(response).to have_http_status(:unsupported_media_type)
    end

    it "inspects an open import again once another import of the source is applied" do
      perform_enqueued_jobs { upload(source, csv) }
      first = response.parsed_body["id"]
      perform_enqueued_jobs { upload(source, csv.sub("E-1,", "E-1, "), name: "copy.csv") }
      second = response.parsed_body["id"]
      perform_enqueued_jobs { post "/api/v1/imports/#{first}/apply", headers: origin }
      perform_enqueued_jobs { post "/api/v1/imports/#{second}/apply", headers: origin }
      get "/api/v1/imports/#{second}"
      expect(response.parsed_body).to include("status" => "done")
      expect(response.parsed_body["counts"]).to include("to_create" => 0, "created" => 0, "unchanged" => 1)
    end

    it "refuses a body over the limit before reading it" do
      headers = origin.merge("CONTENT_LENGTH" => (60 * 1024 * 1024).to_s, "CONTENT_TYPE" => "multipart/form-data")
      post("/api/v1/sources/#{source.id}/imports", params: "x", headers:)
      expect(response).to have_http_status(:content_too_large)
    end

    it "fails a file whose quoting breaks part way instead of offering it for apply" do
      perform_enqueued_jobs { upload(source, "#{csv}E-2,\"2026-01-03,a@b.co,2.00,EUR\n") }
      get "/api/v1/imports/#{response.parsed_body["id"]}"
      expect(response.parsed_body).to include("status" => "failed")
      expect(response.parsed_body["error"]).to include("line 3")
    end

    it "pages imports by keyset and refuses a cursor that is not a number" do
      stub_const("Imports::Catalog::PAGE", 1)
      upload(source, csv)
      upload(source, "#{csv}E-2,2026-01-03,a@b.co,2.00,EUR\n", name: "b.csv")
      get "/api/v1/imports", params: { source_id: source.id }
      first = response.parsed_body
      expect(first["imports"].size).to eq(1)

      get "/api/v1/imports", params: { cursor: first["next_cursor"] }
      expect(response.parsed_body["imports"].pluck("filename")).to eq(["orders.csv"])

      get "/api/v1/imports", params: { cursor: "1 OR 1=1" }
      expect(response.parsed_body).to eq("error" => "Invalid parameter", "details" => { "param" => "cursor" })
    end

    it "filters rows by status and refuses actions outside review" do
      perform_enqueued_jobs { upload(source, "#{csv}E-2,2026-01-03,broken,2.00,EUR\n") }
      id = response.parsed_body["id"]
      get "/api/v1/imports/#{id}/rows", params: { status: "rejected" }
      expect(response.parsed_body["rows"]).to contain_exactly(include("line" => 3, "status" => "rejected"))

      post "/api/v1/imports/#{id}/resolutions", params: { date_order: "ydm" }, as: :json, headers: origin
      expect(response).to have_http_status(:unprocessable_content)

      perform_enqueued_jobs { post "/api/v1/imports/#{id}/apply", headers: origin }
      post "/api/v1/imports/#{id}/apply", headers: origin
      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body["error"]).to eq("The import is not ready to apply")
    end

    it "names the bad query parameter instead of guessing at it" do
      perform_enqueued_jobs { upload(source, csv) }
      id = response.parsed_body["id"]
      bad = [["/api/v1/imports", { source_id: "abc" }, "source_id"], ["/api/v1/orders", { cursor: "9" * 20 }, "cursor"],
             ["/api/v1/imports/#{id}/rows", { status: "bogus" }, "status"],
             ["/api/v1/imports/#{id}/rows", { cursor: "99999999999" }, "cursor"],
             ["/api/v1/imports/#{id}abc", {}, "id"]]
      answers = Prosopite.pause do
        bad.map do |path, params, _|
          get(path, params:)
          [response.status, response.parsed_body]
        end
      end
      named = bad.map { |*, param| [422, { "error" => "Invalid parameter", "details" => { "param" => param } }] }
      expect(answers).to eq(named)
    end

    it "refuses a binary behind a UTF-16 byte order mark" do
      post "/api/v1/sources/#{source.id}/imports", headers: origin, params: {
        file: Rack::Test::UploadedFile.new(StringIO.new("\xFF\xFE%PDF-1.7".b), "text/csv", original_filename: "a.csv")
      }
      expect(response).to have_http_status(:unsupported_media_type)
    end

    it "accepts a file the browser labels as tab-separated" do
      upload(source, csv.tr(",", "\t"), name: "orders.tsv", type: "text/tab-separated-values")
      expect(response).to have_http_status(:accepted)
    end

    it "filters orders by source and pages them" do
      stub_const("Records::Catalog::PAGE", 1)
      perform_enqueued_jobs { upload(source, "#{csv}E-2,2026-01-03,a@b.co,2.00,EUR\n") }
      perform_enqueued_jobs { post "/api/v1/imports/#{response.parsed_body["id"]}/apply", headers: origin }
      get "/api/v1/orders", params: { source_id: source.id }
      page = response.parsed_body
      get "/api/v1/orders", params: { source_id: source.id, cursor: page["next_cursor"] }
      expect((page["orders"] + response.parsed_body["orders"]).pluck("external_id")).to eq(%w[E-2 E-1])
    end
  end
end
