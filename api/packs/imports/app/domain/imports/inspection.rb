# typed: strict
# frozen_string_literal: true

module Imports
  class Inspection
    extend T::Sig

    BATCH = 1000
    COLUMNS = %w[import_id line status change external_id digest payload issues].freeze
    IssueJson = T.type_alias { T::Hash[String, T.nilable(T.any(String, Integer))] }
    Twin = T.type_alias { T.nilable(T.any(String, Integer)) }

    sig { params(import: Import, path: String, today: Date).void }
    def initialize(import, path:, today: Time.current.utc.to_date)
      @import = import
      @source = T.let(T.must(import.source), Source)
      @inspector = T.let(Quality::Inspector.new(path:, rules: @source.quality_rules, today:), Quality::Inspector)
      @seen_twins = T.let({}, T::Hash[Integer, Integer])
      @payload_type = T.let(ImportRow.type_for_attribute(:payload), ActiveModel::Type::Value)
    end

    sig { params(after_line: Integer, blk: T.proc.params(line: Integer).void).void }
    def run(after_line:, &blk)
      resume_from(after_line) if after_line.positive?
      batch = T.let([], T::Array[Quality::RowResult])
      @inspector.each_row do |row|
        next if row.line <= after_line

        batch << row
        next if batch.size < BATCH

        yield(write(batch))
        batch = []
      end
      yield(write(batch)) if batch.any?
      save_file_findings
    end

    private

    sig { void }
    def save_file_findings
      issues = @inspector.file_issues.map { |issue| issue_json(issue) }
      @import.update!(dialect: @inspector.dialect.serialize, file_issues: issues)
    end

    sig { params(after_line: Integer).void }
    def resume_from(after_line)
      rows = ImportRow.where(import_id: @import.id)
      rows.where(ImportRow.arel_table[:line].gt(after_line)).delete_all
      remember_twins(rows.accepted.where(ImportRow.arel_table[:line].lteq(after_line)))
    end

    sig { params(written: ActiveRecord::Relation).void }
    def remember_twins(written)
      written.where.not(payload: nil).select(:id, :line, :payload).find_each(batch_size: BATCH) do |row|
        order = Quality::ParsedOrder.from_payload(row.payload.to_s)
        @seen_twins[Records::Twins.key(order.email, order.ordered_on, order.amount)] ||= row.line
      end
    end

    sig { params(batch: T::Array[Quality::RowResult]).returns(Integer) }
    def write(batch)
      orders = batch.filter_map(&:order)
      digests = Records::Ledger.digests(@source.id, orders.map(&:external_id))
      twins = resolved_twins(batch, Records::Twins.find(@source.user_id, @source.id, orders))
      BulkCopy.into("import_rows", COLUMNS, batch.zip(twins).map { |row, twin| values(row, digests, twin) })
      T.must(batch.last).line
    end

    sig do
      params(batch: T::Array[Quality::RowResult], stored: T::Hash[Integer, String])
        .returns(T::Array[T.nilable(String)])
    end
    def resolved_twins(batch, stored)
      twins = batch.map { |row| twin_of(row, stored) }
      ids = external_ids(batch, twins.grep(Integer))
      twins.map { |twin| twin.is_a?(Integer) ? ids[twin] : twin }
    end

    sig { params(row: Quality::RowResult, stored: T::Hash[Integer, String]).returns(Twin) }
    def twin_of(row, stored)
      order = row.order
      return if order.nil?

      key = Records::Twins.key(order.email, order.ordered_on, order.amount)
      earlier = @seen_twins[key]
      @seen_twins[key] ||= row.line
      found = stored[key]
      found && found != order.external_id ? found : earlier
    end

    sig { params(batch: T::Array[Quality::RowResult], lines: T::Array[Integer]).returns(T::Hash[Integer, String]) }
    def external_ids(batch, lines)
      return {} if lines.empty?

      known = batch.to_h { |row| [row.line, row.key.to_s] }
      missing = lines.uniq - known.keys
      return known if missing.empty?

      known.merge(ImportRow.where(import_id: @import.id, line: missing).pluck(:line, :external_id).to_h)
    end

    sig do
      params(row: Quality::RowResult, digests: T::Hash[String, String], twin: T.nilable(String))
        .returns(BulkCopy::Row)
    end
    def values(row, digests, twin)
      order = row.order
      status = row_status(row)
      list = row.issues.map { |issue| issue_json(issue) }
      list << twin_warning(row.line, twin) if order && twin && twin != order.external_id
      change, digest, payload = status == "accepted" && order ? accepted(order, digests) : [nil, nil, nil]
      [@import.id, row.line, status, change, order&.external_id, digest, payload, JSON.generate(list)]
    end

    sig do
      params(order: Quality::ParsedOrder, digests: T::Hash[String, String])
        .returns([String, String, T.nilable(String)])
    end
    def accepted(order, digests)
      digest = Records::Entry.digest(order)
      change = change(digests[order.external_id], digest)
      [change, digest, change == "same" ? nil : @payload_type.serialize(order.to_payload).to_s]
    end

    sig { params(row: Quality::RowResult).returns(String) }
    def row_status(row)
      return "accepted" if row.accepted?
      return "rejected" if row.issues.any? { |issue| issue.severity == Quality::Severity::Error }

      "ambiguous"
    end

    sig { params(existing: T.nilable(String), digest: String).returns(String) }
    def change(existing, digest)
      return "create" if existing.nil?

      existing == digest ? "same" : "update"
    end

    sig { params(line: Integer, other: String).returns(IssueJson) }
    def twin_warning(line, other)
      { "line" => line, "field" => "external_id", "severity" => "warning", "code" => "possible_duplicate",
        "value" => other }
    end

    sig { params(issue: Quality::Issue).returns(IssueJson) }
    def issue_json(issue)
      { "line" => issue.line, "field" => issue.field, "severity" => issue.severity.serialize, "code" => issue.code,
        "value" => issue.value }
    end
  end
end
