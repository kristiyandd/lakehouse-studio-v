# typed: false
# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "Orders" do
  let(:user) { create(:user) }
  let(:owned) { create(:source, user_id: user.id) }
  let(:csv) do
    "external_id,ordered_at,customer_email,customer_name,amount,currency\nE-1,2026-01-02,ann@b.co,Ann,1.50,EUR\n"
  end

  before do
    sign_in(user)
    perform_enqueued_jobs { upload(owned, csv) }
    perform_enqueued_jobs { post "/api/v1/imports/#{response.parsed_body["id"]}/apply", headers: SignIn::ORIGIN }
  end

  path "/api/v1/orders" do
    get "Page the applied orders, customers masked" do
      produces "application/json"
      parameter name: :source_id, in: :query, type: :integer, required: false
      parameter name: :cursor, in: :query, type: :string, required: false

      response "200", "a page of orders" do
        schema OpenapiSchemas.ref("OrdersPage")
        let(:source_id) { owned.id }

        run_test!
      end
    end
  end
end
