# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Quality::FieldParsers do
  let(:gen) { ParserGenerators }
  let(:outcome) do
    lambda do |&parse|
      parse.call
    rescue described_class::Ambiguous
      :ambiguous
    rescue described_class::Invalid
      :invalid
    end
  end

  describe ".amount" do
    it "reads back every amount the table can hold, in either mark and any grouping" do
      PropCheck.forall(gen.amount) do |parts|
        text = gen.format_amount(**parts)
        expect(described_class.amount(text, parts[:mark])).to eq(gen.expected_amount(**parts))
      end
    end

    it "never reads a decimal part of one, two or four digits under the other mark" do
      PropCheck.forall(gen.amount.where { |parts| [1, 2, 4].include?(parts[:fraction].size) }) do |parts|
        text = gen.format_amount(**parts)
        expect(outcome.call { described_class.amount(text, gen.other_mark(parts[:mark])) }).to eq(:invalid)
      end
    end

    it "while the mark is a guess, returns only values both marks would agree on" do
      PropCheck.forall(gen.amount) do |parts|
        text = gen.format_amount(**parts)
        guessed = outcome.call { described_class.amount(text, parts[:mark], settled: false) }
        next expect(guessed).to eq(:ambiguous) if guessed.is_a?(Symbol)

        other = outcome.call { described_class.amount(text, gen.other_mark(parts[:mark])) }
        expect(guessed).to eq(gen.expected_amount(**parts))
        expect(other).to eq(guessed).or eq(:invalid)
      end
    end

    it "either refuses or returns a value inside the column's range for any text" do
      texts = PropCheck::Generators.one_of(gen.chars_from(gen::AMOUNT_CHARS), PropCheck::Generators.printable_string)
      PropCheck.forall(texts, gen.pick(".", ",")) do |text, mark|
        value = outcome.call { described_class.amount(text, mark) }
        next if value.is_a?(Symbol)

        expect(value.abs).to be < described_class::MAX_AMOUNT
        expect(value.scale).to be <= described_class::MAX_SCALE
      end
    end
  end

  describe ".date" do
    it "reads back any ISO date, with or without a time" do
      PropCheck.forall(gen.date, gen.pick("", "T10:00:00Z", " 23:59:59+02:00", "T08:15:00.123-0500")) do |day, time|
        expect(described_class.date("#{day.iso8601}#{time}", Quality::DateOrder::Unknown)).to eq(day)
      end
    end

    it "reads back any numeric date under the order it was written in" do
      PropCheck.forall(gen.date, gen.date_style) do |day, style|
        day_first = gen.numeric_date(day, first: :day, **style)
        month_first = gen.numeric_date(day, first: :month, **style)
        expect(described_class.date(day_first, Quality::DateOrder::DayFirst)).to eq(day)
        expect(described_class.date(month_first, Quality::DateOrder::MonthFirst)).to eq(day)
      end
    end

    it "with no settled order, gives the written date or asks, and never a swapped one" do
      PropCheck.forall(gen.date, gen.date_style, gen.pick(:day, :month)) do |day, style, first|
        text = gen.numeric_date(day, first:, **style)
        read = outcome.call { described_class.date(text, Quality::DateOrder::Unknown) }
        expect(read).to eq(day).or eq(:ambiguous)
        expect(read).to eq(day) if day.day > 12 || day.day == day.month
      end
    end

    it "either refuses or returns a real date for any text" do
      texts = PropCheck::Generators.one_of(gen.chars_from(gen::DATE_CHARS), PropCheck::Generators.printable_string)
      orders = gen.pick(*Quality::DateOrder.values)
      PropCheck.forall(texts, orders) do |text, order|
        expect(outcome.call { described_class.date(text, order) }).to be_a(Date).or be_a(Symbol)
      end
    end
  end

  describe "text fields" do
    it "reads emails, order ids and currencies into one clean form that reads back unchanged" do
      fields = { email: gen.email, external_id: gen.external_id, currency: gen.currency }
      PropCheck.forall(**fields) do |email:, external_id:, currency:|
        clean = { email: described_class.email(email), external_id: described_class.external_id(external_id) }
        trim = ->(text) { text.gsub(/\A[[:space:]]+|[[:space:]]+\z/, "") }
        expect(clean).to eq(email: trim.call(email).downcase, external_id: trim.call(external_id))
        expect(clean.to_h { |field, value| [field, described_class.public_send(field, value)] }).to eq(clean)
        code = outcome.call { described_class.currency(currency) }
        expect(code).to eq(trim.call(currency).upcase).or eq(:invalid)
      end
    end

    it "keeps a name on one line, with single spaces and composed accents, and reads it back unchanged" do
      PropCheck.forall(gen.spaced_name) do |text|
        name = outcome.call { described_class.name(text) }
        next expect(text.unicode_normalize(:nfc).length).to be > 200 if name == :invalid
        next expect(text).to match(/\A[[:space:]]*\z/) if name.nil?

        expect(name).not_to match(/[[:space:]]{2}|\A[[:space:]]|[[:space:]]\z|[\r\n\t\u2028\u00A0]/)
        expect([name.unicode_normalized?(:nfc), described_class.name(name)]).to eq([true, name])
      end
    end

    it "refuses any decoded text only with its own errors, never a crash" do
      PropCheck.forall(PropCheck::Generators.string.map { |text| text.scrub(Quality::Decoder::REPLACEMENT) }) do |text|
        %i[email external_id currency name].each do |field|
          expect { outcome.call { described_class.public_send(field, text) } }.not_to raise_error
        end
      end
    end
  end
end
