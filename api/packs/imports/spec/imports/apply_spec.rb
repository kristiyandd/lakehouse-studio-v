# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Imports::Apply do
  let(:source) { create(:source) }
  let(:import) { source.imports.create!(filename: "a.csv", byte_size: 1, checksum: "0" * 64) }

  let(:rows_path) do
    lines = (1..5).map { |n| "F-#{n},2026-01-0#{n},a#{n}@b.co,#{n}.00,EUR" }
    csv_file("external_id,ordered_at,customer_email,amount,currency\n#{lines.join("\n")}\n")
  end

  before do
    Imports::Inspection.new(import, path: rows_path).run(after_line: 0) { |_line| nil }
    stub_const("Imports::Apply::BATCH", 2)
  end

  it "writes accepted rows in batches and reports the last line of each" do
    saved = []
    apply = described_class.new(import)
    apply.reset
    apply.run(after_line: 0) { |line| saved << line }

    expect(saved).to eq([3, 5, 6])
    expect(import.reload.counts).to include("created" => 5, "updated" => 0, "unchanged" => 0)
    expect(Records::Catalog.orders(user_id: source.user_id, source_id: source.id, before: nil).first.size).to eq(5)
  end

  it "resumes after the last saved line without counting a row twice" do
    stopped = Class.new(StandardError)
    apply = described_class.new(import)
    apply.reset
    expect { apply.run(after_line: 0) { raise stopped } }.to raise_error(stopped)

    described_class.new(import.reload).run(after_line: 3) { |_line| nil }
    expect(import.reload.counts).to include("created" => 5)
  end

  it "does not apply an import twice when the job runs again from the start" do
    first = described_class.new(import)
    first.reset
    first.run(after_line: 0) { |_line| nil }
    again = described_class.new(import.reload)
    again.reset
    again.run(after_line: 0) { |_line| nil }
    expect(import.reload.counts).to include("created" => 5, "unchanged" => 0, "applied_through" => 6)
  end

  it "counts the same rows in a later import as unchanged" do
    first = described_class.new(import)
    first.reset
    first.run(after_line: 0) { |_line| nil }
    later = source.imports.create!(filename: "b.csv", byte_size: 1, checksum: "1" * 64)
    Imports::Inspection.new(later, path: rows_path).run(after_line: 0) { |_line| nil }
    second = described_class.new(later)
    second.reset
    second.run(after_line: 0) { |_line| nil }
    expect(later.reload.counts).to include("created" => 0, "unchanged" => 5)
  end

  it "marks the import done" do
    import.update!(status: :applying)
    described_class.new(import).finish
    expect(import.reload).to have_attributes(status: "done", finished_at: be_present)
  end

  it "reconciles the applied rows against the orders and reports a tampered order" do
    apply = described_class.new(import)
    apply.reset
    apply.run(after_line: 0) { |_line| nil }
    expect(Imports::Reconciliation.check(import.reload)).to include("ok" => true, "accepted" => 5, "missing" => 0)

    ActiveRecord::Base.connection.execute("UPDATE orders SET digest = repeat('0', 64) WHERE external_id = 'F-2'")
    ActiveRecord::Base.connection.execute("DELETE FROM orders WHERE external_id = 'F-3'")
    expect(Imports::Reconciliation.check(import)).to include(
      "ok" => false, "missing" => 1, "mismatched" => 1,
      "problems" => include("1 accepted rows have no order", "1 orders differ from their accepted row")
    )
  end

  it "skips rows the inspection found unchanged and keeps no copy of them" do
    first = described_class.new(import)
    first.reset
    first.run(after_line: 0) { |_line| nil }
    later = source.imports.create!(filename: "b.csv", byte_size: 1, checksum: "1" * 64)
    Imports::Inspection.new(later, path: rows_path).run(after_line: 0) { |_line| nil }

    expect(later.rows.where.not(payload: nil)).to be_empty
    batches = []
    second = described_class.new(later)
    second.reset
    second.run(after_line: 0) { |line| batches << line }
    expect(batches).to be_empty
    expect(later.reload.counts).to include("created" => 0, "updated" => 0, "unchanged" => 5)
  end

  it "does not call an import stale when another copy of its job started writing after this one loaded it" do
    import.update!(status: :applying, inspected_seq: Imports::SourceHold.write_seq(source.id))
    loaded_early = Imports::Import.find(import.id)
    other = described_class.new(import)
    other.reset
    other.run(after_line: 0) { |_line| nil }

    expect(described_class.new(loaded_early).stale?).to be(false)
  end

  it "leaves an import that another copy already failed or sent back as it is" do
    import.update!(status: :applying)
    apply = described_class.new(import)
    apply.reset
    apply.run(after_line: 0) { |_line| nil }
    Imports::Import.find(import.id).update!(status: :failed)

    apply.finish

    expect(import.reload).to have_attributes(status: "failed", reconciliation: nil)
  end
end
