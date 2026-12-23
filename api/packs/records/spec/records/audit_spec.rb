# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Records::Audit do
  let(:source) { create(:source) }
  let(:import) { source.imports.create!(filename: "a.csv", byte_size: 1, checksum: "0" * 64) }
  let(:stored) { Records::Order.where(source_id: source.id) }

  before do
    entries = %w[A B C].map do |id|
      order = Quality::ParsedOrder.new(external_id: id, ordered_on: Date.new(2026, 1, 2), email: "a@b.co",
                                       name: "Ann", amount: BigDecimal(1), currency: "EUR")
      Records::Entry.new(order:, line: 2)
    end
    ActiveRecord::Base.transaction do
      Records::Ledger.write(user_id: source.user_id, source_id: source.id, import_id: import.id, entries:)
    end
  end

  it "matches every expected pair that has its order" do
    expect(described_class.compare(source.id, stored.select(:external_id, :digest)))
      .to eq(expected: 3, missing: 0, mismatched: 0)
    expect(described_class.stamped(import.id)).to eq(3)
  end

  it "counts a pair whose digest differs and one with no order in the source" do
    changed = stored.select(:external_id,
                            Arel.sql("CASE external_id WHEN 'A' THEN repeat('0', 64) ELSE digest END AS digest"))
    absent = stored.where(external_id: "B").select(Arel.sql("external_id || '-gone' AS external_id"), :digest)
    expect(described_class.compare(source.id, changed)).to eq(expected: 3, missing: 0, mismatched: 1)
    expect(described_class.compare(source.id, absent)).to eq(expected: 1, missing: 1, mismatched: 0)
    no_digest = stored.where(external_id: "C").select(:external_id, Arel.sql("NULL::varchar AS digest"))
    expect(described_class.compare(source.id, no_digest)).to eq(expected: 1, missing: 0, mismatched: 1)
    expect(described_class.compare(source.id + 1, stored.select(:external_id, :digest)))
      .to eq(expected: 3, missing: 3, mismatched: 0)
  end
end
