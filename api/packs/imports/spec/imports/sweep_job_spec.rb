# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Imports::SweepJob do
  include ActiveJob::TestHelper

  let(:source) { create(:source) }

  it "queues the stage job again for an import stuck mid-way, and leaves recent or finished ones alone" do
    stuck = source.imports.create!(filename: "a.csv", byte_size: 1, checksum: "0" * 64, status: :applying,
                                   updated_at: 2.hours.ago)
    source.imports.create!(filename: "b.csv", byte_size: 1, checksum: "1" * 64, status: :applying)
    source.imports.create!(filename: "c.csv", byte_size: 1, checksum: "2" * 64, status: :done, updated_at: 2.hours.ago)

    expect { described_class.perform_now }.to have_enqueued_job(Imports::ApplyJob).with(stuck.id).exactly(:once)
  end
end
