# typed: true
# frozen_string_literal: true

module Api
  module V1
    class SessionsController < ApplicationController
      skip_before_action :require_session, only: :create
      TOO_MANY = lambda {
        render json: { error: "Too many attempts; wait a few minutes" }, status: :too_many_requests
      }
      rate_limit to: 10, within: 3.minutes, only: :create, name: "account", by: :account_key, with: TOO_MANY
      rate_limit to: 60, within: 3.minutes, only: :create, name: "address", with: TOO_MANY

      def show
        render json: { user: user_json }
      end

      def create
        session = Identity::Authenticator.sign_in(
          email: params.require(:email).to_s, password: params.require(:password).to_s, user_agent: request.user_agent
        )
        return render json: { error: "Wrong email or password" }, status: :unauthorized if session.nil?

        start_session(session)
        @current_session = session
        render json: { user: user_json }, status: :created
      end

      def destroy
        end_session
        head :no_content
      end

      private

      def account_key
        key = Rails.application.key_generator.generate_key("sign-in-rate-limit", 32)
        OpenSSL::HMAC.hexdigest("SHA256", key, params[:email].to_s.strip.downcase)
      end

      def user_json
        user = current_session.user
        { id: user.id, email: user.email }
      end
    end
  end
end
