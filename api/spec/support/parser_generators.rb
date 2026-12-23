# typed: false
# frozen_string_literal: true

module ParserGenerators
  G = PropCheck::Generators
  GROUPINGS = { none: "", space: " ", nbsp: "\u00A0", thin: "\u202F", apostrophe: "'" }.freeze
  BULGARIAN = "АБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЬЮЯабвгдежзийклмнопрстуфхцчшщъьюя"
  ACCENTED = "éèêëàâäáíóöôúüûçñßÉÖÜ"
  AMOUNT_CHARS = "0123456789.,-+ '\u00A0eE€$".chars.freeze
  DATE_CHARS = "0123456789./-: TZ+".chars.freeze

  module_function

  def pick(*values)
    G.one_of(*values.map { |value| G.constant(value) })
  end

  def chars_from(alphabet, min: 0, max: 24)
    G.array(pick(*alphabet), min:, max:).map(&:join)
  end

  def amount
    G.fixed_hash(sign: pick("", "-", "+"), whole: G.choose(0..99_999_999_999),
                 fraction: chars_from(("0".."9").to_a, max: 4), mark: pick(".", ","),
                 grouping: pick(:none, :mark, :space, :nbsp, :thin, :apostrophe))
  end

  def other_mark(mark)
    mark == "," ? "." : ","
  end

  def format_amount(sign:, whole:, fraction:, mark:, grouping:)
    separator = grouping == :mark ? other_mark(mark) : GROUPINGS.fetch(grouping)
    digits = whole.to_s.reverse.scan(/\d{1,3}/).join(separator).reverse
    fraction.empty? ? "#{sign}#{digits}" : "#{sign}#{digits}#{mark}#{fraction}"
  end

  def expected_amount(sign:, whole:, fraction:, **)
    BigDecimal("#{sign}#{whole}.#{fraction.empty? ? "0" : fraction}")
  end

  def date
    G.choose(Date.new(1900, 1, 1).jd..Date.new(2100, 12, 31).jd).map { |jd| Date.jd(jd) }
  end

  def date_style
    G.fixed_hash(separator: pick(".", "/", "-"), padded: G.boolean)
  end

  def numeric_date(date, first:, separator:, padded:)
    parts = first == :day ? [date.day, date.month] : [date.month, date.day]
    shown = parts.map { |part| padded ? format("%02d", part) : part.to_s }
    [*shown, date.year.to_s].join(separator)
  end

  def bulgarian_text
    word = chars_from(BULGARIAN.chars, min: 2, max: 10)
    G.array(G.tuple(word, pick(" ", ", ", ";", " 12 ", "\n")), min: 1, max: 12).map(&:join)
  end

  def latin_text
    plain = chars_from(("a".."z").to_a, min: 1, max: 6)
    G.array(G.tuple(plain, pick(*ACCENTED.chars), plain), min: 1, max: 12)
     .map { |words| words.map(&:join).join(" ") }
  end

  def padded(text_gen)
    G.tuple(pick("", " ", "\t", "\u00A0 "), text_gen, pick("", " ", "  ")).map(&:join)
  end

  def cased(text_gen)
    G.tuple(text_gen, pick(:itself, :upcase, :downcase, :capitalize)).map { |text, style| text.public_send(style) }
  end

  def email
    local = chars_from([*("a".."z"), *("0".."9"), ".", "_", "+", "-"], min: 1, max: 20)
    domain = chars_from([*("a".."z"), *("0".."9"), "-"], min: 1, max: 12)
    tld = chars_from(("a".."z").to_a, min: 2, max: 6)
    padded(cased(G.tuple(local, domain, tld).map { |l, d, t| "#{l}@#{d}.#{t}" }))
  end

  def currency
    known = [*Quality::FieldParsers::ACTIVE_CURRENCIES, *Quality::FieldParsers::RETIRED_CURRENCIES.keys]
    padded(cased(G.frequency(3 => pick(*known), 1 => chars_from(("A".."Z").to_a, min: 3, max: 3))))
  end

  def external_id
    padded(chars_from([*("A".."Z"), *("a".."z"), *("0".."9"), "-", "_", ".", "/"], min: 1, max: 64))
  end

  def spaced_name
    word = G.one_of(chars_from([*("a".."z"), "é", "ü", "ж", "e\u0301"], min: 1, max: 8), G.printable_string)
    gap = pick(" ", "  ", "\t", "\n", "\r\n", "\u00A0", "\u2028", "\u202F", " \t ")
    G.array(G.tuple(gap, word), min: 1, max: 8).map(&:join)
  end

  def unicode_text
    G.printable_string.where { |text| text.exclude?(Quality::Decoder::REPLACEMENT) }
  end

  def cell
    plain = chars_from([*("a".."z"), *("0".."9"), " ", ".", "@"], min: 1, max: 8)
    quoted = chars_from([*("a".."z"), ",", ";", "|", "\t", " "], max: 8).map { |text| %("#{text}") }
    G.frequency(4 => plain, 1 => quoted)
  end

  def table
    G.fixed_hash(columns: G.choose(2..7), rows: G.choose(1..30), separator: pick(*Quality::DialectDetector::SEPARATORS))
     .bind do |shape|
       row = G.array(cell, min: shape[:columns], max: shape[:columns])
       G.array(row, min: shape[:rows], max: shape[:rows]).map { |rows| shape.merge(lines: rows) }
     end
  end
end
