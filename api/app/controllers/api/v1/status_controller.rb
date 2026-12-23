# typed: true
# frozen_string_literal: true

module Api
  module V1
    class StatusController < ApplicationController
      skip_before_action :require_session
      def show
        render json: { status: "ok", time: Time.current.utc.iso8601 }
      end
    end
  end
end
