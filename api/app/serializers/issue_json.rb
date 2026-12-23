# typed: true
# frozen_string_literal: true

module IssueJson
  def self.call(issue)
    {
      line: issue["line"].to_i, field: issue["field"], severity: issue["severity"], code: issue["code"],
      value: issue["value"], hint: Quality::Hints::ALL.fetch(issue["code"].to_s, "")
    }
  end
end
