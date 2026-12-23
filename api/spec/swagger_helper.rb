# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.configure do |config|
  config.openapi_root = Rails.root.join("swagger").to_s
  config.openapi_format = :yaml
  config.openapi_no_additional_properties = true
  config.openapi_specs = {
    "v1/openapi.yaml" => {
      openapi: "3.0.3",
      info: { title: "API", version: "v1" },
      paths: {},
      servers: [{ url: "/" }],
      components: {
        schemas: OpenapiSchemas.all,
        securitySchemes: { session: { type: :apiKey, in: :cookie, name: "session_id" } }
      }
    }
  }
end
