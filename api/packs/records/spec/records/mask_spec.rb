# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Records::Mask do
  it "keeps only the first letter of the local part and of each name" do
    expect(described_class.email("ivan@shop.bg")).to eq("i***@shop.bg")
    expect(described_class.name("Иван Петров")).to eq("И*** П***")
    expect(described_class.name(nil)).to be_nil
  end
end
