# typed: false
# frozen_string_literal: true

require "csv"
require "optparse"

options = { rows: 500_000, bad: 0.02, seed: 7, changed: 0.0, out: "tmp/orders.csv" }
OptionParser.new do |parser|
  parser.on("--rows N", Integer) { |value| options[:rows] = value }
  parser.on("--bad RATIO", Float) { |value| options[:bad] = value }
  parser.on("--changed RATIO", Float) { |value| options[:changed] = value }
  parser.on("--seed N", Integer) { |value| options[:seed] = value }
  parser.on("--out PATH") { |value| options[:out] = value }
end.parse!

random = Random.new(options[:seed])
names = %w[Ivan Maria Georgi Elena Petar Nikol Anna Dimitar]
families = %w[Petrov Ivanova Georgiev Dimitrova Kolev Stoyanova]
currencies = %w[EUR EUR EUR USD GBP]
broken = [
  ->(row) { row[1] = "31.02.2026" },
  ->(row) { row[2] = "not-an-email" },
  ->(row) { row[4] = "12,3,4" },
  ->(row) { row[5] = "XXX" },
  ->(row) { row[0] = "" }
]

CSV.open(options[:out], "w", col_sep: ";") do |csv|
  csv << %w[external_id ordered_at customer_email customer_name amount currency]
  options[:rows].times do |index|
    customer = random.rand(options[:rows] / 4)
    cents = random.rand(1..500_000) + (random.rand < options[:changed] ? 1 : 0)
    row = [
      format("ORD-%08d", index),
      format("%<d>02d.%<m>02d.2025", d: random.rand(1..28), m: random.rand(1..12)),
      "customer#{customer}@example.com",
      "#{names[customer % names.size]} #{families[customer % families.size]}",
      format("%<units>d,%<cents>02d", units: cents / 100, cents: cents % 100),
      currencies[customer % currencies.size]
    ]
    broken[random.rand(broken.size)].call(row) if random.rand < options[:bad]
    csv << row
  end
end
