# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Imports::StageJob do
  include ActiveJob::TestHelper

  let(:source) { create(:source) }
  let(:import) { source.imports.create!(filename: "a.csv", byte_size: 1, checksum: "0" * 64, status: :done) }

  it "does nothing when a second copy of the job finds the import already past its stage" do
    expect { Imports::ApplyJob.perform_now(import.id) }.not_to(change { import.reload.attributes })
    expect { Imports::InspectJob.perform_now(import.id) }.not_to(change { import.reload.attributes })
  end

  it "keeps the import out of failed while the job will resume after an error" do
    import.update!(status: :applying)
    job = Imports::ApplyJob.new(import.id)
    allow(job).to receive(:resuming?).and_return(true)
    allow(Imports::Apply).to receive(:new).and_raise(ActiveRecord::Deadlocked)
    expect { job.perform_now }.to raise_error(ActiveRecord::Deadlocked)
    expect(import.reload.status).to eq("applying")
  end

  it "records the failure once the job will not resume" do
    import.update!(status: :applying)
    allow(Imports::Apply).to receive(:new).and_raise(ActiveRecord::Deadlocked)
    expect { Imports::ApplyJob.perform_now(import.id) }.to raise_error(ActiveRecord::Deadlocked)
    expect(import.reload).to have_attributes(status: "failed", error: include("Deadlocked"))
  end

  it "waits while another import of the source holds it for an apply, even between resumes" do
    holder = source.imports.create!(filename: "b.csv", byte_size: 1, checksum: "1" * 64, status: :applying)
    expect(Imports::SourceHold.claim?(holder)).to be(true)
    import.update!(status: :applying)

    expect { Imports::ApplyJob.perform_now(import.id) }.to have_enqueued_job(Imports::ApplyJob).with(import.id)
    import.update!(status: :queued)
    expect { Imports::InspectJob.perform_now(import.id) }.to have_enqueued_job(Imports::InspectJob).with(import.id)
    expect(import.reload.counts).to eq({})
  end

  it "frees the hold of an apply that failed and keeps it while the apply will resume" do
    import.update!(status: :applying)
    allow(Imports::Apply).to receive(:new).and_raise(ActiveRecord::Deadlocked)
    job = Imports::ApplyJob.new(import.id)
    allow(job).to receive(:resuming?).and_return(true)
    expect { job.perform_now }.to raise_error(ActiveRecord::Deadlocked)
    expect(source.reload.held_by_import_id).to eq(import.id)

    expect { Imports::ApplyJob.perform_now(import.id) }.to raise_error(ActiveRecord::Deadlocked)
    expect(source.reload.held_by_import_id).to be_nil
  end

  it "frees the hold once the apply is done" do
    import.update!(status: :applying)
    apply = instance_double(Imports::Apply, stale?: false, reset: nil, run: nil)
    allow(apply).to receive(:finish) do
      expect(source.reload.held_by_import_id).to eq(import.id)
      import.update!(status: :done)
    end
    allow(Imports::Apply).to receive(:new).and_return(apply)
    Imports::ApplyJob.perform_now(import.id)
    expect(apply).to have_received(:finish)
    expect(source.reload.held_by_import_id).to be_nil
  end

  it "reports each stage it ran with its import, status, rows and seconds" do
    import.update!(status: :applying, counts: { "rows" => 12 })
    events = []
    sink = Class.new { define_method(:emit) { |event| events << event } }.new
    allow(Imports::Apply).to receive(:new) do |record|
      instance_double(Imports::Apply, stale?: false, reset: nil, run: nil).tap do |apply|
        allow(apply).to receive(:finish) { record.update!(status: :done) }
      end
    end
    Rails.event.subscribe(sink)
    Imports::ApplyJob.perform_now(import.id)
    Rails.event.unsubscribe(sink)

    ran = events.find { |event| event[:name] == "import.stage_ran" }
    expect(ran[:payload]).to include(stage: "apply", import_id: import.id, status: "done", rows: 12)
    expect(ran[:payload][:seconds]).to be_a(Float).and(be >= 0)
  end

  it "makes every stage job say whether it takes the source or waits for it" do
    job = Imports::ApplyJob.new(import.id)
    expect { job.send(:guarded, %w[applying], hold: :none) { nil } }.to raise_error(KeyError)
  end

  it "leaves an import that already finished as it is when a later step raises" do
    import.update!(status: :applying)
    allow(Imports::Apply).to receive(:new) do
      import.update!(status: :done)
      raise ActiveRecord::ConnectionNotEstablished
    end
    expect { Imports::ApplyJob.perform_now(import.id) }.to raise_error(ActiveRecord::ConnectionNotEstablished)
    expect(import.reload).to have_attributes(status: "done", error: nil)
  end

  it "takes over a hold whose import is no longer applying" do
    holder = source.imports.create!(filename: "b.csv", byte_size: 1, checksum: "1" * 64, status: :applying)
    Imports::SourceHold.claim?(holder)
    holder.update!(status: :done)
    expect(Imports::SourceHold.claim?(import)).to be(true)
  end

  it "holds the per-source lock for longer than the longest apply" do
    expect(Imports::ApplyJob.concurrency_duration).to be >= 1.hour
  end
end
