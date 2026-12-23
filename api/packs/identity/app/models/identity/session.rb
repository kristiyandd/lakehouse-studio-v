# typed: true
# frozen_string_literal: true

module Identity
  class Session < ApplicationRecord
    self.table_name = "sessions"

    belongs_to :user, class_name: "Identity::User", inverse_of: :sessions

    validates :user_agent, length: { maximum: 255 }
    validates :last_seen_at, presence: true
  end
end
