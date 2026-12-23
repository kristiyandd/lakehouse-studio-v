# typed: false
# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "Sessions" do
  let(:user) { create(:user) }
  let(:origin) { SignIn::ORIGIN["Origin"] }

  path "/api/v1/session" do
    get "Show the signed-in user" do
      produces "application/json"

      response "200", "signed in" do
        schema OpenapiSchemas.ref("Session")
        before { sign_in(user) }

        run_test!
      end

      response "401", "no session" do
        schema OpenapiSchemas.ref("ApiError")
        run_test!
      end
    end

    post "Sign in" do
      consumes "application/json"
      produces "application/json"
      parameter name: :origin, in: :header, type: :string, required: true
      parameter name: :credentials, in: :body, schema: OpenapiSchemas.object({ email: OpenapiSchemas::STRING,
                                                                               password: OpenapiSchemas::STRING })

      response "201", "signed in" do
        schema OpenapiSchemas.ref("Session")
        let(:credentials) { { email: user.email, password: "correct-horse-battery" } }

        run_test!
      end

      response "401", "wrong email or password" do
        schema OpenapiSchemas.ref("ApiError")
        let(:credentials) { { email: user.email, password: "wrong-password-123" } }

        run_test!
      end
    end

    delete "Sign out" do
      parameter name: :origin, in: :header, type: :string, required: true

      response "204", "signed out" do
        before { sign_in(user) }

        run_test!
      end
    end
  end
end
