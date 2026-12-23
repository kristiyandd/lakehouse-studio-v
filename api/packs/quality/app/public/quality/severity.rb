# typed: strict
# frozen_string_literal: true

module Quality
  class Severity < T::Enum
    enums do
      Error = new("error")
      Warning = new("warning")
      Ambiguity = new("ambiguity")
    end
  end
end
