# typed: true
# frozen_string_literal: true

module Imports
  class Import < ApplicationRecord
    self.table_name = "imports"

    ACTIVE = %w[queued inspecting applying].freeze

    belongs_to :source, class_name: "Imports::Source", inverse_of: :imports
    belongs_to :duplicate_of, class_name: "Imports::Import", optional: true
    has_many :rows, class_name: "Imports::ImportRow", inverse_of: :import, dependent: :delete_all
    has_one_attached :file

    scope :live, -> { where(duplicate_of_id: nil).where.not(status: %w[failed superseded]) }

    STATUSES = %w[queued inspecting review ready applying done failed duplicate superseded].freeze

    enum :status, STATUSES.index_with(&:itself), validate: true

    validates :filename, presence: true, length: { maximum: 255 }
    validates :checksum, presence: true, length: { is: 64 }
    validates :checksum, uniqueness: { scope: :source_id, conditions: -> { live } }, unless: :superseded?
    validates :byte_size, numericality: { greater_than: 0 }
    validates :error, length: { maximum: 500 }

    def superseded?
      duplicate_of_id.present? || failed? || status == "superseded"
    end

    def count(name)
      counts.to_h.fetch(name.to_s, 0).to_i
    end
  end
end
