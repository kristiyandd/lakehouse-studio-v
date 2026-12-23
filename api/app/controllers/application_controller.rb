# typed: true
# frozen_string_literal: true

class ApplicationController < ActionController::API
  include ActionController::Cookies
  include Authentication

  class InvalidParameter < StandardError
    attr_reader :param

    def initialize(param)
      @param = param
      super("Invalid parameter #{param}")
    end
  end

  ID = /\A[1-9]\d{0,18}\z/
  BIGINT = (2**63) - 1
  INTEGER = (2**31) - 1

  rescue_from ActiveRecord::RecordNotFound, with: :not_found
  rescue_from ActionController::ParameterMissing, with: :unprocessable
  rescue_from InvalidParameter, with: :invalid_parameter

  private

  def render_error(status, message, details = nil)
    render json: { error: message, details: }.compact, status:
  end

  def not_found
    render_error(:not_found, "Not found")
  end

  def unprocessable(error)
    render_error(:unprocessable_content, "Missing parameter", { param: error.param })
  end

  def invalid_parameter(error)
    render_error(:unprocessable_content, "Invalid parameter", { param: error.param })
  end

  def id_param(name, max: BIGINT)
    value = params[name].presence
    return if value.nil?
    raise InvalidParameter, name unless value.is_a?(String) && value.match?(ID) && Integer(value, 10) <= max

    Integer(value, 10)
  end

  def choice_param(name, allowed)
    value = params[name].presence
    return if value.nil?
    raise InvalidParameter, name unless allowed.include?(value)

    value
  end
end
