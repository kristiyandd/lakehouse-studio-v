# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Quality::Inspector do
  let(:today) { Date.new(2026, 12, 22) }
  let(:header) { "Order ID;Date;E-mail;Customer;Total;Currency\n" }

  let(:inspect_file) do
    lambda do |path, rules = Quality::Rules.new|
      inspector = described_class.new(path:, rules:, today:)
      rows = []
      inspector.each_row { |row| rows << row }
      [inspector, rows]
    end
  end

  it "reads a Windows-1251 file with semicolons and decimal commas" do
    path = csv_file("#{header}A-1;25.03.2026;ivan@shop.bg;Иван Петров;1.234,50;EUR\n", encoding: "Windows-1251")
    inspector, rows = inspect_file.call(path)

    expect(inspector.dialect).to have_attributes(encoding: "Windows-1251", col_sep: ";", decimal_mark: ",")
    expect(rows.first.order).to have_attributes(name: "Иван Петров", amount: BigDecimal("1234.50"))
    expect(inspector.file_issues.map(&:code)).to eq(["encoding_guessed"])
  end

  it "strips a UTF-8 byte order mark from the first header" do
    path = csv_file("external_id,ordered_at,customer_email,amount,currency\nA-1,2026-01-02,a@b.co,10.00,EUR\n",
                    bom: true)
    inspector, rows = inspect_file.call(path)

    expect(inspector.file_issues).to be_empty
    expect(rows.first).to be_accepted
  end

  it "holds every 03/04 date as an ambiguity until the source settles the order" do
    path = csv_file("#{header}A-1;03/04/2026;a@b.co;Ann;10,00;EUR\nA-2;01/02/2026;a@b.co;Ann;5,00;EUR\n")
    _, rows = inspect_file.call(path)
    expect(rows.flat_map(&:issues).map(&:severity).uniq).to eq([Quality::Severity::Ambiguity])

    _, settled = inspect_file.call(path, Quality::Rules.new(date_order: Quality::DateOrder::DayFirst))
    expect(settled.map { |row| row.order&.ordered_on }).to eq([Date.new(2026, 4, 3), Date.new(2026, 2, 1)])
  end

  it "flags bad rows by line and keeps PII out of the issue" do
    text = "#{header}A-1;25.03.2026;broken-email;=cmd|' /C calc'!A0;10,00;EUR\n" \
           "A-2;25.03.2027;a@b.co;Ann;-5,00;BGN\nA-2;26.03.2026;a@b.co;Ann;5,00;EUR\nA-3;26.03.2026\n"
    _, rows = inspect_file.call(csv_file(text))

    expect(rows.flat_map(&:issues).map { |issue| [issue.line, issue.code] }).to include(
      [2, "invalid_email"], [2, "formula_like"], [3, "future_date"], [3, "negative_amount"],
      [3, "retired_currency"], [4, "repeated_in_file"], [5, "wrong_cell_count"]
    )
    expect(rows.flat_map(&:issues).select { |i| i.field.start_with?("customer_") }.map(&:value)).to all(be_nil)
    expect(rows.map(&:accepted?)).to eq([false, true, false, false])
  end

  it "reports missing, renamed and extra columns from the header" do
    path = csv_file("order_number,created_at,email,total,notes\nA-1,2026-01-02,a@b.co,1.00,x\n")
    inspector, rows = inspect_file.call(path)

    expect(inspector.file_issues.map { |i| [i.field, i.code] })
      .to contain_exactly(%w[currency missing_column], %w[notes unknown_column])
    expect(rows.first.issues.map(&:code)).to eq(["missing"])
  end

  it "stops at broken quoting and says from which line" do
    path = csv_file("#{header}A-1;25.03.2026;a@b.co;Ann;1,00;EUR\nA-2;\"25.03.2026;a@b.co;Ann;1,00;EUR\n")
    inspector, rows = inspect_file.call(path)

    expect(rows.size).to eq(1)
    expect(inspector.file_issues.map(&:code)).to include("malformed_csv")
  end

  it "finds a repeated order id even while the row's date is still ambiguous" do
    path = csv_file("#{header}A-1;03/04/2026;a@b.co;Ann;1,00;EUR\nA-1;05/04/2026;a@b.co;Ann;1,00;EUR\n")
    _, rows = inspect_file.call(path)
    expect(rows.last.issues.map(&:code)).to contain_exactly("ambiguous_date", "repeated_in_file")
  end

  it "reads on past quotes inside an unquoted cell, as spreadsheet formulas write them" do
    path = csv_file("#{header}A-1;25.03.2026;a@b.co;=HYPERLINK(\"http://x\");1,00;EUR\nA-2;25.03.2026;a@b.co;Ann;2,00;EUR\n")
    inspector, rows = inspect_file.call(path)
    expect(rows.map(&:line)).to eq([2, 3])
    expect(rows.first.issues.map(&:code)).to eq(["formula_like"])
    expect(inspector.file_issues).to be_empty
  end

  it "keeps an email out of the issue when an unquoted comma shifts the cells" do
    text = "external_id,ordered_at,customer_name,customer_email,amount,currency\n" \
           "A1,2026-01-02,Petrov, Ivan,ivan@x.bg,12.5,EUR\n"
    path = csv_file(text)
    _, rows = inspect_file.call(path)
    expect(rows.first.issues.filter_map(&:value).join).not_to include("@")
  end

  it "keeps a name fragment out of the issue when a comma in the name shifts the cells" do
    text = "external_id,ordered_at,customer_email,customer_name,amount,currency\n" \
           "A1,2026-01-02,a@b.co,Lee, Ann,1.10,EUR\n"
    _, rows = inspect_file.call(csv_file(text))
    expect(rows.first.issues.map(&:value)).to all(be_nil)
  end

  it "asks about a d/m date that comes after an all-ISO sample" do
    expect { Quality::FieldParsers.date("03/04/2026", Quality::DateOrder::Iso) }.to raise_error(Quality::FieldParsers::Ambiguous)
  end

  it "holds 1.234 and 12.500 as ambiguous until the decimal mark is settled" do
    path = csv_file("#{header}A-1;25.03.2026;a@b.co;Ann;1.234;EUR\nA-2;26.03.2026;a@b.co;Ann;12.500;EUR\n")
    inspector, rows = inspect_file.call(path)
    expect(inspector.dialect.decimal_mark_guessed).to be(true)
    expect(rows.flat_map(&:issues).map(&:code)).to eq(%w[ambiguous_amount ambiguous_amount])

    _, settled = inspect_file.call(path, Quality::Rules.new(decimal_mark: ","))
    expect(settled.map { |row| row.order&.amount }).to eq([BigDecimal(1234), BigDecimal(12_500)])
  end

  it "stops with invalid_bytes when the chosen encoding does not fit a later byte" do
    path = csv_file("#{header}A-1;25.03.2026;a@b.co;Ren\xE9e;1,00;EUR\n".b, encoding: "BINARY")
    inspector, = inspect_file.call(path, Quality::Rules.new(encoding: "UTF-8"))
    expect(inspector.file_issues.map(&:code)).to include("invalid_bytes")
  end

  it "reads every row of a UTF-16 file" do
    text = "\uFEFFexternal_id\tordered_at\tcustomer_email\tamount\tcurrency\nU-1\t2026-01-02\ta@b.co\t5.00\tEUR\n"
    _, rows = inspect_file.call(csv_file(text, encoding: "UTF-16LE"))
    expect(rows.map { |row| row.order&.external_id }).to eq(["U-1"])
  end

  it "skips blank lines" do
    path = csv_file("#{header}\n;;;;;\nA-1;25.03.2026;a@b.co;Ann;1,00;EUR\n")
    _, rows = inspect_file.call(path)
    expect(rows.size).to eq(1)
  end
end
