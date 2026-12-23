# typed: true
# frozen_string_literal: true

module Imports
  class Source < ApplicationRecord
    self.table_name = "sources"

    has_many :imports, class_name: "Imports::Import", inverse_of: :source, dependent: :destroy

    normalizes :name, with: ->(name) { name.squish }

    validates :name, presence: true, length: { maximum: 120 }, uniqueness: { scope: :user_id, case_sensitive: false }
    validates :user_id, presence: true

    def quality_rules
      Quality::Rules.from_hash(rules.to_h.transform_values(&:to_s))
    end
  end
end
