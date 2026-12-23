# typed: strict
# frozen_string_literal: true

module Imports
  module Failure
    extend T::Sig

    LIVE = %w[queued inspecting applying].freeze

    sig { params(import: T.nilable(Import), error: StandardError).void }
    def self.record(import, error)
      return if import.nil? || error.is_a?(ActiveJob::Continuation::Interrupt)
      return unless LIVE.include?(import.reload.status)

      Rails.logger.error(event: "import.failed", import_id: import.id, error: error.class.name)
      import.update!(status: "failed", error: "#{error.class.name}: the import stopped; try again.",
                     finished_at: Time.current)
    end
  end
end
