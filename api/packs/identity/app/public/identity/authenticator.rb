# typed: true
# frozen_string_literal: true

module Identity
  module Authenticator
    extend T::Sig

    IDLE_LIMIT = T.let(14.days, ActiveSupport::Duration)
    TOUCH_EVERY = T.let(10.minutes, ActiveSupport::Duration)

    sig { params(email: String, password: String, user_agent: T.nilable(String)).returns(T.nilable(Session)) }
    def self.sign_in(email:, password:, user_agent:)
      user = User.authenticate_by(email: email.to_s.strip.downcase, password:)
      return if user.nil?

      Session.create!(user:, user_agent: user_agent.to_s[0, 255], last_seen_at: Time.current)
    end

    sig { params(id: T.nilable(T.any(String, Integer))).returns(T.nilable(Session)) }
    def self.resume(id)
      session = Session.includes(:user).find_by(id:)
      return if session.nil?

      if session.last_seen_at < IDLE_LIMIT.ago
        session.destroy!
        return
      end

      session.update!(last_seen_at: Time.current) if session.last_seen_at < TOUCH_EVERY.ago
      session
    end

    sig { params(session: Session).void }
    def self.sign_out(session)
      session.destroy!
    end
  end
end
