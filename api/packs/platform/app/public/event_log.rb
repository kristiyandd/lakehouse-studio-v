# typed: strict
# frozen_string_literal: true

class EventLog
  extend T::Sig

  sig { params(logger: T.any(::Logger, ActiveSupport::BroadcastLogger)).void }
  def initialize(logger)
    @logger = logger
  end

  sig { params(event: T::Hash[Symbol, T.anything]).void }
  def emit(event)
    at = Time.at(0, T.cast(event[:timestamp], Integer), :nanosecond).utc.iso8601(3)
    @logger.info(JSON.generate({ event: event[:name], at:, **T.cast(event[:payload], T::Hash[Symbol, T.anything]) }))
  end
end
