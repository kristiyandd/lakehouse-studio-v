# typed: true
# frozen_string_literal: true

module Records
  class Order < ApplicationRecord
    self.table_name = "orders"

    belongs_to :customer, class_name: "Records::Customer", inverse_of: :orders

    validates :external_id, presence: true, length: { maximum: 64 }, uniqueness: { scope: :source_id }
    validates :ordered_on, :amount, :digest, :line, :user_id, :source_id, :import_id, presence: true
    validates :currency, presence: true, length: { is: 3 }, format: { with: /\A[A-Z]{3}\z/ }
    validates :digest, length: { maximum: 64 }
  end
end
