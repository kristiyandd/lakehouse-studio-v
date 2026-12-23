# typed: strict
# frozen_string_literal: true

module BulkCopy
  extend T::Sig

  Row = T.type_alias { T::Array[T.nilable(T.any(String, Integer))] }

  sig { params(table: String, columns: T::Array[String], rows: T::Array[Row]).void }
  def self.into(table, columns, rows)
    raw = T.cast(ActiveRecord::Base.connection.raw_connection, PG::Connection)
    names = columns.map { |column| raw.quote_ident(column) }.join(", ")
    raw.copy_data("COPY #{raw.quote_ident(table)} (#{names}) FROM STDIN", PG::TextEncoder::CopyRow.new) do
      rows.each { |row| raw.put_copy_data(row) }
    end
  end
end
