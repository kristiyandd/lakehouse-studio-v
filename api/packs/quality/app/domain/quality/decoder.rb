# typed: strict
# frozen_string_literal: true

module Quality
  module Decoder
    extend T::Sig

    REPLACEMENT = "\uFFFD"

    sig { params(bytes: String, encoding: String).returns([String, Integer]) }
    def self.decode(bytes, encoding)
      raw = bytes.b.delete_prefix(EncodingDetector::UTF8_BOM)
      bom = raw.byteslice(0, 2).to_s
      raw = raw.byteslice(2..).to_s if encoding.start_with?("UTF-16") && EncodingDetector::UTF16.key?(bom)
      text = raw.force_encoding(encoding)
      utf8 = text.encode(Encoding::UTF_8, invalid: :replace, undef: :replace, replace: REPLACEMENT)
      [utf8.unicode_normalize(:nfc), utf8.count(REPLACEMENT)]
    end
  end
end
