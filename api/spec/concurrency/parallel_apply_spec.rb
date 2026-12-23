# typed: false
# frozen_string_literal: true

require "rails_helper"

module ParallelRuns
  HEADER = "external_id,ordered_at,customer_email,amount,currency\n"

  def applying_import(name, rows: 1200, cents: 0)
    Prosopite.pause { inspected_import(name, rows, cents) }
  end

  def inspected_import(name, rows, cents)
    import = source.imports.create!(filename: "#{name}.csv", byte_size: 1, checksum: Digest::SHA256.hexdigest(name))
    lines = (1..rows).map { |n| "P-#{n},2026-01-01,c#{n % 50}@b.co,#{n}.#{format("%02d", cents)},EUR\n" }
    Imports::Inspection.new(import, path: csv_file("#{HEADER}#{lines.join}")).run(after_line: 0) { |_| nil }
    import.update!(status: :applying, inspected_seq: Imports::SourceHold.write_seq(source.id))
    import
  end

  def at_once(count)
    barrier = Concurrent::CyclicBarrier.new(count)
    threads = Array.new(count) do |index|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          raise "the threads never met" unless barrier.wait(10)

          yield index
        end
      end
    end
    threads.each { |thread| thread.join(60) }
    threads.map(&:value)
  end

  def orders_by_import
    ActiveRecord::Base.connection.select_rows("SELECT import_id, count(*) FROM orders GROUP BY import_id").to_h
  end

  def by_id(imports)
    Imports::Import.where(id: imports.map(&:id)).index_by(&:id).values_at(*imports.map(&:id))
  end
end

RSpec.describe "Applies running at the same time", type: :model do
  include ParallelRuns

  self.use_transactional_tests = false

  let(:source) { create(:source) }

  before { stub_const("Imports::Apply::BATCH", 100) }

  after do
    ActiveRecord::Base.connection.execute(
      "TRUNCATE orders, customers, import_rows, imports, sources, sessions, users RESTART IDENTITY CASCADE"
    )
  end

  it "gives the source to exactly one of six imports that claim it in the same instant" do
    imports = Array.new(6) do |n|
      source.imports.create!(filename: "#{n}.csv", byte_size: 1, checksum: n.to_s * 64, status: :applying)
    end

    won = at_once(6) { |index| Imports::SourceHold.claim?(imports[index]) }

    expect(won.count(true)).to eq(1)
    expect(source.reload.held_by_import_id).to eq(imports[won.index(true)].id)
  end

  it "writes one import once when two copies of its apply job run side by side" do
    import = applying_import("twin")
    allow(Imports::Apply).to receive(:new).and_call_original

    at_once(2) { Imports::ApplyJob.perform_now(import.id) }

    import.reload
    expect(Imports::Apply).to have_received(:new).twice
    expect(import.counts).to include("created" => 1200, "updated" => 0, "unchanged" => 0)
    expect(import.reconciliation).to include("ok" => true)
    expect(orders_by_import).to eq(import.id => 1200)
  end

  it "lets one of two imports of a source write and sends the other back to inspection" do
    pair = [applying_import("first"), applying_import("second", cents: 50)]

    at_once(2) { |index| Imports::ApplyJob.perform_now(pair[index].id) }
    done, waiting = by_id(pair).partition(&:done?)
    expect([done.size, waiting.first.status]).to contain_exactly(1, be_in(%w[applying queued]))
    expect(orders_by_import).to eq(done.first.id => 1200)

    Imports::ApplyJob.perform_now(waiting.first.id)
    expect(waiting.first.reload.status).to eq("queued")
    expect(Imports::InspectJob).to have_been_enqueued.with(waiting.first.id)
  end

  it "frees the source once both imports have run" do
    pair = [applying_import("first"), applying_import("second", cents: 50)]

    at_once(2) { |index| Imports::ApplyJob.perform_now(pair[index].id) }
    Imports::ApplyJob.perform_now(by_id(pair).reject(&:done?).first.id)

    expect(source.reload.held_by_import_id).to be_nil
    expect(orders_by_import.keys).to eq([by_id(pair).find(&:done?).id])
  end
end
