# typed: strict
# frozen_string_literal: true

module Quality
  class RowChecker
    extend T::Sig

    FORMULA_START = /\A[=+\-@\t\r＝＋－＠]/
    OLDEST = Date.new(2000, 1, 1)
    FORMULA_FIELDS = %w[customer_name customer_email].freeze
    MOJIBAKE_TAIL = "\u00A0-\u00BF\u0152\u0153\u0160\u0161\u0178\u017D\u017E\u0192\u02C6\u02DC" \
                    "\u2013\u2014\u2018-\u201E\u2020-\u2022\u2026\u2030\u2039\u203A\u20AC\u2122"
    MOJIBAKE = /[ÃÂÐÑ][#{MOJIBAKE_TAIL}]/
    PII_FIELDS = T.let(Set.new(%w[customer_email customer_name]).freeze, T::Set[String])

    sig { params(columns: T::Array[String], dialect: Dialect, today: Date).void }
    def initialize(columns:, dialect:, today:)
      @columns = columns
      @dialect = dialect
      @today = today
      @line = T.let(0, Integer)
      @raw = T.let({}, T::Hash[String, String])
      @shifted = T.let(false, T::Boolean)
      @issues = T.let([], T::Array[Issue])
      @key = T.let(nil, T.nilable(String))
      @name = T.let(nil, T.nilable(String))
    end

    sig { params(line: Integer, cells: T::Array[T.nilable(String)]).void }
    def start(line, cells)
      @line = line
      @raw = @columns.zip(cells).to_h { |name, cell| [name, cell.to_s] }
      @shifted = cells.size != @columns.size
      @issues = []
      @key = nil
    end

    sig { params(line: Integer, cells: T::Array[T.nilable(String)]).returns(RowResult) }
    def check(line, cells)
      start(line, cells)
      add("row", Severity::Error, "wrong_cell_count") if @shifted
      if @raw.values.any? { |v| v.include?(Decoder::REPLACEMENT) }
        add("row", Severity::Warning, "unreadable_characters")
      end
      @name = read("customer_name") { |v| FieldParsers.name(v) }
      order = parse
      warn(order)
      RowResult.new(line:, order:, key: @key, issues: @issues)
    end

    private

    sig { returns(T.nilable(ParsedOrder)) }
    def parse
      external_id = @key = read("external_id") { |v| FieldParsers.external_id(v) }
      ordered_on = read("ordered_at") { |v| FieldParsers.date(v, @dialect.date_order) }
      email = read("customer_email") { |v| FieldParsers.email(v) }
      settled = !@dialect.decimal_mark_guessed
      amount = read("amount") { |v| FieldParsers.amount(v, @dialect.decimal_mark, settled:) }
      currency = read("currency") { |v| FieldParsers.currency(v) }
      return unless external_id && ordered_on && email && amount && currency

      ParsedOrder.new(external_id:, ordered_on:, email:, name: @name, amount:, currency:)
    end

    sig do
      type_parameters(:U)
        .params(name: String, blk: T.proc.params(value: String).returns(T.type_parameter(:U)))
        .returns(T.nilable(T.type_parameter(:U)))
    end
    def read(name, &blk)
      yield(@raw.fetch(name, ""))
    rescue FieldParsers::Invalid => e
      add(name, Severity::Error, e.message)
    rescue FieldParsers::Ambiguous => e
      add(name, Severity::Ambiguity, e.message)
    end

    sig { params(order: T.nilable(ParsedOrder)).void }
    def warn(order)
      text_warnings
      return if order.nil?

      order_warnings(order)
    end

    sig { params(order: ParsedOrder).void }
    def order_warnings(order)
      add("customer_email", Severity::Warning, "mixed_script_email") if mixed_script?(order.email)
      add("ordered_at", Severity::Warning, "future_date") if order.ordered_on > @today
      add("ordered_at", Severity::Warning, "old_date") if order.ordered_on < OLDEST
      add("amount", Severity::Warning, "negative_amount") if order.amount.negative?
      add("amount", Severity::Warning, "zero_amount") if order.amount.zero?
      add("currency", Severity::Warning, "retired_currency") if FieldParsers::RETIRED_CURRENCIES.key?(order.currency)
    end

    sig { void }
    def text_warnings
      FORMULA_FIELDS.each do |field|
        add(field, Severity::Warning, "formula_like") if @raw.fetch(field, "").match?(FORMULA_START)
      end
      add("customer_name", Severity::Warning, "mojibake_like") if @raw.fetch("customer_name", "").match?(MOJIBAKE)
    end

    sig { params(email: String).returns(T::Boolean) }
    def mixed_script?(email)
      email.match?(/\p{Latin}/) && email.match?(/[\p{Cyrillic}\p{Greek}]/)
    end

    sig { params(field: String).returns(T::Boolean) }
    def pii?(field)
      PII_FIELDS.include?(field) || @shifted || @raw.fetch(field, "").include?("@")
    end

    sig { params(field: String, severity: Severity, code: String).returns(NilClass) }
    def add(field, severity, code)
      value = pii?(field) ? nil : @raw[field]&.strip&.slice(0, 80)
      @issues << Issue.new(line: @line, field:, severity:, code:, value:, hint: Hints::ALL.fetch(code))
      nil
    end
  end
end
