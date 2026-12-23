# typed: true
# frozen_string_literal: true

module Imports
  module Upload
    extend T::Sig

    MAX_BYTES = 50 * 1024 * 1024
    SNIFF_BYTES = 8192
    UTF16_BOMS = ["\xFF\xFE".b, "\xFE\xFF".b].freeze
    BINARY_STARTS = ["PK\x03\x04".b, "%PDF".b, "\xD0\xCF\x11\xE0".b].freeze
    TEXT_TYPES = %w[text/csv text/tab-separated-values text/plain application/csv application/vnd.ms-excel
                    application/octet-stream].freeze

    sig do
      params(source: Source, io: T.any(StringIO, Tempfile), filename: String,
             content_type: T.nilable(String)).returns(Result)
    end
    def self.call(source:, io:, filename:, content_type:)
      refusal = refusal(io, content_type)
      return Result.fail(refusal) if refusal

      name = filename[0, 255].to_s
      checksum = sha256(io)
      live = live_import(source, checksum)
      live = nil if live && overtaken?(live)
      Result.ok(live ? duplicate(live, name) : create(source, io, name, checksum), created: true)
    rescue ActiveRecord::RecordNotUnique
      Result.ok(duplicate(live_import(source, T.must(checksum)) || raise, name.to_s), created: true)
    end

    sig { params(io: T.any(StringIO, Tempfile), content_type: T.nilable(String)).returns(T.nilable(Symbol)) }
    def self.refusal(io, content_type)
      return :empty if io.size.to_i <= 0
      return :too_large if io.size > MAX_BYTES

      :not_text unless text?(io, content_type)
    end
    private_class_method :refusal

    sig { params(source: Source, checksum: String).returns(T.nilable(Import)) }
    def self.live_import(source, checksum)
      source.imports.live.find_by(checksum:)
    end
    private_class_method :live_import

    sig { params(live: Import).returns(T::Boolean) }
    def self.overtaken?(live)
      return false unless live.done?

      later = T.must(live.source).imports.where(status: "done").where(Import.arel_table[:id].gt(live.id)).exists?
      live.update!(status: :superseded) if later
      later
    end
    private_class_method :overtaken?

    sig { params(io: T.any(StringIO, Tempfile), content_type: T.nilable(String)).returns(T::Boolean) }
    def self.text?(io, content_type)
      head = io.read(SNIFF_BYTES).to_s.b
      io.rewind
      TEXT_TYPES.include?(content_type.to_s.split(";").first.to_s.strip) && plain_bytes?(head)
    end
    private_class_method :text?

    sig { params(head: String).returns(T::Boolean) }
    def self.plain_bytes?(head)
      bom = UTF16_BOMS.include?(head.byteslice(0, 2).to_s)
      body = bom ? head.byteslice(2..).to_s : head
      (bom || head.exclude?("\x00".b)) && BINARY_STARTS.none? { |magic| body.start_with?(magic) }
    end
    private_class_method :plain_bytes?

    sig { params(io: T.any(StringIO, Tempfile)).returns(String) }
    def self.sha256(io)
      digest = Digest::SHA256.new
      while (chunk = io.read(1 << 20))
        digest.update(chunk)
      end
      io.rewind
      digest.hexdigest
    end
    private_class_method :sha256

    sig { params(source: Source, io: T.any(StringIO, Tempfile), filename: String, checksum: String).returns(Import) }
    def self.create(source, io, filename, checksum)
      import = source.imports.new(filename:, byte_size: io.size, checksum:, status: :queued)
      import.file.attach(io:, filename:, content_type: "text/csv", identify: false)
      import.save!
      InspectJob.perform_later(import.id)
      import
    end
    private_class_method :create

    sig { params(original: Import, filename: String).returns(Import) }
    def self.duplicate(original, filename)
      T.must(original.source).imports.create!(
        filename:, byte_size: original.byte_size, checksum: original.checksum, status: :duplicate,
        duplicate_of: original, counts: original.counts, dialect: original.dialect, finished_at: Time.current
      )
    end
    private_class_method :duplicate
  end
end
