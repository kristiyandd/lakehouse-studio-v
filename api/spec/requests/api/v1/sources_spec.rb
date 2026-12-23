# typed: false
# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "Sources" do
  let(:user) { create(:user) }
  let(:origin) { SignIn::ORIGIN["Origin"] }

  before { sign_in(user) }

  path "/api/v1/sources" do
    get "List the user's sources" do
      produces "application/json"

      response "200", "the sources, by name" do
        schema OpenapiSchemas.ref("SourcesResponse")
        before { create(:source, user_id: user.id, rules: { "date_order" => "dmy" }) }

        run_test!
      end
    end

    post "Add a source" do
      consumes "application/json"
      produces "application/json"
      parameter name: :origin, in: :header, type: :string, required: true
      parameter name: :source, in: :body, schema: OpenapiSchemas.object({ name: OpenapiSchemas::STRING })

      response "201", "added" do
        schema OpenapiSchemas.ref("Source")
        let(:source) { { name: "Shop export" } }

        run_test!
      end

      response "422", "the name is blank or taken" do
        schema OpenapiSchemas.ref("ApiError")
        let(:source) { { name: " " } }

        run_test!
      end
    end
  end
end
