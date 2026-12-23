# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Quality::DialectDetector do
  it "picks the separator that splits every line the same way" do
    text = "id;amount;name\n1;1,50;\"Smith, Ann\"\n2;2,00;Bo\n"
    expect(described_class.col_sep(text)).to eq(";")
  end

  it "votes the decimal mark from the amounts" do
    expect(described_class.decimal_mark(%w[1,50 2,00 3])).to eq([",", false])
    expect(described_class.decimal_mark(%w[1.50 1,000.00])).to eq([".", false])
  end

  it "reads thousands groups as evidence and calls 1.234 alone a guess" do
    expect(described_class.decimal_mark(%w[1.234,50 12.500])).to eq([",", false])
    expect(described_class.decimal_mark(%w[1.234 12.500])).to eq([".", true])
    expect(described_class.decimal_mark(%w[12 15])).to eq([".", false])
  end

  it "reads 1000,000 as a comma file, since a point file cannot hold it" do
    expect(described_class.decimal_mark(%w[1000,000 2500,250])).to eq([",", false])
    expect(described_class.decimal_mark(%w[1000.000])).to eq([".", false])
  end

  it "votes the date order from days above 12" do
    expect(described_class.date_order(%w[25/03/2026 03/04/2026])).to eq(Quality::DateOrder::DayFirst)
    expect(described_class.date_order(%w[03/25/2026])).to eq(Quality::DateOrder::MonthFirst)
    expect(described_class.date_order(%w[03/04/2026 01/02/2026])).to eq(Quality::DateOrder::Unknown)
    expect(described_class.date_order(%w[2026-03-04])).to eq(Quality::DateOrder::Iso)
  end
end
