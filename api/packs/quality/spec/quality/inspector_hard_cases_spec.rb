# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Quality::Inspector do
  manifest = Pathname(RSpec.configuration.file_fixture_path).join("hard_cases/cases.json")

  describe "#each_row on the hard input cases" do
    JSON.parse(manifest.read).fetch("cases").each do |test_case|
      it "#{test_case["file"]}: #{test_case["why"]}" do
        path = file_fixture("hard_cases/#{test_case["file"]}").to_s
        inspector = described_class.new(path:, rules: Quality::Rules.new, today: Date.new(2026, 12, 22))
        rows = {}
        inspector.each_row { |row| rows[row.line] = row }
        expect(HardCaseCheck.failures(test_case["expect"], inspector, rows)).to eq([])
      end
    end
  end
end
