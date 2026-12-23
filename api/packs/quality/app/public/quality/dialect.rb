# typed: strict
# frozen_string_literal: true

module Quality
  class Dialect < T::Struct
    const :encoding, String
    const :encoding_guessed, T::Boolean
    const :col_sep, String
    const :decimal_mark, String
    const :decimal_mark_guessed, T::Boolean, default: false
    const :date_order, DateOrder
  end
end
