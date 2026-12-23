# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Quality::EncodingDetector do
  let(:gen) { ParserGenerators }
  let(:detect_and_decode) do
    lambda do |bytes|
      encoding, guessed = described_class.detect(bytes)
      [encoding, guessed, *Quality::Decoder.decode(bytes, encoding)]
    end
  end

  it "reads any text back from UTF-8, with or without a BOM" do
    PropCheck.forall(gen.unicode_text, PropCheck::Generators.boolean) do |text, bom|
      bytes = (bom ? described_class::UTF8_BOM : "".b) + text.encode("UTF-8").b
      expect(detect_and_decode.call(bytes)).to eq(["UTF-8", false, text.unicode_normalize(:nfc), 0])
    end
  end

  it "reads any CSV text back from UTF-16 with a BOM, either byte order" do
    PropCheck.forall(gen.unicode_text.map { |line| "#{line}\n" }, gen.pick("UTF-16LE", "UTF-16BE")) do |text, encoding|
      bytes = described_class::UTF16.key(encoding) + text.encode(encoding).b
      expect(detect_and_decode.call(bytes)).to eq([encoding, false, text.unicode_normalize(:nfc), 0])
    end
  end

  it "calls Bulgarian text in Windows-1251 a guess and reads it back" do
    PropCheck.forall(gen.bulgarian_text) do |text|
      expect(detect_and_decode.call(text.encode("Windows-1251").b)).to eq(["Windows-1251", true, text, 0])
    end
  end

  it "keeps Western text with lone accents in Windows-1252 and reads it back" do
    PropCheck.forall(gen.latin_text) do |text|
      expect(detect_and_decode.call(text.encode("Windows-1252").b)).to eq(["Windows-1252", true, text, 0])
    end
  end

  it "hands the parsers valid UTF-8 for any bytes, whatever encoding is chosen" do
    bytes = PropCheck::Generators.array(PropCheck::Generators.choose(0..255), max: 64).map { |all| all.pack("C*") }
    encodings = gen.pick("UTF-8", "UTF-16LE", "UTF-16BE", "Windows-1251", "Windows-1252")
    PropCheck.forall(bytes, encodings, PropCheck::Generators.boolean) do |raw, encoding, bom|
      text, = Quality::Decoder.decode((bom ? described_class::UTF8_BOM : "".b) + raw, encoding)
      expect([text.encoding, text.valid_encoding?]).to eq([Encoding::UTF_8, true])
    end
  end

  it "finds a bad byte wherever the chunks cut a character, and only then" do
    stub_const("Quality::EncodingDetector::CHUNK", 5)
    PropCheck.forall(gen.unicode_text, PropCheck::Generators.boolean) do |text, broken|
      bytes = text.encode("UTF-8").b
      bytes = bytes.byteslice(0, bytes.bytesize / 2) + "\xFF".b + bytes.byteslice((bytes.bytesize / 2)..) if broken
      Tempfile.create(["sample", ".csv"], binmode: true) do |file|
        file.write(bytes)
        file.flush
        expect(described_class.first_invalid_utf8(file.path).nil?).to eq(!broken)
      end
    end
  end
end
