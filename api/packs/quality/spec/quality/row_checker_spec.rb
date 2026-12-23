# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Quality::RowChecker do
  let(:dialect) do
    Quality::Dialect.new(encoding: "UTF-8", encoding_guessed: false, col_sep: ",", decimal_mark: ".",
                         date_order: Quality::DateOrder::Iso)
  end
  let(:checker) do
    described_class.new(columns: %w[external_id ordered_at customer_email amount currency customer_name], dialect:,
                        today: Date.new(2026, 12, 22))
  end

  it "warns about old dates, zero amounts and undecodable bytes" do
    row = checker.check(2, ["X-1", "1999-12-31", "a@b.co", "0", "EUR", "M\uFFFDller"])
    expect(row.issues.map(&:code)).to contain_exactly("old_date", "zero_amount", "unreadable_characters")
    expect(row).to be_accepted
  end

  it "refuses a name longer than 200 characters" do
    row = checker.check(2, ["X-1", "2026-01-01", "a@b.co", "1", "EUR", "a" * 201])
    expect(row.issues.map(&:code)).to eq(["too_long"])
  end

  it "reads a date whose day equals its month without asking" do
    expect(Quality::FieldParsers.date("04/04/2026", Quality::DateOrder::Unknown)).to eq(Date.new(2026, 4, 4))
  end

  it "round-trips an order through its stored payload" do
    order = checker.check(2, ["X-1", "2026-01-01", "a@b.co", "1.10", "EUR", "Ann"]).order
    expect(Quality::ParsedOrder.from_payload(order.to_payload).serialize).to eq(order.serialize)
  end
end
