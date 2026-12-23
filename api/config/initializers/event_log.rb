# typed: false
# frozen_string_literal: true

Rails.application.config.after_initialize do
  Rails.event.subscribe(EventLog.new(Rails.logger))
end
