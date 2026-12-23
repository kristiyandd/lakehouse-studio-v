# typed: false
# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "Imports" do
  let(:user) { create(:user) }
  let(:owned) { create(:source, user_id: user.id) }
  let(:origin) { SignIn::ORIGIN["Origin"] }
  let(:csv) { "external_id;ordered_at;customer_email;amount;currency\nE-1;03/04/2026;a@b.co;1,50;EUR\n" }
  let(:inspected) do
    perform_enqueued_jobs { upload(owned, csv) }
    response.parsed_body["id"]
  end

  before { sign_in(user) }

  path "/api/v1/imports" do
    get "List imports, newest first" do
      produces "application/json"
      parameter name: :source_id, in: :query, type: :integer, required: false
      parameter name: :cursor, in: :query, type: :string, required: false

      response "200", "a page of imports" do
        schema OpenapiSchemas.ref("ImportsPage")
        let(:source_id) { inspected && owned.id }

        run_test!
      end

      response "422", "a parameter is not an id" do
        schema OpenapiSchemas.ref("ApiError")
        let(:cursor) { "1 OR 1=1" }

        run_test!
      end
    end
  end

  path "/api/v1/imports/{id}" do
    get "Show an import" do
      produces "application/json"
      parameter name: :id, in: :path, type: :integer

      response "200", "the import, with its dialect and counts" do
        schema OpenapiSchemas.ref("Import")
        let(:id) { inspected }

        run_test!
      end

      response "404", "not this user's import" do
        schema OpenapiSchemas.ref("ApiError")
        let(:id) { 999_999_999 }

        run_test!
      end
    end
  end

  path "/api/v1/sources/{source_id}/imports" do
    post "Upload a CSV" do
      consumes "multipart/form-data"
      produces "application/json"
      parameter name: :source_id, in: :path, type: :integer
      parameter name: :origin, in: :header, type: :string, required: true
      parameter name: :file, in: :formData, type: :file, required: true

      let(:source_id) { owned.id }

      response "202", "accepted and queued for inspection" do
        schema OpenapiSchemas.ref("Import")
        let(:file) { Rack::Test::UploadedFile.new(StringIO.new(csv), "text/csv", original_filename: "a.csv") }

        run_test!
      end

      response "415", "not a text file" do
        schema OpenapiSchemas.ref("ApiError")
        let(:file) { Rack::Test::UploadedFile.new(StringIO.new("%PDF-1.7"), "application/pdf", original_filename: "a.pdf") }

        run_test!
      end
    end
  end
end
