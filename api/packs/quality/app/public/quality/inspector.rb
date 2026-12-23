# typed: strict
# frozen_string_literal: true

require "csv"

module Quality
  class Inspector
    extend T::Sig

    MAX_FIELD_BYTES = 10_000
    BOM_ENCODINGS = %w[UTF-8 UTF-16LE UTF-16BE].freeze

    sig { returns(Dialect) }
    attr_reader :dialect

    sig { returns(T::Array[Issue]) }
    attr_reader :file_issues

    sig { params(path: String, rules: Rules, today: Date).void }
    def initialize(path:, rules:, today:)
      @path = path
      @today = today
      sample = Sample.read(path, rules.encoding)
      @columns = T.let([], T::Array[String])
      @file_issues = T.let([], T::Array[Issue])
      @columns, header_issues = Header.map(sample.header)
      @file_issues.concat(header_issues)
      @dialect = T.let(rules.apply(sniff(sample)), Dialect)
      return unless @dialect.encoding_guessed

      @file_issues << file_issue(0, Severity::Ambiguity, "encoding_guessed",
                                 @dialect.encoding)
    end

    sig { params(blk: T.proc.params(row: RowResult).void).void }
    def each_row(&blk)
      checker = RowChecker.new(columns: @columns, dialect: @dialect, today: @today)
      seen = T.let(Set.new, T::Set[Integer])
      read = 0
      open_csv do |csv|
        stop_on_broken(csv) do
          csv.each do |cells|
            next unless data?(csv.lineno, cells)

            read += 1
            yield(mark_repeat(checker.check(csv.lineno, cells), seen))
          end
        end
      end
      note_empty if read.zero?
    end

    sig { void }
    def note_empty
      return if @file_issues.any? { |issue| issue.code == "malformed_csv" }

      @file_issues << file_issue(1, Severity::Error, "no_rows", "")
    end

    private

    sig { params(csv: CSV, blk: T.proc.void).void }
    def stop_on_broken(csv, &blk)
      yield
    rescue CSV::InvalidEncodingError, Encoding::CompatibilityError
      @file_issues << file_issue(csv.lineno + 1, Severity::Error, "invalid_bytes", @dialect.encoding)
    rescue CSV::MalformedCSVError => e
      @file_issues << file_issue(csv.lineno, Severity::Error, "malformed_csv", e.message)
    end

    sig { params(sample: Sample).returns(Dialect) }
    def sniff(sample)
      mark, mark_guessed = DialectDetector.decimal_mark(sample.column(@columns.index("amount")))
      Dialect.new(
        encoding: sample.encoding, encoding_guessed: sample.guessed, col_sep: sample.col_sep,
        decimal_mark: mark, decimal_mark_guessed: mark_guessed,
        date_order: DialectDetector.date_order(sample.column(@columns.index("ordered_at")))
      )
    end

    sig { params(blk: T.proc.params(csv: CSV).void).void }
    def open_csv(&blk)
      external = BOM_ENCODINGS.include?(@dialect.encoding) ? "BOM|#{@dialect.encoding}" : @dialect.encoding
      File.open(@path, "r:#{external}:UTF-8", invalid: :replace, undef: :replace, replace: Decoder::REPLACEMENT) do |io|
        yield(CSV.new(io, col_sep: @dialect.col_sep, max_field_size: MAX_FIELD_BYTES, liberal_parsing: true))
      end
    end

    sig { params(line: Integer, cells: T::Array[T.nilable(String)]).returns(T::Boolean) }
    def data?(line, cells)
      line > 1 && cells.any? { |cell| !cell.to_s.strip.empty? }
    end

    sig { params(row: RowResult, seen: T::Set[Integer]).returns(RowResult) }
    def mark_repeat(row, seen)
      id = row.key
      return row if id.nil? || seen.add?(id.hash)

      repeat = Issue.new(line: row.line, field: "external_id", severity: Severity::Error, code: "repeated_in_file",
                         value: id, hint: Hints::ALL.fetch("repeated_in_file"))
      RowResult.new(line: row.line, order: row.order, key: id, issues: row.issues + [repeat])
    end

    sig { params(line: Integer, severity: Severity, code: String, value: String).returns(Issue) }
    def file_issue(line, severity, code, value)
      Issue.new(line:, field: "file", severity:, code:, value: value[0, 80], hint: Hints::ALL.fetch(code))
    end
  end
end
