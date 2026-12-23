# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Import integrity" do
  let(:user) { create(:user) }
  let(:source) { create(:source, user_id: user.id) }
  let(:origin) { SignIn::ORIGIN }
  let(:file) do
    head = "external_id,ordered_at,customer_email,amount,currency\n"
    { older: "#{head}E-1,2026-01-02,a@b.co,1.00,EUR\n", newer: "#{head}E-1,2026-01-02,a@b.co,2.00,EUR\n",
      open_date: "#{head}E-1,03/04/2026,a@b.co,1.00,EUR\n", two_questions: "#{head}E-1,03/04/2026,a@b.co,1.234,EUR\n" }
  end
  let(:apply_upload) do
    lambda do |text, name|
      perform_enqueued_jobs { upload(source, text, name:) }
      id = response.parsed_body["id"]
      perform_enqueued_jobs { post "/api/v1/imports/#{id}/apply", headers: origin }
      Imports::Import.find(id)
    end
  end

  before { sign_in(user) }

  it "lets an older file be applied again after a newer one, instead of calling it a duplicate" do
    first = apply_upload.call(file[:older], "v1.csv")
    apply_upload.call(file[:newer], "v2.csv")
    again = apply_upload.call(file[:older], "v1-again.csv")

    expect(first.reload.status).to eq("superseded")
    expect(again).to have_attributes(status: "done", duplicate_of_id: nil)
    orders, = Records::Catalog.orders(user_id: user.id, source_id: source.id, before: nil)
    expect(orders.sole.amount).to eq(BigDecimal("1.00"))
  end

  it "still calls the latest applied file a duplicate" do
    first = apply_upload.call(file[:older], "v1.csv")
    upload(source, file[:older], name: "same.csv")
    expect(response.parsed_body).to include("status" => "duplicate", "duplicate_of" => first.id)
  end

  it "refuses to apply while questions are open, so ambiguous rows are never skipped silently" do
    perform_enqueued_jobs { upload(source, file[:open_date]) }
    id = response.parsed_body["id"]
    post "/api/v1/imports/#{id}/apply", headers: origin
    expect(response).to have_http_status(:conflict)
    expect(Imports::Import.find(id).status).to eq("review")
  end

  it "keeps every settled rule of a source when another one is added" do
    perform_enqueued_jobs { upload(source, file[:two_questions]) }
    id = response.parsed_body["id"]
    path = "/api/v1/imports/#{id}/resolutions"
    perform_enqueued_jobs { post path, params: { date_order: "dmy" }, as: :json, headers: origin }
    perform_enqueued_jobs { post path, params: { decimal_mark: "," }, as: :json, headers: origin }
    expect(source.reload.rules).to eq("date_order" => "dmy", "decimal_mark" => ",")
  end

  it "drops the encrypted copy of each row once it is applied and keeps the issue summary" do
    import = apply_upload.call("#{file[:older]}E-2,2026-01-02,bad-email,1.00,EUR\n", "v1.csv")
    expect(import.rows.where.not(payload: nil)).to be_empty
    expect(import.issue_summary).to include(include("code" => "invalid_email"))
  end

  it "inspects again instead of applying a diff that another import has made stale" do
    perform_enqueued_jobs { upload(source, file[:older], name: "a.csv") }
    waiting = response.parsed_body["id"]
    seq = Imports::Import.find(waiting).inspected_seq
    apply_upload.call(file[:newer], "b.csv")
    Imports::Import.find(waiting).update!(status: :ready, inspected_seq: seq)

    perform_enqueued_jobs { post "/api/v1/imports/#{waiting}/apply", headers: origin }
    import = Imports::Import.find(waiting)
    expect(import).to have_attributes(status: "ready", reconciliation: nil)
    expect(import.count(:to_update)).to eq(1)
  end

  it "shows a passed reconciliation on an applied import" do
    import = apply_upload.call(file[:older], "v1.csv")
    get "/api/v1/imports/#{import.id}"
    expect(response.parsed_body["reconciliation"]).to eq("ok" => true, "problems" => [])
  end

  it "reads the file again when orders of the source change while it is being inspected" do
    bumped = false
    allow(Imports::Inspection).to receive(:new).and_wrap_original do |original, *args, **options|
      Imports::SourceHold.bump(source.id).tap { bumped = true } unless bumped
      original.call(*args, **options)
    end
    perform_enqueued_jobs { upload(source, file[:older], name: "a.csv") }

    expect(Imports::Inspection).to have_received(:new).twice
    expect(Imports::Import.find(response.parsed_body["id"]).status).to eq("ready")
  end
end
