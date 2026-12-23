# typed: false
# frozen_string_literal: true

module HardCaseCheck
  FILE = {
    "encoding" => ->(want, got) { want.split("|").include?(got.encoding) || "encoding #{got.encoding}" },
    "encoding_guessed" => ->(want, got) { want == got.dialect.encoding_guessed || "guessed #{got.encoding}" },
    "row_count" => ->(want, got) { want == got.rows.size || "row_count #{got.rows.size}" },
    "accepted" => ->(want, got) { want == got.accepted || "accepted #{got.accepted}" },
    "file_codes" => ->(want, got) { (want - got.file_codes).empty? || "file codes #{got.file_codes}" },
    "file_severity" => ->(want, got) { got.file_severities.include?(want) || "no file #{want}" }
  }.freeze

  ROW = {
    "status" => ->(want, row) { want == HardCaseCheck.status(row) || "status #{HardCaseCheck.status(row)}" },
    "codes" => ->(want, row) { (want - row.issues.map(&:code)).empty? || "codes #{row.issues.map(&:code)}" },
    "name" => ->(want, row) { want == row.order&.name || "name #{row.order&.name.inspect}" },
    "id" => ->(want, row) { want == row.order&.external_id || "id #{row.order&.external_id.inspect}" },
    "amount" => ->(want, row) { BigDecimal(want) == row.order&.amount || "amount #{row.order&.amount&.to_s("F")}" }
  }.freeze

  Result = Struct.new(:dialect, :file_issues, :rows) do
    delegate :encoding, to: :dialect
    def accepted = rows.values.count(&:accepted?)
    def file_codes = file_issues.map(&:code)
    def file_severities = file_issues.map { |issue| issue.severity.serialize }
  end

  def self.failures(expect, inspector, rows)
    got = Result.new(inspector.dialect, inspector.file_issues, rows)
    file = expect.except("rows").filter_map { |key, want| failure(FILE.fetch(key).call(want, got)) }
    file + expect.fetch("rows", {}).flat_map { |line, want| row_failures(line, want, rows[line.to_i]) }
  end

  def self.row_failures(line, want, row)
    return ["line #{line} missing"] if row.nil?

    want.filter_map { |key, value| failure(ROW.fetch(key).call(value, row))&.prepend("line #{line} ") }
  end

  def self.failure(outcome)
    outcome == true ? nil : outcome
  end

  def self.status(row)
    return "accepted" if row.accepted?

    row.issues.any? { |issue| issue.severity.serialize == "error" } ? "rejected" : "ambiguous"
  end
end
