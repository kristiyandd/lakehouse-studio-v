# typed: strict
# frozen_string_literal: true

module Records
  module Twins
    extend T::Sig

    SQL = T.let(<<~SQL.squish, String)
      SELECT orders.external_id, orders.customer_id, orders.ordered_on, orders.amount
      FROM orders JOIN unnest($2::bigint[], $3::date[], $4::numeric[]) AS wanted(customer_id, ordered_on, amount)
        ON orders.customer_id = wanted.customer_id AND orders.ordered_on = wanted.ordered_on
       AND orders.amount = wanted.amount
      WHERE orders.source_id = $1
    SQL
    ARRAY = PG::TextEncoder::Array.new

    sig { params(email: String, ordered_on: Date, amount: BigDecimal).returns(Integer) }
    def self.key(email, ordered_on, amount)
      "#{email}|#{ordered_on.iso8601}|#{amount.to_s("F")}".hash
    end

    sig do
      params(user_id: Integer, source_id: Integer, orders: T::Array[Quality::ParsedOrder])
        .returns(T::Hash[Integer, String])
    end
    def self.find(user_id, source_id, orders)
      customers = Customer.where(user_id:, email: orders.map(&:email).uniq).pluck(:email, :id).to_h
      wanted = orders.filter_map do |order|
        id = customers[order.email]
        [id, order.ordered_on.iso8601, order.amount.to_s("F")] if id
      end.uniq
      return {} if wanted.empty?

      matches(source_id, wanted, customers.invert)
    end

    sig do
      params(source_id: Integer, wanted: T::Array[[Integer, String, String]], emails: T::Hash[Integer, String])
        .returns(T::Hash[Integer, String])
    end
    def self.matches(source_id, wanted, emails)
      arrays = wanted.transpose.map { |column| ARRAY.encode(column) }
      Order.connection.select_rows(SQL, "Twins", [source_id, *arrays]).to_h do |id, customer, on, amount|
        [key(emails.fetch(customer.to_i), Date.iso8601(on.to_s), BigDecimal(amount.to_s)), id.to_s]
      end
    end
    private_class_method :matches
  end
end
