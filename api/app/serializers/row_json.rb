# typed: true
# frozen_string_literal: true

module RowJson
  def self.call(row)
    { line: row.line, status: row.status, change: row.change, issues: row.issues.map { |issue| IssueJson.call(issue) } }
  end
end
