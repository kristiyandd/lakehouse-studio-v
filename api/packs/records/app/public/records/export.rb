# typed: strict
# frozen_string_literal: true

module Records
  module Export
    extend T::Sig

    BATCH = 10_000
    BATCH_SQL = T.let(<<~SQL.squish, String)
      SELECT orders.id, orders.source_id, orders.external_id, orders.customer_id, orders.ordered_on::text,
             orders.amount::text, orders.currency, orders.digest, orders.line
      FROM orders WHERE orders.import_id = $1 AND orders.id > $2 ORDER BY orders.id LIMIT $3
    SQL
    DIGESTS_SQL = T.let(<<~SQL.squish, String)
      SELECT id, external_id, digest FROM orders WHERE source_id = $1 AND id > $2 ORDER BY id LIMIT $3
    SQL

    INTEGERS = T.let(
      [[:id, true], [:source_id, true], [:external_id, false], [:customer_id, true], [:ordered_on, false],
       [:amount, false], [:currency, false], [:digest, false], [:line, true]].freeze,
      T::Array[[Symbol, T::Boolean]]
    )

    class Row < T::Struct
      const :id, Integer
      const :source_id, Integer
      const :external_id, String
      const :customer_id, Integer
      const :ordered_on, String
      const :amount, String
      const :currency, String
      const :digest, String
      const :line, Integer
    end

    sig { params(import_id: Integer, blk: T.proc.params(rows: T::Array[Row], emails: T::Hash[Integer, String]).void).void }
    def self.each_batch(import_id, &blk)
      after = 0
      loop do
        rows = batch(import_id, after)
        yield(rows, emails(rows.map(&:customer_id).uniq)) unless rows.empty?
        break if rows.size < BATCH

        after = T.must(rows.last).id
      end
    end

    sig { params(source_id: Integer, blk: T.proc.params(pairs: T::Array[[String, String]]).void).void }
    def self.each_digest_batch(source_id, &blk)
      after = T.let(0, Integer)
      loop do
        rows = Order.connection.select_rows(DIGESTS_SQL, "Digests", [source_id, after, BATCH])
        yield(rows.map { |_id, external_id, digest| [external_id.to_s, digest.to_s] }) unless rows.empty?
        break if rows.size < BATCH

        after = rows.last&.first.to_i
      end
    end

    sig { returns(T::Array[Integer]) }
    def self.source_ids
      Order.distinct.order(:source_id).pluck(:source_id)
    end

    sig { params(import_id: Integer, after: Integer).returns(T::Array[Row]) }
    def self.batch(import_id, after)
      Order.connection.select_rows(BATCH_SQL, "Export", [import_id, after, BATCH]).map do |values|
        Row.new(**INTEGERS.zip(values).to_h { |(name, integer), value| [name, integer ? value.to_i : value.to_s] })
      end
    end
    private_class_method :batch

    sig { params(customer_ids: T::Array[Integer]).returns(T::Hash[Integer, String]) }
    def self.emails(customer_ids)
      Customer.where(id: customer_ids).pluck(:id, :email).to_h
    end
    private_class_method :emails
  end
end
