# typed: strict
# frozen_string_literal: true

module Quality
  module FieldParsers
    extend T::Sig

    class Invalid < StandardError; end
    class Ambiguous < StandardError; end

    EXTERNAL_ID = %r{\A[\p{Alnum}\-_./]{1,64}\z}
    EMAIL = /\A[^@\s]+@[^@\s]+\.[^@\s]+\z/
    NUMERIC_DATE = %r{\A(\d{1,2})[./-](\d{1,2})[./-](\d{4})\z}
    ISO_DATE = /\A(\d{4})-(\d{2})-(\d{2})(?:[T ][\d:.]+(?:Z|[+-]\d{2}:?\d{2})?)?\z/
    ASK_ORDERS = T.let([DateOrder::Unknown, DateOrder::Iso].freeze, T::Array[DateOrder])
    MAX_SCALE = 4
    MAX_AMOUNT = T.let(BigDecimal("1e11"), BigDecimal)
    AMBIGUOUS_AMOUNT = /\A[-+]?\d{1,3}[.,]\d{3}\z/
    SPACES = /[\s\u00A0\u202F']/
    EDGE_SPACE = /\A[[:space:]\u200B\uFEFF]+|[[:space:]\u200B\uFEFF]+\z/
    ACTIVE_CURRENCIES = T.let(
      Set.new(%w[EUR USD GBP CHF PLN CZK HUF RON SEK NOK DKK JPY CAD AUD TRY RSD]).freeze, T::Set[String]
    )
    RETIRED_CURRENCIES = T.let({ "BGN" => "2026-01-01", "HRK" => "2023-01-01" }.freeze, T::Hash[String, String])

    sig { params(raw: String).returns(String) }
    def self.trim(raw)
      raw.gsub(EDGE_SPACE, "")
    end

    sig { params(raw: String).returns(String) }
    def self.external_id(raw)
      value = trim(raw)
      raise Invalid, "missing" if value.empty?
      raise Invalid, "invalid_external_id" unless value.match?(EXTERNAL_ID)

      value
    end

    sig { params(raw: String).returns(String) }
    def self.email(raw)
      value = trim(raw).downcase
      raise Invalid, "missing" if value.empty?
      raise Invalid, "invalid_email" unless value.match?(EMAIL) && value.length <= 254

      value
    end

    sig { params(raw: String).returns(T.nilable(String)) }
    def self.name(raw)
      value = raw.unicode_normalize(:nfc).gsub(/[[:space:]]+/, " ").strip
      return nil if value.empty?
      raise Invalid, "too_long" if value.length > 200

      value
    end

    sig { params(raw: String, decimal_mark: String, settled: T::Boolean).returns(BigDecimal) }
    def self.amount(raw, decimal_mark, settled: true)
      value = raw.gsub(SPACES, "")
      raise Invalid, "missing" if value.empty?
      raise Ambiguous, "ambiguous_amount" if !settled && value.match?(AMBIGUOUS_AMOUNT)

      group = decimal_mark == "," ? "." : ","
      raise Invalid, "invalid_amount" unless value.match?(amount_pattern(group, decimal_mark))

      bounded(BigDecimal(value.delete(group).tr(decimal_mark, ".")), value.split(decimal_mark, 2)[1].to_s)
    end

    sig { params(number: BigDecimal, fraction: String).returns(BigDecimal) }
    def self.bounded(number, fraction)
      raise Invalid, "amount_out_of_range" if number.abs >= MAX_AMOUNT || fraction.size > MAX_SCALE

      number
    end
    private_class_method :bounded

    sig { params(group: String, mark: String).returns(Regexp) }
    def self.amount_pattern(group, mark)
      g = Regexp.escape(group)
      m = Regexp.escape(mark)
      /\A[-+]?(?:\d{1,3}(?:#{g}\d{3})+|\d+)(?:#{m}\d+)?\z/
    end
    private_class_method :amount_pattern

    sig { params(raw: String).returns(String) }
    def self.currency(raw)
      value = trim(raw).upcase
      raise Invalid, "missing" if value.empty?
      return value if ACTIVE_CURRENCIES.include?(value) || RETIRED_CURRENCIES.key?(value)

      raise Invalid, "unknown_currency"
    end

    sig { params(raw: String, order: DateOrder).returns(Date) }
    def self.date(raw, order)
      value = trim(raw)
      raise Invalid, "missing" if value.empty?

      iso = ISO_DATE.match(value)
      return Date.new(Integer(iso[1], 10), Integer(iso[2], 10), Integer(iso[3], 10)) if iso

      numeric_date(value, order)
    rescue Date::Error
      raise Invalid, "invalid_date"
    end

    sig { params(value: String, order: DateOrder).returns(Date) }
    def self.numeric_date(value, order)
      first, second, year = NUMERIC_DATE.match(value)&.captures&.map(&:to_i)
      raise Invalid, "invalid_date" if first.nil? || second.nil? || year.nil?

      day, month = settle(first, second, order) == DateOrder::MonthFirst ? [second, first] : [first, second]
      Date.new(year, month, day)
    end

    sig { params(first: Integer, second: Integer, order: DateOrder).returns(DateOrder) }
    def self.settle(first, second, order)
      return order unless ASK_ORDERS.include?(order)
      return DateOrder::DayFirst if first > 12 || first == second
      return DateOrder::MonthFirst if second > 12

      raise Ambiguous, "ambiguous_date"
    end
    private_class_method :settle
    private_class_method :numeric_date
  end
end
