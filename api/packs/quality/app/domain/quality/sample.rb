# typed: strict
# frozen_string_literal: true

require "csv"

module Quality
  class Sample < T::Struct
    extend T::Sig

    BYTES = T.let(64 * 1024, Integer)
    MAX_DROPPED = 50

    const :encoding, String
    const :guessed, T::Boolean
    const :col_sep, String
    const :header, T::Array[String]
    const :rows, T::Array[T::Array[T.nilable(String)]]

    sig { params(path: String, encoding: T.nilable(String)).returns(Sample) }
    def self.read(path, encoding)
      bytes = File.binread(path, BYTES).to_s
      detected, guessed = EncodingDetector.detect(bytes)
      bytes = cut(bytes, detected) if File.size(path) > BYTES
      detected, guessed = recheck(path, detected, guessed)
      chosen = guessed ? encoding || detected : detected
      text, = Decoder.decode(bytes, chosen)
      col_sep = DialectDetector.col_sep(text)
      header, *rows = parse(text.lines, col_sep)
      new(encoding: chosen, guessed: guessed && encoding.nil?, col_sep:, header: (header || []).map(&:to_s), rows:)
    end

    NEWLINES = T.let({ "UTF-16LE" => "\n\x00".b, "UTF-16BE" => "\x00\n".b }.freeze, T::Hash[String, String])

    sig { params(bytes: String, encoding: String).returns(String) }
    def self.cut(bytes, encoding)
      newline = NEWLINES.fetch(encoding, "\n".b)
      at = bytes.b.rindex(newline)
      at ? bytes.b.byteslice(0, at + newline.bytesize).to_s : bytes
    end
    private_class_method :cut

    sig { params(path: String, detected: String, guessed: T::Boolean).returns([String, T::Boolean]) }
    def self.recheck(path, detected, guessed)
      return [detected, guessed] unless detected == "UTF-8" && File.size(path) > BYTES

      broken = EncodingDetector.first_invalid_utf8(path)
      broken ? [EncodingDetector.detect(broken).first, true] : [detected, guessed]
    end
    private_class_method :recheck

    sig { params(lines: T::Array[String], col_sep: String).returns(T::Array[T::Array[T.nilable(String)]]) }
    def self.parse(lines, col_sep)
      lines.size.downto([lines.size - MAX_DROPPED, 1].max) do |count|
        return CSV.parse(lines.first(count).join, col_sep:, liberal_parsing: true).map { |row| row.map { |c| c&.to_s } }
      rescue CSV::MalformedCSVError
        next
      end
      []
    end
    private_class_method :parse

    sig { params(index: T.nilable(Integer)).returns(T::Array[String]) }
    def column(index)
      return [] if index.nil?

      rows.filter_map { |row| row[index] }
    end
  end
end
