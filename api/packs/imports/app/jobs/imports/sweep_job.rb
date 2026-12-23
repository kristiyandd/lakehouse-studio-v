# typed: true
# frozen_string_literal: true

module Imports
  class SweepJob < ApplicationJob
    STALE = 30.minutes
    JOBS = { "queued" => InspectJob, "inspecting" => InspectJob, "applying" => ApplyJob }.freeze

    queue_as :imports

    def perform
      Import.where(status: JOBS.keys).where(Import.arel_table[:updated_at].lt(STALE.ago)).find_each do |import|
        Rails.logger.warn(event: "import.requeued", import_id: import.id, status: import.status)
        import.touch
        JOBS.fetch(import.status).perform_later(import.id)
      end
    end
  end
end
