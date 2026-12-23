# typed: strict
# frozen_string_literal: true

module Imports
  module SourceHold
    extend T::Sig

    TAKE_SQL = T.let(<<~SQL.squish, String)
      UPDATE sources SET held_by_import_id = $1
      WHERE id = $2 AND (held_by_import_id IS NULL OR held_by_import_id = $1 OR NOT EXISTS (
        SELECT 1 FROM imports WHERE imports.id = sources.held_by_import_id AND imports.status = 'applying'))
    SQL
    RELEASE_SQL = T.let(<<~SQL.squish, String)
      UPDATE sources SET held_by_import_id = NULL
      WHERE id = $2 AND held_by_import_id = $1
        AND NOT EXISTS (SELECT 1 FROM imports WHERE imports.id = $1 AND imports.status = 'applying')
    SQL
    BUMP_SQL = "UPDATE sources SET write_seq = write_seq + 1 WHERE id = $1 RETURNING write_seq"

    sig { params(import: Import).returns(T::Boolean) }
    def self.claim?(import)
      Source.connection.exec_update(TAKE_SQL, "Hold source", [import.id, import.source_id]).positive?
    end

    sig { params(import: Import).void }
    def self.release(import)
      Source.connection.exec_update(RELEASE_SQL, "Release source", [import.id, import.source_id])
    end

    sig { params(import: Import).returns(T::Boolean) }
    def self.busy?(import)
      Source.where(id: import.source_id).where.not(held_by_import_id: [nil, import.id])
            .exists?(["EXISTS (SELECT 1 FROM imports WHERE imports.id = sources.held_by_import_id AND " \
                      "imports.status = 'applying')"])
    end

    sig { params(source_id: Integer).returns(Integer) }
    def self.write_seq(source_id)
      Source.where(id: source_id).pick(:write_seq).to_i
    end

    sig { params(source_id: Integer).returns(Integer) }
    def self.bump(source_id)
      Source.connection.select_value(BUMP_SQL, "Bump write_seq", [source_id]).to_i
    end
  end
end
