# typed: strict
# frozen_string_literal: true

module Imports
  module Tally
    extend T::Sig

    KEYS = %i[rows accepted rejected ambiguous warnings to_create to_update unchanged].freeze
    SQL = T.let(<<~SQL.squish, String)
      count(*) AS rows,
      count(*) FILTER (WHERE status = 'accepted') AS accepted,
      count(*) FILTER (WHERE status = 'rejected') AS rejected,
      count(*) FILTER (WHERE status = 'ambiguous') AS ambiguous,
      count(*) FILTER (WHERE jsonb_path_exists(issues, '$[*] ? (@.severity == "warning")')) AS warnings,
      count(*) FILTER (WHERE change = 'create') AS to_create,
      count(*) FILTER (WHERE change = 'update') AS to_update,
      count(*) FILTER (WHERE change = 'same') AS unchanged
    SQL

    sig { params(import: Import).returns(T::Hash[Symbol, Integer]) }
    def self.of(import)
      row = ImportRow.where(import_id: import.id).select(Arel.sql(SQL)).take
      KEYS.index_with { |key| row&.public_send(key).to_i }.merge(created: 0, updated: 0)
    end
  end
end
