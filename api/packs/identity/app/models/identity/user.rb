# typed: true
# frozen_string_literal: true

module Identity
  class User < ApplicationRecord
    self.table_name = "users"

    has_secure_password
    has_many :sessions, class_name: "Identity::Session", inverse_of: :user, dependent: :delete_all

    normalizes :email, with: ->(email) { email.strip.downcase }

    validates :email, presence: true, length: { maximum: 254 }, uniqueness: true,
                      format: { with: URI::MailTo::EMAIL_REGEXP }
    validates :password_digest, presence: true
    validates :password, length: { minimum: 12, maximum: 72 }, allow_nil: true
  end
end
