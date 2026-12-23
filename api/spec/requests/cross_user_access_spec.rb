# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Cross-user access" do
  let(:owner) { create(:user) }
  let(:source) { create(:source, user_id: owner.id) }
  let(:csv) { "external_id,ordered_at,customer_email,amount,currency\nA-1,2026-04-03,a@b.co,10.00,EUR\n" }
  let!(:owned) do
    sign_in(owner)
    perform_enqueued_jobs { upload(source, csv) }
    id = response.parsed_body["id"]
    perform_enqueued_jobs { post "/api/v1/imports/#{id}/apply", headers: SignIn::ORIGIN }
    delete "/api/v1/session", headers: SignIn::ORIGIN
    id
  end
  let(:status_of) do
    lambda do |verb, path, payload = nil|
      Prosopite.pause { send(verb, path, params: payload, as: payload && :json, headers: SignIn::ORIGIN) }
      response.status
    end
  end

  before { sign_in(create(:user)) }

  it "answers 404 to every read of an import the user does not own" do
    paths = ["/api/v1/imports/#{owned}", "/api/v1/imports/#{owned}/issues",
             "/api/v1/imports/#{owned}/rows?status=accepted"]

    expect(paths.map { |path| status_of.call(:get, path) }).to all(eq(404))
  end

  it "answers 404 to every change of an import or source the user does not own, and changes nothing" do
    changes = { "/api/v1/imports/#{owned}/resolutions" => { kind: "date_order", value: "dmy" },
                "/api/v1/imports/#{owned}/apply" => {},
                "/api/v1/sources/#{source.id}/imports" => {} }

    expect(changes.map { |path, payload| status_of.call(:post, path, payload) }).to all(eq(404))
    expect(Imports::Import.find(owned).status).to eq("done")
  end

  it "lists none of the owner's sources, imports or orders, even when asked by the owner's source id" do
    lists = ["/api/v1/sources", "/api/v1/imports", "/api/v1/imports?source_id=#{source.id}",
             "/api/v1/orders", "/api/v1/orders?source_id=#{source.id}"]
    bodies = lists.map { |path| Prosopite.pause { get(path) }.then { response.body } }

    expect(bodies.join).not_to include(source.name, "A-1", "a@b.co")
  end
end
