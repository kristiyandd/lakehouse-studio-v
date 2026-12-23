# typed: false
# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "API status" do
  path "/api/v1/status" do
    get "Report that the API is up" do
      produces "application/json"

      response "200", "the API answers" do
        schema type: :object,
               required: %w[status time],
               properties: { status: { type: :string, enum: ["ok"] }, time: { type: :string, format: "date-time" } },
               additionalProperties: false

        run_test!
      end
    end
  end
end
