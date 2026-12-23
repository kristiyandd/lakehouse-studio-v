# typed: strict
# frozen_string_literal: true

module Quality
  class Rules < T::Struct
    extend T::Sig

    OPEN_ORDERS = T.let([DateOrder::Unknown, DateOrder::Iso].freeze, T::Array[DateOrder])

    const :date_order, T.nilable(DateOrder), default: nil
    const :decimal_mark, T.nilable(String), default: nil
    const :encoding, T.nilable(String), default: nil

    sig { params(hash: T::Hash[String, String]).returns(Rules) }
    def self.from_hash(hash)
      new(
        date_order: hash["date_order"]&.then { |value| DateOrder.deserialize(value) },
        decimal_mark: hash["decimal_mark"],
        encoding: hash["encoding"]
      )
    end

    sig { returns(T::Hash[String, String]) }
    def to_hash
      { "date_order" => date_order&.serialize, "decimal_mark" => decimal_mark, "encoding" => encoding }.compact
    end

    sig { params(dialect: Dialect).returns(Dialect) }
    def apply(dialect)
      Dialect.new(
        **encoding_for(dialect),
        col_sep: dialect.col_sep,
        decimal_mark: settle(dialect.decimal_mark_guessed, decimal_mark, dialect.decimal_mark),
        decimal_mark_guessed: decimal_mark.nil? && dialect.decimal_mark_guessed,
        date_order: settle(OPEN_ORDERS.include?(dialect.date_order), date_order, dialect.date_order)
      )
    end

    sig { params(dialect: Dialect).returns({ encoding: String, encoding_guessed: T::Boolean }) }
    def encoding_for(dialect)
      { encoding: settle(dialect.encoding_guessed, encoding, dialect.encoding),
        encoding_guessed: encoding.nil? && dialect.encoding_guessed }
    end

    sig do
      type_parameters(:U).params(open: T::Boolean, rule: T.nilable(T.type_parameter(:U)), found: T.type_parameter(:U))
                         .returns(T.type_parameter(:U))
    end
    def settle(open, rule, found)
      open ? rule || found : found
    end
  end
end
