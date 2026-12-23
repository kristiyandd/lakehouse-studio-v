# typed: strict
# frozen_string_literal: true

module Records
  module Ledger
    extend T::Sig

    Counts = T.type_alias { { created: Integer, updated: Integer, unchanged: Integer } }

    COLUMNS = %w[user_id source_id customer_id import_id line external_id ordered_on amount currency digest].freeze
    STAGE_SQL = T.let(<<~SQL.squish, String)
      CREATE TEMP TABLE IF NOT EXISTS staged_orders (
        user_id bigint, source_id bigint, customer_id bigint, import_id bigint, line integer,
        external_id varchar(64), ordered_on date, amount numeric(15, 4), currency varchar(3), digest varchar(64)
      ) ON COMMIT DELETE ROWS
    SQL
    MERGE_SQL = T.let(<<~SQL.squish, String)
      INSERT INTO orders (#{COLUMNS.join(", ")}, created_at, updated_at)
      SELECT #{COLUMNS.join(", ")}, now(), now() FROM staged_orders
      ON CONFLICT (source_id, external_id) DO UPDATE SET
        customer_id = EXCLUDED.customer_id, import_id = EXCLUDED.import_id, line = EXCLUDED.line,
        ordered_on = EXCLUDED.ordered_on, amount = EXCLUDED.amount, currency = EXCLUDED.currency,
        digest = EXCLUDED.digest, updated_at = now()
      WHERE orders.digest IS DISTINCT FROM EXCLUDED.digest
      RETURNING xmax = 0
    SQL
    KEEP_NAME = T.let(Arel.sql("name = COALESCE(EXCLUDED.name, customers.name), updated_at = now()"),
                      Arel::Nodes::SqlLiteral)

    sig { params(source_id: Integer, external_ids: T::Array[String]).returns(T::Hash[String, String]) }
    def self.digests(source_id, external_ids)
      Order.where(source_id:, external_id: external_ids).pluck(:external_id, :digest).to_h
    end

    sig { params(user_id: Integer, source_id: Integer, import_id: Integer, entries: T::Array[Entry]).returns(Counts) }
    def self.write(user_id:, source_id:, import_id:, entries:)
      return { created: 0, updated: 0, unchanged: 0 } if entries.empty?

      connection = Order.connection
      raise ArgumentError, "Ledger.write needs an open transaction" unless connection.transaction_open?

      connection.select_value("SELECT 1 FROM pg_advisory_xact_lock($1)", "Source lock", [source_id])
      customers = customer_ids(user_id, entries.map(&:order))
      inserted = merge(entries.map { |entry| row(entry, user_id, source_id, import_id, customers) })
      created = inserted.count(true)
      { created:, updated: inserted.size - created, unchanged: entries.size - inserted.size }
    end

    sig { params(rows: T::Array[BulkCopy::Row]).returns(T::Array[T::Boolean]) }
    def self.merge(rows)
      Order.connection.execute(STAGE_SQL)
      Order.connection.execute("TRUNCATE staged_orders")
      BulkCopy.into("staged_orders", COLUMNS, rows)
      Order.connection.select_values(MERGE_SQL, "Merge orders").map { |value| [true, "t"].include?(value) }
    end
    private_class_method :merge

    sig { params(user_id: Integer, orders: T::Array[Quality::ParsedOrder]).returns(T::Hash[String, Integer]) }
    def self.customer_ids(user_id, orders)
      email_type = Customer.type_for_attribute(:email)
      latest = orders.reverse.uniq(&:email).sort_by { |order| email_type.serialize(order.email).to_s }
                     .map { |order| { user_id:, email: order.email, name: order.name } }
      Customer.upsert_all(latest, unique_by: %i[user_id email], on_duplicate: KEEP_NAME, record_timestamps: true)
      Customer.where(user_id:, email: latest.pluck(:email)).pluck(:email, :id).to_h
    end
    private_class_method :customer_ids

    sig do
      params(entry: Entry, user_id: Integer, source_id: Integer, import_id: Integer,
             customers: T::Hash[String, Integer]).returns(BulkCopy::Row)
    end
    def self.row(entry, user_id, source_id, import_id, customers)
      order = entry.order
      [user_id, source_id, customers.fetch(order.email), import_id, entry.line, order.external_id,
       order.ordered_on.iso8601, order.amount.to_s("F"), order.currency, entry.digest]
    end
    private_class_method :row
  end
end
