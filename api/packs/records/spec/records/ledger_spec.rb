# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Records::Ledger do
  let(:source) { create(:source) }
  let(:import) { source.imports.create!(filename: "a.csv", byte_size: 1, checksum: "0" * 64) }
  let(:entry) do
    lambda do |id, amount: "10.00", name: "Ann"|
      order = Quality::ParsedOrder.new(external_id: id, ordered_on: Date.new(2026, 1, 2), email: "a@b.co", name:,
                                       amount: BigDecimal(amount), currency: "EUR")
      Records::Entry.new(order:, line: 2)
    end
  end
  let(:write) do
    lambda do |entries|
      ActiveRecord::Base.transaction do
        described_class.write(user_id: source.user_id, source_id: source.id, import_id: import.id, entries:)
      end
    end
  end

  it "writes nothing for an empty batch" do
    expect(described_class.write(user_id: 1, source_id: 1, import_id: 1, entries: []))
      .to eq(created: 0, updated: 0, unchanged: 0)
  end

  it "tells created, updated and unchanged apart from what the database returns" do
    expect(write.call([entry.call("A"), entry.call("B")])).to eq(created: 2, updated: 0, unchanged: 0)
    second = [entry.call("A"), entry.call("B", amount: "11.00"), entry.call("C")]
    expect(write.call(second)).to eq(created: 1, updated: 1, unchanged: 1)
    expect(Records::Order.find_by(source_id: source.id, external_id: "B").amount).to eq(BigDecimal("11.00"))
  end

  it "stores a 254-character email and a 200-character name in four-byte characters, once encrypted" do
    wide = ->(count, seed) { Array.new(count) { [0x20000 + Random.new(seed + it).rand(40_000)].pack("U") }.join }
    email = "#{wide.call(249, 1)}@x.co"
    name = wide.call(200, 2)
    order = Quality::ParsedOrder.new(external_id: "W", ordered_on: Date.new(2026, 1, 2), email:, name:,
                                     amount: BigDecimal(1), currency: "EUR")
    expect(write.call([Records::Entry.new(order:, line: 2)])).to eq(created: 1, updated: 0, unchanged: 0)
    expect(Records::Customer.find_by(user_id: source.user_id, email:).name).to eq(name)
  end

  it "keeps a stored customer name when a later file has none" do
    write.call([entry.call("A")])
    write.call([entry.call("B", name: nil)])
    expect(Records::Customer.find_by(user_id: source.user_id, email: "a@b.co").name).to eq("Ann")
  end

  it "stamps each order with its owner for listing without a join" do
    write.call([entry.call("A")])
    expect(Records::Order.find_by(external_id: "A").user_id).to eq(source.user_id)
  end
end
