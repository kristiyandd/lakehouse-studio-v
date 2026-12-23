# typed: strict
# frozen_string_literal: true

module Imports
  module LakeExport
    extend T::Sig

    APPLIED = %w[done superseded failed].freeze

    sig { returns(Pathname) }
    def self.dir
      Pathname(ENV.fetch("LAKE_DIR") { Rails.root.join("tmp/lake").to_s })
    end

    sig { returns(T::Array[Pathname]) }
    def self.pending
      hash = LakeHash.new
      Import.includes(:source).where(status: APPLIED, exported_at: nil).where.not(applied_seq: nil)
            .order(:applied_seq).filter_map { |import| write(import, hash:) }
    end

    sig { params(import: Import, dir: Pathname, hash: LakeHash).returns(T.nilable(Pathname)) }
    def self.write(import, dir: self.dir, hash: LakeHash.new)
      return nil unless APPLIED.include?(import.status) && import.applied_seq

      batch = LakeBatch.new(import, dir:, hash:)
      return batch.manifest_path if import.exported_at

      batch.write.tap { import.update!(exported_at: Time.current) }
    end

    sig { params(external_id: String, digest: String).returns(Integer) }
    def self.row_hash(external_id, digest)
      LakeHash.row_hash(external_id, digest)
    end

    sig { params(source_id: Integer).returns([Integer, Integer]) }
    def self.source_checksum(source_id)
      hash = LakeHash.new
      rows = T.let(0, Integer)
      sum = T.let(0, Integer)
      Records::Export.each_digest_batch(source_id) do |pairs|
        rows += pairs.size
        sum += pairs.sum { |external_id, digest| hash.row(external_id, digest) }
      end
      [rows, sum]
    end
  end
end
