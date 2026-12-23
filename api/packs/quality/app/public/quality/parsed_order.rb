# typed: strict
# frozen_string_literal: true

module Quality
  class ParsedOrder < T::Struct
    extend T::Sig

    const :external_id, String
    const :ordered_on, Date
    const :email, String
    const :name, T.nilable(String)
    const :amount, BigDecimal
    const :currency, String

    sig { returns(String) }
    def to_payload
      JSON.generate([external_id, ordered_on.iso8601, email, name, amount.to_s("F"), currency])
    end

    sig { params(payload: String).returns(ParsedOrder) }
    def self.from_payload(payload)
      id, on, email, name, amount, currency = JSON.parse(payload)
      new(external_id: id.to_s, ordered_on: Date.iso8601(on.to_s), email: email.to_s, name: name&.to_s,
          amount: BigDecimal(amount.to_s), currency: currency.to_s)
    end
  end
end
