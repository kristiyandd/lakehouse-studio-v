# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe BulkCopy do
  it "streams rows with NULLs, quotes and tabs intact" do
    ActiveRecord::Base.connection.execute("CREATE TEMP TABLE copied (a text, b integer)")
    described_class.into("copied", %w[a b], [["x\t\"y\"\nz", 1], [nil, 2]])
    rows = ActiveRecord::Base.connection.select_rows("SELECT a, b FROM copied ORDER BY b")
    expect(rows).to eq([["x\t\"y\"\nz", 1], [nil, 2]])
  end
end
