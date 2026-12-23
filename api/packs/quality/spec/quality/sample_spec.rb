# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Quality::Sample do
  it "cuts a long file's sample at a line end so no character is split" do
    line = "X-1,2026-01-01,a@b.co,1.00,EUR,Иван Петров\n"
    path = csv_file("external_id,ordered_at,customer_email,amount,currency,customer_name\n#{line * 3000}")
    sample = described_class.read(path, nil)
    expect(sample).to have_attributes(encoding: "UTF-8", guessed: false, col_sep: ",")
    expect(sample.rows.last.size).to eq(6)
  end

  it "still reads the header when the sample ends inside a quoted line break" do
    header = "external_id,ordered_at,customer_email,amount,currency,customer_name\n"
    filler = "X-1,2026-01-01,a@b.co,1.00,EUR,Ann\n" * 1826
    quoted = "X-2,2026-01-01,a@b.co,1.00,EUR,\"two\n#{"x" * 3000}\"\n"
    path = csv_file("#{header}#{filler}#{quoted}#{filler}")
    cut = File.binread(path, described_class::BYTES).rindex("\n")
    expect(cut).to eq(header.size + filler.size + quoted.index("\n"))
    expect(described_class.read(path, nil).header.first).to eq("external_id")
  end

  it "ignores an encoding rule when the file is valid UTF-8" do
    path = csv_file("external_id,customer_name\nX-1,Иван\n")
    expect(described_class.read(path, "Windows-1251")).to have_attributes(encoding: "UTF-8", guessed: false)
  end

  it "calls the encoding a guess when a byte past the sample is not valid UTF-8" do
    head = "external_id,customer_name\n#{"X-1,Ann\n" * 10_000}"
    path = csv_file("#{head}X-2,Ren\xE9e\n".b, encoding: "BINARY")
    expect(described_class.read(path, nil)).to have_attributes(guessed: true, encoding: "Windows-1252")
  end

  it "reads an Excel Unicode Text export (UTF-16LE with BOM)" do
    path = csv_file("\uFEFFexternal_id\tcustomer_name\nX-1\tИван\n", encoding: "UTF-16LE")
    expect(described_class.read(path, nil)).to have_attributes(encoding: "UTF-16LE", guessed: false, col_sep: "\t",
                                                               header: %w[external_id customer_name])
  end
end
