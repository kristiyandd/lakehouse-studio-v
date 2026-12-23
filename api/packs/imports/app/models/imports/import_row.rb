# typed: true
# frozen_string_literal: true

module Imports
  class ImportRow < ApplicationRecord
    self.table_name = "import_rows"

    belongs_to :import, class_name: "Imports::Import", inverse_of: :rows

    encrypts :payload

    enum :status, %w[accepted rejected ambiguous].index_with(&:itself), validate: true
    enum :change, %w[create update same].index_with(&:itself), prefix: true, validate: { allow_nil: true }

    validates :line, presence: true, uniqueness: { scope: :import_id }
    validates :external_id, length: { maximum: 64 }
    validates :digest, length: { maximum: 64 }
  end
end
