# typed: true
# frozen_string_literal: true

module Imports
  module Catalog
    extend T::Sig

    PAGE = 50
    ROWS_PAGE = 100
    ROW_STATUSES = T.let(ImportRow.statuses.keys.map(&:to_s).freeze, T::Array[String])

    sig { params(user_id: Integer).returns(T::Array[Source]) }
    def self.sources(user_id)
      Source.where(user_id:).order(:name).to_a
    end

    sig { params(user_id: Integer, name: String).returns(Source) }
    def self.add_source(user_id, name)
      Source.create(user_id:, name:)
    end

    sig { params(user_id: Integer, id: T.any(String, Integer)).returns(Source) }
    def self.source(user_id, id)
      Source.find_by!(user_id:, id:)
    end

    sig { params(sources: T::Array[Source]).returns(T::Hash[Integer, [Integer, T.nilable(Time)]]) }
    def self.import_stats(sources)
      Import.where(source_id: sources.map(&:id)).group(:source_id).pluck(:source_id, Arel.sql("count(*)"),
                                                                         Arel.sql("max(created_at)"))
            .to_h do |id, count, last|
        [id, [count, last]]
      end
    end

    sig { params(user_id: Integer, id: T.any(String, Integer)).returns(Import) }
    def self.import(user_id, id)
      Import.joins(:source).where(sources: { user_id: }).find(id)
    end

    sig do
      params(user_id: Integer, source_id: T.nilable(T.any(String, Integer)), before: T.nilable(Integer))
        .returns([T::Array[Import], T.nilable(Integer)])
    end
    def self.imports(user_id, source_id:, before:)
      scope = Import.joins(:source).where(sources: { user_id: }).order(id: :desc)
      scope = scope.where(source_id:) if source_id.present?
      scope = scope.where(Import.arel_table[:id].lt(before)) if before
      page, last = Keyset.split(scope.limit(PAGE + 1).to_a, PAGE)
      [page, last&.id]
    end

    sig do
      params(import: Import, status: T.nilable(String), after: T.nilable(Integer))
        .returns([T::Array[ImportRow], T.nilable(Integer)])
    end
    def self.rows(import, status:, after:)
      scope = ImportRow.where(import_id: import.id).order(:line).select(:id, :line, :status, :change, :issues)
      scope = scope.where(status:) if ImportRow.statuses.key?(status.to_s)
      scope = scope.where(ImportRow.arel_table[:line].gt(after)) if after
      page, last = Keyset.split(scope.limit(ROWS_PAGE + 1).to_a, ROWS_PAGE)
      [page, last&.line]
    end

    GROUPS_SQL = <<~SQL.squish
      WITH found AS (
        SELECT issue->>'code' AS code, issue->>'field' AS field, issue->>'severity' AS severity, line,
               issue->>'value' AS value,
               row_number() OVER (PARTITION BY issue->>'code', issue->>'field', issue->>'severity' ORDER BY line) AS rank
        FROM import_rows, jsonb_array_elements(issues) AS issue
        WHERE import_id = $1
      )
      SELECT code, field, severity, count(*) AS count,
             to_jsonb(array_agg(line ORDER BY line) FILTER (WHERE rank <= 20)) AS lines,
             to_jsonb(array_agg(value ORDER BY line) FILTER (WHERE rank <= 5)) AS sample_values
      FROM found
      GROUP BY 1, 2, 3
      ORDER BY CASE severity WHEN 'error' THEN 0 WHEN 'ambiguity' THEN 1 ELSE 2 END, count(*) DESC
    SQL

    sig { params(import: Import).returns(T::Array[IssueGroup]) }
    def self.issue_groups(import)
      (import.issue_summary || summarise(import)).map { |group| IssueGroup.from_row(group) }
    end

    sig { params(import: Import).returns(T::Array[IssueGroup::Row]) }
    def self.summarise(import)
      ImportRow.connection.select_all(GROUPS_SQL, "Issue groups", [import.id]).to_a
    end
  end
end
