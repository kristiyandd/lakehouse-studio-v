# typed: true
# frozen_string_literal: true

module Records
  class Customer < ApplicationRecord
    self.table_name = "customers"

    encrypts :email, deterministic: true
    encrypts :name

    has_many :orders, class_name: "Records::Order", inverse_of: :customer, dependent: :restrict_with_exception

    validates :email, presence: true, uniqueness: { scope: :user_id }
    validates :user_id, presence: true
  end
end
