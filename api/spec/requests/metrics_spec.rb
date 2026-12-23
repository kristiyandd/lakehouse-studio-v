# typed: false
# frozen_string_literal: true

require "rails_helper"

module MetricsScrape
  def make_import(status, **attributes)
    source.imports.create!(filename: "a.csv", byte_size: 1, checksum: SecureRandom.hex(32), status:, **attributes)
  end

  def samples
    response.body.lines.grep_v(/\A#/).to_h { |line| line.split.then { |name, value| [name, value.to_f] } }
  end
end

RSpec.describe "Metrics" do
  include MetricsScrape

  let(:token) { "scrape-token-for-tests-only" }
  let(:source) { create(:source) }
  let(:auth) { { "Authorization" => "Bearer #{token}" } }

  around do |example|
    before = Rails.configuration.x.metrics_token
    Rails.configuration.x.metrics_token = token
    example.run
  ensure
    Rails.configuration.x.metrics_token = before
  end

  it "is not there at all when no token is configured" do
    Rails.configuration.x.metrics_token = nil
    get "/metrics", headers: auth
    expect(response).to have_http_status(:not_found)
  end

  it "refuses a scrape without the token or with a wrong one" do
    get "/metrics"
    expect(response).to have_http_status(:unauthorized)
    get "/metrics", headers: { "Authorization" => "Bearer #{token}x" }
    expect(response).to have_http_status(:unauthorized)
  end

  it "reports imports by status, failed reconciliations and rows written" do
    make_import(:done, counts: { "created" => 7, "updated" => 2 }, reconciliation: { "ok" => true })
    make_import(:done, counts: { "created" => 1 }, reconciliation: { "ok" => false })
    make_import(:review)

    get "/metrics", headers: auth

    expect(response.content_type).to start_with("text/plain; version=0.0.4")
    expect(samples).to include('csv_triage_imports{status="done"}' => 2,
                               'csv_triage_imports{status="review"}' => 1,
                               'csv_triage_imports{status="failed"}' => 0)
    expect(samples).to include("csv_triage_reconciliation_failures" => 1,
                               'csv_triage_rows_written{kind="created"}' => 8,
                               'csv_triage_rows_written{kind="updated"}' => 2)
    expect(response.body).to include("# TYPE csv_triage_rows_written gauge")
  end

  it "reports how long the oldest apply has gone without progress" do
    travel_to(40.minutes.ago) { make_import(:applying) }

    get "/metrics", headers: auth

    expect(samples["csv_triage_applying_oldest_seconds"]).to be_within(5).of(2400)
  end

  it "reports waiting and failed jobs" do
    travel_to(90.seconds.ago) do
      SolidQueue::Job.create!(queue_name: "imports", class_name: "Imports::InspectJob", arguments: {})
    end
    SolidQueue::Job.create!(queue_name: "default", class_name: "Imports::SweepJob", arguments: {})
                   .failed_with(RuntimeError.new("boom"))

    get "/metrics", headers: auth

    expect(samples).to include('csv_triage_queue_ready_jobs{queue="imports"}' => 1, "csv_triage_failed_jobs" => 1)
    expect(samples["csv_triage_queue_oldest_ready_seconds"]).to be_within(5).of(90)
  end
end
