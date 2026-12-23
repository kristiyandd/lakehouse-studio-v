# typed: true
# frozen_string_literal: true

module Authentication
  extend ActiveSupport::Concern
  extend T::Helpers

  requires_ancestor { ActionController::API }
  requires_ancestor { ActionController::Cookies }

  COOKIE = :session_id
  BODY_TYPES = %w[application/json multipart/form-data].freeze

  included do
    before_action :refuse_foreign_origin
    before_action :require_session
  end

  private

  def current_session
    return @current_session if defined?(@current_session)

    @current_session = Identity::Authenticator.resume(cookies.signed[COOKIE])
  end

  def current_user_id
    current_session&.user_id
  end

  def require_session
    render json: { error: "Sign in first" }, status: :unauthorized if current_session.nil?
  end

  def start_session(session)
    cookies.signed[COOKIE] = { value: session.id, httponly: true, same_site: :strict, secure: Rails.env.production?,
                               expires: Identity::Authenticator::IDLE_LIMIT.from_now }
  end

  def end_session
    Identity::Authenticator.sign_out(current_session) if current_session
    cookies.delete(COOKIE)
  end

  def refuse_foreign_origin
    return if request.get? || request.head?
    unless allowed_origins.include?(request.origin)
      return render json: { error: "Cross-site request refused" }, status: :forbidden
    end
    return if request.content_length.to_i.zero? || BODY_TYPES.include?(request.media_type)

    render json: { error: "Send JSON or a multipart upload" }, status: :unsupported_media_type
  end

  def allowed_origins
    ENV.fetch("APP_ORIGINS", "http://localhost:5173,http://127.0.0.1:5173").split(",").map(&:strip)
  end
end
