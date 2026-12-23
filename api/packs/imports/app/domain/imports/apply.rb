# typed: strict
# frozen_string_literal: true

module Imports
  class Apply
    extend T::Sig

    BATCH = 1000
    CURSOR = "applied_through"
    CHANGED = %w[create update].freeze

    sig { params(import: Import).void }
    def initialize(import)
      @import = import
      @source = T.let(T.must(import.source), Source)
    end

    sig { returns(T::Boolean) }
    def stale?
      return false if @import.reload.counts.to_h.key?(CURSOR)

      @import.inspected_seq != SourceHold.write_seq(@source.id)
    end

    sig { void }
    def inspect_again
      @import.update!(status: :queued)
      Rails.logger.warn(event: "import.reinspected_before_apply", import_id: @import.id)
      InspectJob.perform_later(@import.id)
    end

    sig { void }
    def reset
      ActiveRecord::Base.transaction do
        @import.lock!
        next if @import.counts.to_h.key?(CURSOR)

        same = @import.rows.accepted.where(change: "same").count
        @import.update!(counts: @import.counts.merge("created" => 0, "updated" => 0, "unchanged" => same, CURSOR => 0))
      end
    end

    sig { params(after_line: Integer, blk: T.proc.params(line: Integer).void).void }
    def run(after_line:, &blk)
      after_line = [after_line, @import.count(CURSOR)].max
      loop do
        batch = next_batch(after_line)
        break if batch.empty?

        save(batch)
        after_line = T.must(batch.last).line
        yield(after_line)
      end
    end

    sig { void }
    def finish
      check = Reconciliation.check(@import.reload)
      ids = ActiveRecord::Base.transaction do
        @import.lock!
        next [] unless @import.applying?

        @import.update!(status: :done, finished_at: Time.current, reconciliation: check)
        Rails.logger.error(event: "import.reconciliation_failed", import_id: @import.id, **check) unless check["ok"]
        queue_open_imports
      end
      ids.each { |id| InspectJob.perform_later(id) }
    end

    private

    sig { returns(T::Array[Integer]) }
    def queue_open_imports
      open = @source.imports.where(status: %w[review ready]).where.not(id: @import.id)
      open.ids.tap { open.update_all(status: "queued", updated_at: Time.current) }
    end

    sig { params(after_line: Integer).returns(T::Array[ImportRow]) }
    def next_batch(after_line)
      @import.rows.accepted.where(change: CHANGED).where(ImportRow.arel_table[:line].gt(after_line))
             .order(:line).limit(BATCH).to_a
    end

    sig { params(batch: T::Array[ImportRow]).void }
    def save(batch)
      ActiveRecord::Base.transaction do
        @import.lock!
        fresh = batch.select { |row| row.line > @import.count(CURSOR) }
        write(fresh) if fresh.any?
      end
    end

    sig { params(rows: T::Array[ImportRow]).void }
    def write(rows)
      written = Records::Ledger.write(user_id: @source.user_id, source_id: @source.id, import_id: @import.id,
                                      entries: rows.map { |row| entry(row) })
      ImportRow.where(id: rows.map(&:id)).update_all(payload: nil)
      tally(written, T.must(rows.last).line, SourceHold.bump(@source.id))
    end

    sig { params(written: Records::Ledger::Counts, line: Integer, seq: Integer).void }
    def tally(written, line, seq)
      totals = written.to_h { |key, value| [key.to_s, @import.count(key) + value] }
      @import.update!(counts: @import.counts.merge(totals, CURSOR => line), applied_seq: seq)
    end

    sig { params(row: ImportRow).returns(Records::Entry) }
    def entry(row)
      Records::Entry.new(order: Quality::ParsedOrder.from_payload(row.payload.to_s), line: row.line)
    end
  end
end
