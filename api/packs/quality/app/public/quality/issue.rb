# typed: strict
# frozen_string_literal: true

module Quality
  class Issue < T::Struct
    const :line, Integer
    const :field, String
    const :severity, Severity
    const :code, String
    const :value, T.nilable(String)
    const :hint, String
  end
end
