# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Records::Twins do
  let(:source) { create(:source) }
  let(:import) { source.imports.create!(filename: "a.csv", byte_size: 1, checksum: "0" * 64) }

  let(:order) do
    lambda do |id, email|
      Quality::ParsedOrder.new(external_id: id, ordered_on: Date.new(2026, 1, 2), email:, name: nil,
                               amount: BigDecimal("9.99"), currency: "EUR")
    end
  end

  before do
    entries = (1..50).map { |n| Records::Entry.new(order: order.call("SUB-#{n}", "c#{n}@b.co"), line: n + 1) }
    ActiveRecord::Base.transaction do
      Records::Ledger.write(user_id: source.user_id, source_id: source.id, import_id: import.id, entries:)
    end
  end

  it "matches the same customer, date and amount under another id" do
    found = described_class.find(source.user_id, source.id, [order.call("NEW-1", "c7@b.co")])
    expect(found.values).to eq(["SUB-7"])
  end

  it "does not pair every subscription with every other one on the same date and price" do
    batch = [order.call("NEW-1", "new@b.co"), order.call("NEW-2", "c3@b.co")]
    found = described_class.find(source.user_id, source.id, batch)
    expect(found.values).to eq(["SUB-3"])
  end
end
