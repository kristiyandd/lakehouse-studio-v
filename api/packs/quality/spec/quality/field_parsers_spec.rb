# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Quality::FieldParsers do
  describe ".amount" do
    it "refuses amounts the orders table cannot hold instead of failing the apply" do
      expect { described_class.amount("123456789012", ".") }
        .to raise_error(described_class::Invalid, "amount_out_of_range")
      expect { described_class.amount("1.23456", ".") }.to raise_error(described_class::Invalid, "amount_out_of_range")
      expect(described_class.amount("99999999999.9999", ".")).to eq(BigDecimal("99999999999.9999"))
    end

    it "reads a decimal comma with dot thousands" do
      expect(described_class.amount("1.234,50", ",")).to eq(BigDecimal("1234.50"))
    end

    it "reads non-breaking spaces as thousands" do
      expect(described_class.amount("1\u00A0234,5", ",")).to eq(BigDecimal("1234.5"))
    end

    it "reads a dot decimal with comma thousands" do
      expect(described_class.amount("-1,234.50", ".")).to eq(BigDecimal("-1234.50"))
    end

    it "refuses a comma decimal in a dot file instead of reading 12,5 as 125" do
      expect { described_class.amount("12,5", ".") }.to raise_error(Quality::FieldParsers::Invalid, "invalid_amount")
    end

    it "refuses text, currency signs and exponents" do
      %w[abc €12.50 1e5 12.5.6].each do |raw|
        expect { described_class.amount(raw, ".") }.to raise_error(Quality::FieldParsers::Invalid)
      end
    end

    it "reports an empty amount as missing" do
      expect { described_class.amount("  ", ".") }.to raise_error(Quality::FieldParsers::Invalid, "missing")
    end
  end

  describe ".date" do
    it "reads ISO dates with a time" do
      expect(described_class.date("2026-03-04T10:00:00Z", Quality::DateOrder::Unknown)).to eq(Date.new(2026, 3, 4))
    end

    it "refuses 31/02 instead of rolling it to March" do
      expect { described_class.date("31/02/2026", Quality::DateOrder::DayFirst) }
        .to raise_error(Quality::FieldParsers::Invalid, "invalid_date")
    end

    it "calls 03/04 ambiguous while the order is unknown" do
      expect { described_class.date("03/04/2026", Quality::DateOrder::Unknown) }
        .to raise_error(Quality::FieldParsers::Ambiguous)
    end

    it "reads 03/04 by the settled order" do
      expect(described_class.date("03/04/2026", Quality::DateOrder::DayFirst)).to eq(Date.new(2026, 4, 3))
      expect(described_class.date("03/04/2026", Quality::DateOrder::MonthFirst)).to eq(Date.new(2026, 3, 4))
    end

    it "reads a day above 12 without asking" do
      expect(described_class.date("25.03.2026", Quality::DateOrder::Unknown)).to eq(Date.new(2026, 3, 25))
    end

    it "refuses prose that Date.parse would accept" do
      expect { described_class.date("May the 4th", Quality::DateOrder::DayFirst) }
        .to raise_error(Quality::FieldParsers::Invalid)
    end
  end

  describe "text fields" do
    it "normalises email case and refuses a broken one" do
      expect(described_class.email(" Ann@Shop.EU ")).to eq("ann@shop.eu")
      expect { described_class.email("ann@shop") }.to raise_error(Quality::FieldParsers::Invalid, "invalid_email")
    end

    it "refuses formula characters in an order id" do
      expect { described_class.external_id("=HYPERLINK(1)") }.to raise_error(Quality::FieldParsers::Invalid)
    end

    it "accepts active and retired currencies only" do
      expect(described_class.currency("eur")).to eq("EUR")
      expect(described_class.currency("BGN")).to eq("BGN")
      expect { described_class.currency("EURO") }.to raise_error(Quality::FieldParsers::Invalid)
    end

    it "accepts a 254-character email and a 200-character name, the sizes the customer columns must hold" do
      email = "#{"\u{20000}" * 249}@x.co"
      expect(described_class.email(email).length).to eq(254)
      expect(described_class.name("\u{20000}" * 200).length).to eq(200)
      expect { described_class.email("a#{email}") }.to raise_error(described_class::Invalid, "invalid_email")
    end

    it "trims the no-break and zero-width spaces spreadsheets leave around a value" do
      expect(described_class.email("\u00A0Ann@Shop.EU\u200B")).to eq("ann@shop.eu")
      expect(described_class.external_id("\uFEFFE-1\u202F")).to eq("E-1")
      expect(described_class.currency("\u00A0eur")).to eq("EUR")
      expect(described_class.date("\u00A02026-03-04", Quality::DateOrder::Iso)).to eq(Date.new(2026, 3, 4))
    end

    it "composes decomposed accents into one form" do
      expect(described_class.name("Jose\u0301  Müller")).to eq("José Müller")
    end
  end
end
