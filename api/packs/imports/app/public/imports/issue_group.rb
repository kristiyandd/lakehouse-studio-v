# typed: strict
# frozen_string_literal: true

module Imports
  class IssueGroup < T::Struct
    extend T::Sig

    Row = T.type_alias { T::Hash[String, T.nilable(T.any(String, Integer))] }

    const :code, String
    const :field, String
    const :severity, String
    const :count, Integer
    const :lines, T::Array[Integer]
    const :values, T::Array[T.nilable(String)]
    const :hint, String

    sig { params(row: Row).returns(IssueGroup) }
    def self.from_row(row)
      code = row["code"].to_s
      lines = JSON.parse(row["lines"].to_s).map(&:to_i)
      values = JSON.parse(row["sample_values"].to_s).map { |value| value&.to_s }
      new(code:, field: row["field"].to_s, severity: row["severity"].to_s, count: row["count"].to_i, lines:, values:,
          hint: Quality::Hints::ALL.fetch(code, ""))
    end
  end
end
