# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Quality::DialectDetector do
  let(:gen) { ParserGenerators }
  let(:short) { [1, 2] }
  let(:same_either_way) do
    read = lambda do |text, mark|
      Quality::FieldParsers.amount(text, mark)
    rescue Quality::FieldParsers::Invalid
      :invalid
    end
    ->(texts) { texts.all? { |text| read.call(text, ",") == read.call(text, ".") } }
  end

  it "finds the separator of any regular table, quoted cells included" do
    PropCheck.forall(gen.table) do |shape|
      text = shape[:lines].map { |cells| "#{cells.join(shape[:separator])}\n" }.join
      expect(described_class.col_sep(text)).to eq(shape[:separator])
    end
  end

  it "never settles on the other decimal mark unless both marks read the sample the same" do
    PropCheck.forall(gen.pick(".", ","), PropCheck::Generators.array(gen.amount, min: 1, max: 20)) do |mark, all|
      parts = all.map { |amount| amount.merge(mark:, grouping: amount[:grouping] == :mark ? :mark : :none) }
      texts = parts.map { |amount| gen.format_amount(**amount) }
      found, guessed = described_class.decimal_mark(texts)
      sure = parts.any? { |amount| short.include?(amount[:fraction].size) }
      expect([found, guessed]).to eq([mark, false]) if sure
      expect(guessed || found == mark || same_either_way.call(texts)).to be(true)
    end
  end

  it "names the written date order, or none when no day is above 12" do
    dates = PropCheck::Generators.array(gen.date, min: 1, max: 20)
    PropCheck.forall(dates, gen.date_style, gen.pick(:day, :month)) do |days, style, first|
      found = described_class.date_order(days.map { |day| gen.numeric_date(day, first:, **style) })
      written = first == :day ? Quality::DateOrder::DayFirst : Quality::DateOrder::MonthFirst
      expect(found).to eq(days.any? { |day| day.day > 12 } ? written : Quality::DateOrder::Unknown)
    end
  end
end
