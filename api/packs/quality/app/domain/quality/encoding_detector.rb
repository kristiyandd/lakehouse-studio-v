# typed: strict
# frozen_string_literal: true

module Quality
  module EncodingDetector
    extend T::Sig

    UTF8_BOM = T.let("\xEF\xBB\xBF".b.freeze, String)
    CYRILLIC_RUN_SHARE = 0.5
    UTF16 = T.let({ "\xFF\xFE".b.freeze => "UTF-16LE", "\xFE\xFF".b.freeze => "UTF-16BE" }.freeze,
                  T::Hash[String, String])
    CHUNK = T.let(1 << 20, Integer)
    NUL = T.let("\x00".b.freeze, String)

    sig { params(bytes: String).returns([String, T::Boolean]) }
    def self.detect(bytes)
      raw = bytes.b
      utf16 = UTF16.find { |bom, _| raw.start_with?(bom) }&.last if raw.include?(NUL)
      return [utf16, false] if utf16
      return ["UTF-8", false] if raw.start_with?(UTF8_BOM) || raw.dup.force_encoding(Encoding::UTF_8).valid_encoding?

      [cyrillic_runs?(raw) ? "Windows-1251" : "Windows-1252", true]
    end

    sig { params(path: String).returns(T.nilable(String)) }
    def self.first_invalid_utf8(path)
      carry = "".b
      File.open(path, "rb") do |file|
        while (chunk = file.read(CHUNK))
          text = (carry + chunk).force_encoding(Encoding::UTF_8)
          cut = text.valid_encoding? ? text.bytesize : valid_prefix(text)
          return text.b if cut.nil?

          carry = text.b.byteslice(cut..).to_s
        end
      end
      carry.empty? ? nil : carry
    end

    sig { params(text: String).returns(T.nilable(Integer)) }
    def self.valid_prefix(text)
      (1..3).each do |tail|
        cut = text.bytesize - tail
        return cut if cut.positive? && text.byteslice(0, cut).to_s.valid_encoding?
      end
      nil
    end
    private_class_method :valid_prefix

    sig { params(raw: String).returns(T::Boolean) }
    def self.cyrillic_runs?(raw)
      high = 0
      in_run = 0
      bytes = raw.bytes
      bytes.each_with_index do |byte, index|
        next unless byte >= 0xC0

        high += 1
        in_run += 1 if bytes.fetch(index + 1, 0) >= 0xC0
      end
      high.positive? && in_run.fdiv(high) >= CYRILLIC_RUN_SHARE
    end
    private_class_method :cyrillic_runs?
  end
end
