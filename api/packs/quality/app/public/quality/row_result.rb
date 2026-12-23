# typed: strict
# frozen_string_literal: true

module Quality
  class RowResult < T::Struct
    extend T::Sig

    const :line, Integer
    const :order, T.nilable(ParsedOrder)
    const :key, T.nilable(String), default: nil
    const :issues, T::Array[Issue]

    sig { returns(T::Boolean) }
    def accepted?
      !order.nil? && issues.none? { |issue| issue.severity != Severity::Warning }
    end
  end
end
