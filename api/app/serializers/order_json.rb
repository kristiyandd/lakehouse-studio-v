# typed: true
# frozen_string_literal: true

module OrderJson
  def self.call(order)
    customer = order.customer
    {
      id: order.id, external_id: order.external_id, ordered_on: order.ordered_on.iso8601,
      amount: order.amount.to_s("F"), currency: order.currency,
      customer: { email: Records::Mask.email(customer.email), name: Records::Mask.name(customer.name) },
      source_id: order.source_id, import_id: order.import_id, line: order.line, updated_at: order.updated_at.iso8601
    }
  end
end
