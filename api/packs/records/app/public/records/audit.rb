# typed: strict
# frozen_string_literal: true

module Records
  module Audit
    extend T::Sig

    Found = T.type_alias { { expected: Integer, missing: Integer, mismatched: Integer } }

    sig { params(source_id: Integer, expected: ActiveRecord::Relation).returns(Found) }
    def self.compare(source_id, expected)
      pairs = expected.reorder(nil).to_sql
      sql = <<~SQL.squish
        SELECT count(*) AS expected,
               count(*) FILTER (WHERE orders.id IS NULL) AS missing,
               count(*) FILTER (WHERE orders.id IS NOT NULL AND orders.digest IS DISTINCT FROM pairs.digest) AS mismatched
        FROM (#{pairs}) AS pairs
        LEFT JOIN orders ON orders.source_id = $1 AND orders.external_id = pairs.external_id
      SQL
      row = Order.connection.select_one(sql, "Audit orders", [source_id]).to_h
      { expected: row["expected"].to_i, missing: row["missing"].to_i, mismatched: row["mismatched"].to_i }
    end

    sig { params(import_id: Integer).returns(Integer) }
    def self.stamped(import_id)
      Order.where(import_id:).count
    end
  end
end
