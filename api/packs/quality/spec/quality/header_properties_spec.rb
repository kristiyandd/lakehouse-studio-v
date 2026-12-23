# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Quality::Header do
  let(:gen) { ParserGenerators }
  let(:cased) do
    word = gen.chars_from([*("a".."z"), *("0".."9")], min: 1, max: 6)
    PropCheck::Generators.tuple(word, gen.pick(:itself, :upcase, :capitalize)).map { |text, style| text.public_send(style) }
  end

  it "maps a header the same way whatever its case, padding and word separators" do
    words = PropCheck::Generators.array(cased, min: 1, max: 4)
    PropCheck.forall(words, gen.pick(" ", "-", "_", ".", "/", " - "), gen.pick("", " ", "  ")) do |parts, joint, pad|
      messy = "#{pad}#{parts.join(joint)}#{pad}"
      key = parts.join("_").downcase
      expect(described_class.canonical(messy)).to eq(described_class::ALIASES.fetch(key, key))
      expect(described_class.canonical(described_class.canonical(messy))).to eq(described_class.canonical(messy))
    end
  end

  it "accepts the required columns under any alias and in any order" do
    aliases = described_class::REQUIRED.index_with do |name|
      gen.pick(name, *described_class::ALIASES.select { |_, to| to == name }.keys)
    end
    PropCheck.forall(PropCheck::Generators.fixed_hash(aliases), PropCheck::Generators.integer) do |chosen, seed|
      cells = chosen.values.shuffle(random: Random.new(seed)).map { |name| name.tr("_", " ").upcase }
      mapped, issues = described_class.map(cells)
      expect([mapped.sort, issues]).to eq([described_class::REQUIRED.sort, []])
    end
  end
end
