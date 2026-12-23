# typed: true
# frozen_string_literal: true

checks = ENV.fetch("SORBET_RUNTIME") { Rails.env.local? ? "on" : "off" }
T::Configuration.default_checked_level = :never unless checks == "on"
