# typed: true
# frozen_string_literal: true

module Imports
  class StageJob < ApplicationJob
    include ActiveJob::Continuable

    self.max_resumptions = 5
    HOLD_WAIT = 30.seconds
    HOLDS = {
      claim: ->(import) { SourceHold.claim?(import) },
      wait: ->(import) { !SourceHold.busy?(import) }
    }.freeze

    queue_as :imports
    limits_concurrency to: 1, duration: 2.hours,
                       key: ->(import_id) { "source-#{Import.where(id: import_id).pick(:source_id)}" }
    discard_on ActiveRecord::RecordNotFound

    private

    def resuming?
      continuation.advanced? && resume_errors_after_advancing? && resumptions < max_resumptions.to_i
    end

    def guarded(statuses, hold:)
      held = HOLDS.fetch(hold)
      @import = Import.includes(:source).find(arguments.first)
      return unless statuses.include?(@import.status)
      return retry_job(wait: HOLD_WAIT) unless held.call(@import)

      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      yield
      report(started)
    rescue StandardError => e
      Failure.record(@import, e) unless resuming?
      raise
    ensure
      SourceHold.release(@import) if hold == :claim && @import
    end

    def report(started)
      seconds = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(3)
      Rails.event.notify("import.stage_ran", stage: T.must(self.class.name).demodulize.delete_suffix("Job").downcase,
                                             import_id: @import.id, status: @import.status,
                                             rows: @import.count(:rows), seconds:)
    end
  end
end
