# typed: false
# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "Import actions" do
  let(:user) { create(:user) }
  let(:owned) { create(:source, user_id: user.id) }
  let(:origin) { SignIn::ORIGIN["Origin"] }
  let(:header) { "external_id;ordered_at;customer_email;amount;currency\n" }
  let(:open_csv) { "#{header}E-1;03/04/2026;a@b.co;1,50;EUR\nE-2;2026-01-02;broken;2,00;EUR\n" }
  let(:ready_csv) { "#{header}E-1;25/04/2026;a@b.co;1,50;EUR\n" }
  let(:id) do
    perform_enqueued_jobs { upload(owned, csv) }
    response.parsed_body["id"]
  end
  let(:csv) { open_csv }

  before { sign_in(user) }

  path "/api/v1/imports/{id}/issues" do
    get "Group the problems found" do
      produces "application/json"
      parameter name: :id, in: :path, type: :integer

      response "200", "problems grouped by code and field" do
        schema OpenapiSchemas.ref("IssueGroupsResponse")
        run_test!
      end
    end
  end

  path "/api/v1/imports/{id}/rows" do
    get "Page the rows of an import" do
      produces "application/json"
      parameter name: :id, in: :path, type: :integer
      parameter name: :status, in: :query, schema: { type: :string, enum: %w[accepted rejected ambiguous] },
                required: false
      parameter name: :cursor, in: :query, type: :string, required: false

      response "200", "a page of rows" do
        schema OpenapiSchemas.ref("RowsPage")
        let(:status) { "rejected" }

        run_test!
      end

      response "422", "an unknown row status" do
        schema OpenapiSchemas.ref("ApiError")
        let(:status) { "bogus" }

        run_test!
      end
    end
  end

  path "/api/v1/imports/{id}/resolutions" do
    post "Settle the open questions as rules of the source" do
      consumes "application/json"
      produces "application/json"
      parameter name: :id, in: :path, type: :integer
      parameter name: :origin, in: :header, type: :string, required: true
      parameter name: :choices, in: :body, schema: OpenapiSchemas.ref("ResolutionRequest")

      response "202", "saved; the import is inspected again" do
        schema OpenapiSchemas.ref("Import")
        let(:choices) { { date_order: "dmy" } }

        run_test!
      end

      response "422", "a value the source cannot use" do
        schema OpenapiSchemas.ref("ApiError")
        let(:choices) { { date_order: "ydm" } }

        run_test!
      end

      response "409", "the import is no longer waiting for an answer" do
        schema OpenapiSchemas.ref("ApiError")
        let(:choices) { { date_order: "dmy" } }

        before { Imports::Import.find(id).update!(status: :applying) }

        run_test!
      end
    end
  end

  path "/api/v1/imports/{id}/apply" do
    post "Apply a ready import" do
      produces "application/json"
      parameter name: :id, in: :path, type: :integer
      parameter name: :origin, in: :header, type: :string, required: true

      response "202", "queued for apply" do
        schema OpenapiSchemas.ref("Import")
        let(:csv) { ready_csv }

        run_test!
      end

      response "409", "the import still has open questions" do
        schema OpenapiSchemas.ref("ApiError")
        run_test!
      end
    end
  end
end
