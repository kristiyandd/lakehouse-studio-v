# typed: strict
# frozen_string_literal: true

require "zlib"

module Imports
  class LakeBatch
    extend T::Sig

    SCHEMA_VERSION = 1
    Value = T.type_alias { T::Hash[String, T.any(String, Integer, T::Boolean)] }

    sig { params(import: Import, dir: Pathname, hash: LakeHash).void }
    def initialize(import, dir:, hash: LakeHash.new)
      @import = import
      @dir = dir
      @hash = hash
      @user_id = T.let(T.must(import.source).user_id, Integer)
      @applied_seq = T.let(T.must(import.applied_seq), Integer)
    end

    sig { returns(Pathname) }
    def write
      @dir.mkpath
      totals = write_data
      publish(manifest_path, JSON.pretty_generate(manifest(*totals)))
      manifest_path
    end

    sig { returns(Pathname) }
    def manifest_path
      @dir.join("import-#{@import.id}.manifest.json")
    end

    private

    sig { returns([Integer, Integer]) }
    def write_data
      tmp = data_path.sub_ext(".tmp")
      totals = Zlib::GzipWriter.open(tmp.to_s) { |gzip| write_rows(gzip) }
      File.rename(tmp, data_path)
      totals
    end

    sig { params(gzip: Zlib::GzipWriter).returns([Integer, Integer]) }
    def write_rows(gzip)
      rows = T.let(0, Integer)
      checksum = T.let(0, Integer)
      Records::Export.each_batch(@import.id) do |batch, emails|
        batch.each { |row| gzip.write(JSON.generate(line(row, emails)), "\n") }
        rows += batch.size
        checksum += batch.sum { |row| @hash.row(row.external_id, row.digest) }
      end
      [rows, checksum]
    end

    sig { params(row: Records::Export::Row, emails: T::Hash[Integer, String]).returns(Value) }
    def line(row, emails)
      {
        "source_id" => row.source_id, "external_id" => row.external_id,
        "customer_key" => @hash.customer(@user_id, emails.fetch(row.customer_id)), "ordered_on" => row.ordered_on,
        "amount" => row.amount, "currency" => row.currency, "digest" => @hash.digest(row.digest),
        "import_id" => @import.id, "line" => row.line, "applied_seq" => @applied_seq
      }
    end

    sig { params(rows: Integer, checksum: Integer).returns(Value) }
    def manifest(rows, checksum)
      {
        "schema_version" => SCHEMA_VERSION, "import_id" => @import.id, "source_id" => @import.source_id,
        "applied_seq" => @applied_seq, "rows" => rows, "checksum" => checksum.to_s,
        "reconciled" => @import.reconciliation.to_h["ok"] == true,
        "created" => @import.count(:created), "updated" => @import.count(:updated),
        "data" => data_path.basename.to_s, "data_sha256" => Digest::SHA256.file(data_path).hexdigest
      }
    end

    sig { params(path: Pathname, body: String).void }
    def publish(path, body)
      tmp = path.sub_ext(".tmp")
      tmp.write(body)
      File.rename(tmp, path)
    end

    sig { returns(Pathname) }
    def data_path
      @dir.join("import-#{@import.id}.ndjson.gz")
    end
  end
end
