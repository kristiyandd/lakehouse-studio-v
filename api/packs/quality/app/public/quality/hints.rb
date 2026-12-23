# typed: strict
# frozen_string_literal: true

module Quality
  module Hints
    ALL = T.let(
      {
        "missing" => "The value is empty.",
        "invalid_external_id" => "Order ids may hold letters, digits, - _ . / and at most 64 characters.",
        "invalid_email" => "Not a valid email address.",
        "invalid_amount" => "Not a number in this file's format.",
        "unknown_currency" => "Not an ISO 4217 currency code in use.",
        "invalid_date" => "Not a real calendar date.",
        "too_long" => "Longer than 200 characters.",
        "ambiguous_amount" => "Three digits after the mark: a thousands group or decimals. Settle the decimal mark.",
        "ambiguous_date" => "Day and month can both be 12 or less: settle the date order for this source.",
        "future_date" => "The order date is in the future.",
        "old_date" => "The order date is before 2000.",
        "negative_amount" => "A negative amount: a refund or a sign error.",
        "zero_amount" => "The amount is zero.",
        "retired_currency" => "This currency is no longer legal tender; check the amount.",
        "formula_like" => "Starts like a spreadsheet formula; it is stored as text and never evaluated.",
        "unreadable_characters" => "Some bytes could not be decoded; the file's encoding may be wrong.",
        "wrong_cell_count" => "The row has a different number of cells than the header.",
        "missing_column" => "The file has no column for this field; add it or rename a header to it.",
        "unknown_column" => "This column is not used and was ignored.",
        "duplicate_column" => "Two columns map to this field; keep one.",
        "repeated_in_file" => "The same order id appears earlier in this file.",
        "mojibake_like" => "Looks like UTF-8 text read in the wrong encoding (Ð˜Ð²Ð°Ð½ for Иван).",
        "mixed_script_email" => "Mixes Latin with Cyrillic or Greek letters, a common look-alike trick.",
        "no_rows" => "The file has no data rows under the header.",
        "invalid_bytes" => "Bytes here are not valid in the chosen encoding; choose another or fix the file.",
        "amount_out_of_range" => "More than 11 digits before the mark or 4 after it; check the column.",
        "malformed_csv" => "The file breaks CSV quoting here; rows from this line on were not read.",
        "encoding_guessed" => "The file is not UTF-8 and its encoding was guessed; confirm it or pick another.",
        "possible_duplicate" => "Another order of this source has the same customer, date and amount."
      }.freeze,
      T::Hash[String, String]
    )
  end
end
