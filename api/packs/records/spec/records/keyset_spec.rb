# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Keyset do
  it "returns the page and the last record only when more follow" do
    expect(described_class.split([1, 2, 3], 2)).to eq([[1, 2], 2])
    expect(described_class.split([1, 2], 2)).to eq([[1, 2], nil])
  end
end
