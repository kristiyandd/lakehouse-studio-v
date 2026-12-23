# typed: true
# frozen_string_literal: true

module Imports
  class InspectJob < StageJob
    DELETE_BATCH = 10_000
    BROKEN = %w[malformed_csv invalid_bytes no_rows].freeze

    def perform(_import_id)
      guarded(%w[queued inspecting], hold: :wait) do
        step :reset
        step :rows
        step :finish
      end
    end

    private

    def reset
      loop do
        ids = ImportRow.where(import_id: @import.id).limit(DELETE_BATCH).ids
        break if ids.empty?

        ImportRow.where(id: ids).delete_all
      end
      @import.update!(status: :inspecting, counts: {}, file_issues: [], issue_summary: nil, reconciliation: nil,
                      error: nil, finished_at: nil, inspected_seq: SourceHold.write_seq(@import.source_id))
    end

    def rows(step)
      @import.file.open do |file|
        Inspection.new(@import, path: file.path).run(after_line: step.cursor.to_i) { |line| step.set!(line) }
      end
    end

    def finish
      counts = Tally.of(@import)
      broken = @import.file_issues.find { |issue| BROKEN.include?(issue["code"]) }
      return fail_broken(counts, broken) if broken
      return restart if written_since?

      ambiguous = counts[:ambiguous].to_i.positive? || @import.file_issues.any? { |i| i["severity"] == "ambiguity" }
      @import.update!(counts:, status: ambiguous ? :review : :ready, issue_summary: Catalog.summarise(@import))
    end

    def fail_broken(counts, issue)
      @import.update!(counts:, status: :failed, error: broken_message(issue), finished_at: Time.current)
    end

    def written_since?
      @import.inspected_seq != SourceHold.write_seq(@import.source_id)
    end

    def restart
      @import.update!(status: :queued)
      Rails.logger.warn(event: "import.reinspected_after_writes", import_id: @import.id)
      InspectJob.perform_later(@import.id)
    end

    def broken_message(issue)
      case issue["code"]
      when "no_rows" then "The file has a header but no data rows."
      when "invalid_bytes"
        "The file has bytes that are not #{issue["value"]} at line #{issue["line"]}; the rows after it were not read."
      else "The file breaks CSV quoting at line #{issue["line"]}; the rows after it were not read."
      end
    end
  end
end
