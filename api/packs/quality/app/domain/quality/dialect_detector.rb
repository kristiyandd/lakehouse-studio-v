# typed: strict
# frozen_string_literal: true

module Quality
  module DialectDetector
    extend T::Sig

    SEPARATORS = [",", ";", "\t", "|"].freeze
    SAMPLE_LINES = 50
    NUMERIC_DATE = %r{\A(\d{1,2})[./-](\d{1,2})[./-](\d{4})\z}
    ISO_DATE = /\A\d{4}-\d{2}-\d{2}/

    sig { params(text: String).returns(String) }
    def self.col_sep(text)
      lines = text.each_line.take(SAMPLE_LINES).map { |line| line.gsub(/"[^"]*"/, "") }
      SEPARATORS.max_by { |sep| score(lines.map { |line| line.count(sep) }) } || ","
    end

    sig { params(counts: T::Array[Integer]).returns(Float) }
    def self.score(counts)
      steady = counts.uniq.one? && counts.fetch(0, 0).positive?
      steady ? counts.fetch(0).to_f * 10 : counts.sum.fdiv(10 * [counts.size, 1].max)
    end
    private_class_method :score

    sig { params(amounts: T::Array[String]).returns([String, T::Boolean]) }
    def self.decimal_mark(amounts)
      comma = amounts.count { |value| reads_only?(value, ",") }
      dot = amounts.count { |value| reads_only?(value, ".") }
      return [comma > dot ? "," : ".", false] if comma != dot

      [".", amounts.any? { |value| value.gsub(FieldParsers::SPACES, "").match?(FieldParsers::AMBIGUOUS_AMOUNT) }]
    end

    sig { params(value: String, mark: String).returns(T::Boolean) }
    def self.reads_only?(value, mark)
      reads?(value, mark) && !reads?(value, mark == "," ? "." : ",")
    end
    private_class_method :reads_only?

    sig { params(value: String, mark: String).returns(T::Boolean) }
    def self.reads?(value, mark)
      FieldParsers.amount(value, mark)
      true
    rescue FieldParsers::Invalid
      false
    end
    private_class_method :reads?

    sig { params(dates: T::Array[String]).returns(DateOrder) }
    def self.date_order(dates)
      values = dates.map(&:strip).reject(&:empty?)
      return DateOrder::Iso if iso?(values)

      day_first, month_first = votes(values)
      return DateOrder::Unknown if day_first.zero? && month_first.zero?

      day_first >= month_first ? DateOrder::DayFirst : DateOrder::MonthFirst
    end

    sig { params(values: T::Array[String]).returns(T::Boolean) }
    def self.iso?(values)
      values.any? && values.all? { |value| value.match?(ISO_DATE) }
    end
    private_class_method :iso?

    sig { params(values: T::Array[String]).returns([Integer, Integer]) }
    def self.votes(values)
      pairs = values.filter_map { |value| NUMERIC_DATE.match(value)&.captures }
      [pairs.count { |parts| parts[0].to_i > 12 }, pairs.count { |parts| parts[1].to_i > 12 }]
    end
    private_class_method :votes
  end
end
