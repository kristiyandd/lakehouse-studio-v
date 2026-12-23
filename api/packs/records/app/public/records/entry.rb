# typed: strict
# frozen_string_literal: true

module Records
  class Entry < T::Struct
    extend T::Sig

    const :order, Quality::ParsedOrder
    const :line, Integer

    sig { returns(String) }
    def key = order.external_id

    sig { returns(String) }
    def digest = Entry.digest(order)

    sig { params(order: Quality::ParsedOrder).returns(String) }
    def self.digest(order)
      fields = [order.external_id, order.ordered_on.iso8601, order.email, order.name.to_s, order.amount.to_s("F"),
                order.currency]
      Digest::SHA256.hexdigest(fields.join("\u001F"))
    end
  end
end
