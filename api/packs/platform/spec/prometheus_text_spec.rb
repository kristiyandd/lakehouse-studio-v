# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe PrometheusText do
  let(:family) do
    ->(samples) { PrometheusText::Family.new(name: "demo_things", help: "Things.", type: "gauge", samples:) }
  end

  it "writes help, type and one line per sample" do
    text = described_class.render([family.call([[{ status: "done" }, 3], [{}, 1.5]])])

    expect(text).to eq("# HELP demo_things Things.\n# TYPE demo_things gauge\n" \
                       "demo_things{status=\"done\"} 3\ndemo_things 1.500\n")
  end

  it "escapes backslashes, quotes and line breaks in label values" do
    text = described_class.render([family.call([[{ queue: "a\\b\"c\nd" }, 0]])])

    expect(text.lines.last).to eq("demo_things{queue=\"a\\\\b\\\"c\\nd\"} 0\n")
  end

  it "keeps a family with no samples as help and type only" do
    expect(described_class.render([family.call([])]).lines.size).to eq(2)
  end
end
