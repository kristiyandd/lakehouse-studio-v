# typed: true
# frozen_string_literal: true

module ImportJson
  COUNTS = %w[rows accepted rejected ambiguous warnings to_create to_update unchanged created updated].freeze

  def self.reconciliation(check)
    return nil if check.nil?

    { ok: check["ok"] == true, problems: Array(check["problems"]).map(&:to_s) }
  end

  def self.times(import)
    { created_at: import.created_at.iso8601, finished_at: import.finished_at&.iso8601 }
  end

  def self.call(import)
    {
      id: import.id, source_id: import.source_id, filename: import.filename, byte_size: import.byte_size,
      checksum: import.checksum, status: import.status, duplicate_of: import.duplicate_of_id, dialect: import.dialect,
      counts: COUNTS.index_with { |key| import.count(key) },
      file_issues: import.file_issues.map { |issue| IssueJson.call(issue) },
      reconciliation: reconciliation(import.reconciliation), error: import.error, **times(import)
    }
  end
end
