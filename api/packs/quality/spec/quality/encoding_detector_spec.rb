# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Quality::EncodingDetector do
  it "keeps UTF-8 with or without a byte order mark" do
    expect(described_class.detect("Иван".b)).to eq(["UTF-8", false])
    expect(described_class.detect("\xEF\xBB\xBFid".b)).to eq(["UTF-8", false])
  end

  it "guesses Windows-1251 for Cyrillic text" do
    expect(described_class.detect("Иван Петров".encode("Windows-1251").b)).to eq(["Windows-1251", true])
  end

  it "guesses Windows-1252 for Latin text with single accents" do
    expect(described_class.detect("Müller, José".encode("Windows-1252").b)).to eq(["Windows-1252", true])
  end

  it "trusts a UTF-16 byte order mark only when the text has the zero bytes UTF-16 always carries" do
    expect(described_class.detect("юя,Иван\n".encode("Windows-1251").b)).to eq(["Windows-1251", true])
    expect(described_class.detect("яю,Иван\n".encode("Windows-1251").b)).to eq(["Windows-1251", true])
    expect(described_class.detect("\xFF\xFE".b + "id,Иван\n".encode("UTF-16LE").b)).to eq(["UTF-16LE", false])
  end

  it "accepts a valid character split across the read chunks and finds an invalid byte past the first chunk" do
    split = "#{"a" * (described_class::CHUNK - 1)}Ж\n"
    expect(described_class.first_invalid_utf8(csv_file(split))).to be_nil
    broken = "#{"a" * (described_class::CHUNK + 10)}\xFF tail\n".b
    expect(described_class.first_invalid_utf8(csv_file(broken, encoding: "BINARY"))).not_to be_nil
  end
end
