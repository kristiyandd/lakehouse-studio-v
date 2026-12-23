# typed: false
# frozen_string_literal: true

out = ARGV.fetch(0, "spec/fixtures/files/hard_cases")
head = "external_id,ordered_at,customer_email,customer_name,amount,currency\n"
row = lambda do |id, name = "Ann", amount = "10.00", date = "2026-01-02", email = "a@b.co"|
  "#{id},#{date},#{email},#{name},#{amount},EUR\n"
end
latin1 = "Ren\xE9e".b.force_encoding("UTF-8")
files = {
  "utf16_excel.csv" => "\uFEFF#{head.tr(",", "\t")}#{row.call("U-1", "Иван").tr(",", "\t")}".encode("UTF-16LE"),
  "bom_crlf.csv" => "\uFEFF#{head}#{row.call("B-1")}".gsub("\n", "\r\n"),
  "cr_only.csv" => "#{head}#{row.call("C-1")}#{row.call("C-2")}".tr("\n", "\r"),
  "header_only.csv" => head,
  "no_trailing_newline.csv" => "#{head}#{row.call("N-1")}#{row.call("N-2").chomp}",
  "unclosed_quote_last_line.csv" => "#{head}#{row.call("Q-1")}Q-2,2026-01-02,a@b.co,\"Ann,10.00,EUR\n",
  "newline_in_field.csv" => "#{head}F-1,2026-01-02,a@b.co,\"Ivan\nPetrov\",10.00,EUR\n",
  "header_variants.csv" => " Order ID ,DATE,E-Mail,Customer,Total,Currency\n#{row.call("H-1")}",
  "duplicate_header.csv" => "external_id,amount,ordered_at,customer_email,amount,currency\n" \
                            "D-1,1.00,2026-01-02,a@b.co,2.00,EUR\n",
  "one_huge_line.csv" => "#{head.chomp},#{"x" * 200_000}",
  "late_invalid_byte.csv" => "#{head}#{(1..2000).map { |n| row.call("L-#{n}") }.join}#{row.call("L-X", latin1)}".b,
  "mojibake.csv" => "#{head}#{row.call("M-1", "Ð˜Ð²Ð°Ð½ ÐŸÐµÑ‚Ñ€Ð¾Ð²")}",
  "numbers.csv" => "#{head}#{row.call("A-1", "Ann", "\"1\u00A0234.56\"")}#{row.call("A-2", "Ann", "(12.00)")}" \
                   "#{row.call("A-3", "Ann", "1e3")}#{row.call("A-4", "Ann", "123456789012")}" \
                   "#{row.call("A-5", "Ann", "1.23456")}#{row.call("00123")}",
  "dates.csv" => "#{head}#{%w[2025-02-29 2024-02-29 03.04.26 45678].each_with_index.map do |date, index|
    row.call("T-#{index + 1}", "Ann", "1.00", date)
  end.join}",
  "unicode_text.csv" => "#{head}#{row.call("X-1", "Jose\u0301")}#{row.call("X-2", "👩‍👩‍👧 Shop")}" \
                        "#{row.call("X-3", "Ivan", "1.00", "2026-01-02", "ivan@ex\u0430mple.com")}",
  "formula_everywhere.csv" => "#{head}=1+1,2026-01-02,a@b.co,Ann,10.00,EUR\n" \
                              "#{row.call("Z-2", "=HYPERLINK(\"\"x\"\")")}Z-3,2026-01-02,=cmd@x.co,Ann,10.00,EUR\n",
  "subscriptions.csv" => "#{head}#{(1..300).map { |n| row.call("S-#{n}", "Sub", "9.99", "2026-01-02", "c#{n}@b.co") }
                                          .join}",
  "one_customer.csv" => "#{head}#{(1..3000).map { |n| row.call("O-#{n}", "Ann", "#{n}.00") }.join}",
  "all_rejected.csv" => "#{head}#{(1..50).map { |n| row.call("R-#{n}", "Ann", "abc") }.join}"
}
files.each { |name, body| File.binwrite(File.join(out, name), body.b) }
$stdout.write("wrote #{files.size} files to #{out}\n")
