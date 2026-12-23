# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Quality::Rules do
  let(:detected) do
    Quality::Dialect.new(encoding: "Windows-1252", encoding_guessed: true, col_sep: ";", decimal_mark: ".",
                         date_order: Quality::DateOrder::Unknown)
  end

  it "round-trips through the stored hash and overrides what was detected" do
    rules = described_class.from_hash("date_order" => "dmy", "encoding" => "Windows-1251")
    expect(rules.to_hash).to eq("date_order" => "dmy", "encoding" => "Windows-1251")
    expect(rules.apply(detected)).to have_attributes(encoding: "Windows-1251", encoding_guessed: false,
                                                     date_order: Quality::DateOrder::DayFirst, decimal_mark: ".")
  end

  it "keeps the detection when no rule is set" do
    expect(described_class.new.apply(detected).serialize).to eq(detected.serialize)
  end

  it "lets the file's own evidence win over a saved rule, which only settles what the file leaves open" do
    clear = Quality::Dialect.new(encoding: "UTF-8", encoding_guessed: false, col_sep: ";", decimal_mark: ".",
                                 date_order: Quality::DateOrder::MonthFirst)
    rules = described_class.from_hash("date_order" => "dmy", "decimal_mark" => ",", "encoding" => "Windows-1251")
    expect(rules.apply(clear)).to have_attributes(encoding: "UTF-8", decimal_mark: ".",
                                                  date_order: Quality::DateOrder::MonthFirst)
  end
end
