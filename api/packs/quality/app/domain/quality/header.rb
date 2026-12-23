# typed: strict
# frozen_string_literal: true

module Quality
  module Header
    extend T::Sig

    REQUIRED = %w[external_id ordered_at customer_email amount currency].freeze
    OPTIONAL = %w[customer_name].freeze
    ALIASES = T.let(
      {
        "order_id" => "external_id", "order" => "external_id", "id" => "external_id", "order_number" => "external_id",
        "date" => "ordered_at", "order_date" => "ordered_at", "created_at" => "ordered_at",
        "email" => "customer_email", "e_mail" => "customer_email", "customer" => "customer_name",
        "name" => "customer_name", "total" => "amount", "price" => "amount", "sum" => "amount"
      }.freeze,
      T::Hash[String, String]
    )

    sig { params(cell: String).returns(String) }
    def self.canonical(cell)
      key = cell.strip.downcase.gsub(/[^\p{Alnum}]+/, "_").delete_prefix("_").delete_suffix("_")
      ALIASES.fetch(key, key)
    end

    sig { params(cells: T::Array[T.nilable(String)]).returns([T::Array[String], T::Array[Issue]]) }
    def self.map(cells)
      names = cells.map { |cell| canonical(cell.to_s) }
      issues = (REQUIRED - names).map { |missing| issue(missing, Severity::Error, "missing_column") }
      ignored = names - REQUIRED - OPTIONAL
      issues += ignored.map { |name| issue(name, Severity::Warning, "unknown_column") }
      repeated = names.tally.select { |_, count| count > 1 }.keys
      issues += repeated.map { |name| issue(name, Severity::Error, "duplicate_column") }
      [names, issues]
    end

    sig { params(field: String, severity: Severity, code: String).returns(Issue) }
    def self.issue(field, severity, code)
      Issue.new(line: 1, field:, severity:, code:, value: nil, hint: Hints::ALL.fetch(code))
    end
    private_class_method :issue
  end
end
