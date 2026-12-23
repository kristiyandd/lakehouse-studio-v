# Ruby rules by example

Avoid/use pairs for the rules in `docs/ruby.md` that only review catches. Read the pair for a rule when you write
code it covers, or when a checklist line points at it. The rule number is the link back; the rule text stays in
`docs/ruby.md`. Behaviour marked "checked 2026-12-22 on 4.0.10" was run on Ruby 4.0.10 in Docker.

## 1.2 Large input is streamed lazily

```ruby
# Avoid: the whole file becomes one array, then a second one
rows = CSV.read(path, headers: true).map { |row| parse(row) }

# Use: one row in memory at a time, written in slices
CSV.foreach(path, headers: true).lazy.map { |row| parse(row) }.each_slice(1_000) { |batch| writer.call(batch) }
```

## 1.4 Value objects are immutable

```ruby
# Avoid: a hash with silent nil defaults
amount = { cents: nil, currency: "EUR" }

# Use: every member mandatory; T::Struct in typed: strict files
Amount = Data.define(:cents, :currency)
Amount.new(cents: 1250, currency: "EUR")

class ParsedRow < T::Struct
  const :external_id, String
  const :amount_cents, Integer
end
```

## 1.5 Pattern matching has no silent fall-through

```ruby
# Avoid: a new shape lands in else and becomes a valid-looking row
case row
when Hash then build(row)
else nil
end

# Use: an unknown shape raises NoMatchingPatternError (checked 2026-12-22 on 4.0.10)
case row
in { "id" => String => id, "amount" => String => amount } then build(id:, amount:)
in { "id" => String => id, "status" => "void" } then void(id:)
end
```

## 1.11 Callbacks do not run business logic

```ruby
# Avoid: every save, test and console fix sends mail and recounts
class Import < ApplicationRecord
  after_save :notify_owner, :recount_rows
end

# Use: the service says what happens, and when
class Imports::Finish
  def call(import:)
    import.update!(status: :done)
    ImportMailer.with(import_id: import.id).finished.deliver_later
  end
end
```

## 1.14 `||=` does not memoise nil or false

```ruby
# Avoid: a missing setting is looked up on every call
def limit = @limit ||= settings.fetch_optional(:limit)

# Use
def limit
  return @limit if defined?(@limit)

  @limit = settings.fetch_optional(:limit)
end
```

## 3.2 and 3.4 A rescue is narrow and keeps the cause

```ruby
# Avoid: a typo in the code becomes a "bad row"
begin
  parse(row)
rescue Exception
  nil
end

# Use: only the errors a row can cause, counted with the reason, cause kept
begin
  parse(row)
rescue ArgumentError, Date::Error => e
  raise Imports::RowInvalid, "line #{lineno}: #{e.class}"
end
```

## 4.1 Numbers are parsed strictly

```ruby
# Avoid: "abc".to_i is 0 and "" is 0 (checked 2026-12-22 on 4.0.10)
quantity = raw.to_i

# Use: ArgumentError, then a counted reject
quantity = Integer(raw, 10, exception: false) or return reject(:quantity_not_integer)
```

## 4.2 Decimals go through the source's locale rule

```ruby
# Avoid: "12,50".to_f is 12.0
amount = raw.to_f

# Use: BigDecimal("1,5") raises (checked 2026-12-22 on 4.0.10), so convert by the declared rule first
amount = BigDecimal(source.decimal_comma? ? raw.delete(".").tr(",", ".") : raw)
```

## 4.3 Dates use a declared format

```ruby
# Avoid: Date.parse("May the 4th") is 2026-05-01 (checked 2026-12-22 on 4.0.10)
booked_on = Date.parse(raw)

# Use: "31/02/2026" raises Date::Error, which becomes a counted reject
booked_on = Date.strptime(raw, source.date_format)
```

## 5.1 and 5.2 Resources close on error

```ruby
# Avoid: an exception leaves the file open and the tempfile on disk
file = Tempfile.new("upload")
copy(upload, file)
import(file.path)

# Use
file = Tempfile.new("upload", binmode: true)
begin
  copy(upload, file)
  import(file.path)
ensure
  file.close!
end
```

## 6.2 and 6.4 Events carry ids, not values

```ruby
# Avoid: the e-mail and the raw row reach every log subscriber
Rails.logger.info("rejected #{row.inspect} for #{user.email}")

# Use: a hash payload (filtered) with ids and a reason code
Rails.event.notify("import.row_rejected", import_id: import.id, line: lineno, reason: "date_invalid")
```

## 7.3 Shell commands take an argv list

```ruby
# Avoid: a file name with "; rm -rf" runs it
system("pg_dump -f #{path} #{database}")

# Use
system("pg_dump", "--file", path.to_s, database, exception: true)
```

## 9.5 An invariant gets a property test

```ruby
# Avoid: three hand-picked cases
it "round-trips" do
  expect(Money.parse(Money.format(SAMPLE))).to eq(SAMPLE)
end

# Use: the invariant over generated values
it "round-trips any amount" do
  PropCheck.forall(PropCheck::Generators.integer) do |cents|
    expect(Money.parse(Money.format(cents))).to eq(cents)
  end
end
```

## 9.6 Time is frozen or passed in

```ruby
# Avoid: the spec fails on the last day of the month
expect(subscription.active?).to be(true)

# Use
travel_to(Time.zone.local(2026, 12, 22, 10)) { expect(subscription.active?).to be(true) }
```

## 10.3 A service returns a result value

```ruby
# Avoid: the caller must know to read errors after false
def call(file:) = valid?(file) ? save(file) : false

# Use
class Imports::Start
  Result = Data.define(:import, :rejected_count)

  def initialize(store: Imports::Store.new) = @store = store

  def call(file:, account:)
    import = @store.create(file:, account:)
    Result.new(import:, rejected_count: 0)
  end
end
```

## 10.4 Dependencies arrive as arguments

```ruby
# Avoid: hidden global, untestable without ENV
def client = HTTP.timeout(5).auth(ENV.fetch("PARTNER_TOKEN"))

# Use: built once at the composition root, passed in
def initialize(client:) = @client = client
```

## 11.1 Membership in a loop uses a Set

```ruby
# Avoid: O(n·k)
known = Customer.pluck(:external_id)
fresh = rows.reject { |row| known.include?(row.external_id) }

# Use: O(n + k)
known = Customer.where(external_id: rows.map(&:external_id)).pluck(:external_id).to_set
fresh = rows.reject { |row| known.include?(row.external_id) }
```

## 11.5 Money is BigDecimal

```ruby
# Avoid: 0.1 + 0.2 != 0.3
total = items.sum { |item| item.price.to_f }

# Use
total = items.sum(BigDecimal("0")) { |item| item.price }
```

## 13.1 Normalise before comparing text

```ruby
# Avoid: "Café" written with a combining accent does not match
same = name.downcase == other.downcase

# Use
def key(text) = text.unicode_normalize(:nfkc).downcase(:fold)
same = key(name) == key(other)
```

## 13.2 Encoding is detected and recorded

```ruby
# Avoid: every byte decodes as Windows-1252, so this never fails (checked 2026-12-22 on 4.0.10)
text = bytes.force_encoding("Windows-1252").encode("UTF-8")

# Use: UTF-8 first; anything else is a declared or detected encoding, recorded on the import
text = bytes.dup.force_encoding("UTF-8")
return quarantine(:encoding_not_utf8) unless text.valid_encoding? || import.declared_encoding
```
