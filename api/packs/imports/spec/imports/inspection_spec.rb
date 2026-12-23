# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Imports::Inspection do
  let(:source) { create(:source) }
  let(:import) { source.imports.create!(filename: "a.csv", byte_size: 1, checksum: "0" * 64) }
  let(:path) do
    lines = (1..5).map { |n| "F-#{n},2026-01-0#{n},a#{n}@b.co,#{n}.00,EUR" }
    csv_file("external_id,ordered_at,customer_email,amount,currency\n#{lines.join("\n")}\n")
  end

  it "remembers rows written before a resume when looking for duplicates under another id" do
    stub_const("Imports::Inspection::BATCH", 2)
    twin = csv_file("external_id,ordered_at,customer_email,amount,currency\n" \
                    "T-1,2026-01-02,a@b.co,5.00,EUR\nT-2,2026-01-03,b@b.co,6.00,EUR\nT-9,2026-01-02,a@b.co,5.00,EUR\n")
    stopped = Class.new(StandardError)
    expect { described_class.new(import, path: twin).run(after_line: 0) { raise stopped } }.to raise_error(stopped)

    described_class.new(import, path: twin).run(after_line: 3) { |_line| nil }
    issues = Imports::ImportRow.find_by(import_id: import.id, line: 4).issues
    expect(issues).to include(include("code" => "possible_duplicate", "value" => "T-1"))
  end

  it "writes in batches and resumes after the last saved line" do
    stub_const("Imports::Inspection::BATCH", 2)
    saved = []
    described_class.new(import, path:).run(after_line: 3) { |line| saved << line }

    expect(saved).to eq([5, 6])
    expect(Imports::ImportRow.where(import_id: import.id).order(:line).pluck(:line, :status, :change))
      .to eq([[4, "accepted", "create"], [5, "accepted", "create"], [6, "accepted", "create"]])
  end
end
