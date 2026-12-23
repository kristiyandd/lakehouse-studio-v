# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe EventLog do
  it "writes an event as one JSON line with its name, time and payload" do
    output = StringIO.new
    event = { name: "import.stage_ran", payload: { import_id: 4, seconds: 1.25 }, tags: {}, context: {},
              timestamp: Time.utc(2026, 12, 22, 10, 0, 0).to_r.*(1_000_000_000).to_i }

    described_class.new(ActiveSupport::Logger.new(output)).emit(event)

    expect(JSON.parse(output.string)).to eq("event" => "import.stage_ran", "at" => "2026-12-22T10:00:00.000Z",
                                            "import_id" => 4, "seconds" => 1.25)
  end
end
