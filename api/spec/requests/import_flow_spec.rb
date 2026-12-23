# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Import flow" do
  let(:user) { create(:user) }
  let(:source) { create(:source, user_id: user.id) }
  let(:origin) { SignIn::ORIGIN }
  let(:file) do
    "Order ID;Date;E-mail;Customer;Total;Currency\n" \
      "A-1;03/04/2026;ivan@shop.bg;Иван Петров;1.234,50;EUR\n" \
      "A-2;05/04/2026;broken-email;Ann;10,00;EUR\n" \
      "A-3;13/04/2026;maria@shop.bg;Мария;99,90;EUR\n" \
      "A-3;14/04/2026;maria@shop.bg;Мария;99,90;EUR\n"
  end
  let(:body) { -> { response.parsed_body } }
  let(:import_json) do
    lambda do |id|
      get "/api/v1/imports/#{id}"
      response.parsed_body
    end
  end
  let(:header) { "external_id,ordered_at,customer_email,amount,currency\n" }

  before { sign_in(user) }

  it "takes a messy file through review, a settled rule and apply, and keeps PII encrypted" do
    perform_enqueued_jobs { upload(source, file, encoding: "Windows-1251") }
    expect(response).to have_http_status(:accepted)
    id = body.call["id"]

    first = import_json.call(id)
    expect(first).to include("status" => "review")
    expect(first["dialect"]).to include("encoding" => "Windows-1251", "col_sep" => ";", "decimal_mark" => ",")
    expect(first["counts"]).to include("rows" => 4, "rejected" => 2, "ambiguous" => 0)

    get "/api/v1/imports/#{id}/issues"
    expect(body.call["groups"].pluck("code")).to include("invalid_email", "repeated_in_file", "encoding_guessed").or(
      include("invalid_email", "repeated_in_file")
    )

    perform_enqueued_jobs do
      post "/api/v1/imports/#{id}/resolutions", params: { encoding: "Windows-1251" }, as: :json, headers: origin
    end
    expect(response).to have_http_status(:accepted)
    expect(import_json.call(id)).to include("status" => "ready")
    expect(source.reload.rules).to eq("encoding" => "Windows-1251")

    perform_enqueued_jobs { post "/api/v1/imports/#{id}/apply", headers: origin }
    expect(import_json.call(id)).to include("status" => "done")
    expect(import_json.call(id)["counts"]).to include("created" => 2, "updated" => 0)

    get "/api/v1/orders"
    expect(body.call["orders"].map { |o| [o["external_id"], o["amount"], o["customer"]["email"]] })
      .to contain_exactly(["A-1", "1234.5", "i***@shop.bg"], ["A-3", "99.9", "m***@shop.bg"])
    expect(body.call["orders"].find { |o| o["external_id"] == "A-1" }["customer"]["name"]).to eq("И*** П***")

    raw = ActiveRecord::Base.connection.select_rows("SELECT email, name FROM customers").flatten
    expect(raw.join).not_to include("shop.bg", "Иван")
    payloads = ActiveRecord::Base.connection.select_values("SELECT payload FROM import_rows WHERE payload IS NOT NULL")
    expect(payloads.join).not_to include("shop.bg")
  end

  it "asks about 03/04 dates once and applies the answer to the next file of the source" do
    text = "#{header}B-1,03/04/2026,a@b.co,1.00,EUR\nB-2,01/02/2026,a@b.co,2.00,EUR\n"
    perform_enqueued_jobs { upload(source, text) }
    id = body.call["id"]
    expect(import_json.call(id)).to include("status" => "review")
    expect(import_json.call(id)["counts"]).to include("ambiguous" => 2)

    perform_enqueued_jobs do
      post "/api/v1/imports/#{id}/resolutions", params: { date_order: "dmy" }, as: :json, headers: origin
    end
    expect(import_json.call(id)).to include("status" => "ready")
    expect(import_json.call(id)["counts"]).to include("accepted" => 2, "to_create" => 2)

    perform_enqueued_jobs { upload(source, text.sub("B-2,01/02", "B-3,05/06"), name: "next.csv") }
    expect(import_json.call(body.call["id"])).to include("status" => "ready")
  end

  it "treats the same bytes as a duplicate and a new version as a diff" do
    text = "#{header}C-1,2026-01-02,a@b.co,1.00,EUR\nC-2,2026-01-03,a@b.co,2.00,EUR\n"
    perform_enqueued_jobs { upload(source, text) }
    first = body.call["id"]
    perform_enqueued_jobs { post "/api/v1/imports/#{first}/apply", headers: origin }

    upload(source, text, name: "again.csv")
    expect(response).to have_http_status(:ok)
    expect(body.call).to include("status" => "duplicate", "duplicate_of" => first)

    perform_enqueued_jobs do
      upload(source, "#{text.sub("2.00", "2.50")}C-3,2026-01-04,b@b.co,3.00,EUR\n", name: "v2.csv")
    end
    expect(import_json.call(body.call["id"])["counts"]).to include("to_create" => 1, "to_update" => 1, "unchanged" => 1)
  end

  it "warns about a probable duplicate order under another id" do
    text = "#{header}D-1,2026-01-02,a@b.co,5.00,EUR\nD-9,2026-01-02,a@b.co,5.00,EUR\n"
    perform_enqueued_jobs { upload(source, text) }
    get "/api/v1/imports/#{body.call["id"]}/issues"
    expect(body.call["groups"]).to include(include("code" => "possible_duplicate", "count" => 1, "values" => ["D-1"]))
  end

  it "refuses binary files, foreign origins and other users' imports" do
    upload(source, "PK\u0003\u0004zip", name: "orders.xlsx", type: "application/octet-stream")
    expect(response).to have_http_status(:unsupported_media_type)

    post "/api/v1/sources", params: { name: "X" }, as: :json, headers: { "Origin" => "https://evil.example" }
    expect(response).to have_http_status(:forbidden)

    other = create(:source)
    upload(other, "a,b\n1,2\n")
    expect(response).to have_http_status(:not_found)
  end

  it "requires a session" do
    delete "/api/v1/session", headers: origin
    get "/api/v1/imports"
    expect(response).to have_http_status(:unauthorized)
  end
end
