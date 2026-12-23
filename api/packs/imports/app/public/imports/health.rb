# typed: strict
# frozen_string_literal: true

module Imports
  module Health
    extend T::Sig

    WRITTEN_SQL = T.let(<<~SQL.squish, String)
      SELECT COALESCE(SUM((counts->>'created')::bigint), 0), COALESCE(SUM((counts->>'updated')::bigint), 0)
      FROM imports WHERE status = 'done'
    SQL

    sig { returns(T::Array[PrometheusText::Family]) }
    def self.families
      [statuses, reconciliation_failures, oldest_applying, written]
    end

    sig { returns(PrometheusText::Family) }
    def self.statuses
      counts = Import.group(:status).count
      family("csv_triage_imports", "Imports by status.", "gauge",
             Import::STATUSES.map { |status| [{ status: }, counts.fetch(status, 0)] })
    end
    private_class_method :statuses

    sig { returns(PrometheusText::Family) }
    def self.reconciliation_failures
      failed = Import.where(status: "done").where("reconciliation->>'ok' = 'false'").count
      family("csv_triage_reconciliation_failures", "Done imports whose stored orders do not match their rows.",
             "gauge", [[{}, failed]])
    end
    private_class_method :reconciliation_failures

    sig { returns(PrometheusText::Family) }
    def self.oldest_applying
      since = Import.where(status: "applying").minimum(:updated_at)
      age = since ? (Time.current - since).round(3) : 0
      family("csv_triage_applying_oldest_seconds",
             "Seconds since a batch or the sweeper last updated the oldest applying import.", "gauge", [[{}, age]])
    end
    private_class_method :oldest_applying

    sig { returns(PrometheusText::Family) }
    def self.written
      created, updated = Import.connection.select_rows(WRITTEN_SQL, "Written rows").first.to_a.map(&:to_i)
      family("csv_triage_rows_written", "Orders created or updated by imports that are done now.", "gauge",
             [[{ kind: "created" }, created.to_i], [{ kind: "updated" }, updated.to_i]])
    end
    private_class_method :written

    sig do
      params(name: String, help: String, type: String,
             samples: T::Array[PrometheusText::Sample]).returns(PrometheusText::Family)
    end
    def self.family(name, help, type, samples)
      PrometheusText::Family.new(name:, help:, type:, samples:)
    end
    private_class_method :family
  end
end
