# typed: false
# frozen_string_literal: true

module OpenapiSchemas
  module_function

  def ref(name)
    { "$ref" => "#/components/schemas/#{name}" }
  end

  def object(properties, optional: [])
    { type: :object, required: (properties.keys - optional).map(&:to_s), properties:, additionalProperties: false }
  end

  def list(item)
    { type: :array, items: item.is_a?(String) ? ref(item) : item }
  end

  def page(key, item)
    object({ key => list(item), next_cursor: { type: :string, nullable: true } })
  end

  def nullable(schema)
    schema.key?("$ref") ? { nullable: true, allOf: [schema] } : schema.merge(nullable: true)
  end

  STRING = { type: :string }.freeze
  INTEGER = { type: :integer }.freeze
  BOOLEAN = { type: :boolean }.freeze
  TIME = { type: :string, format: "date-time" }.freeze
  COUNTS = %i[rows accepted rejected ambiguous warnings to_create to_update unchanged created updated].freeze
  IMPORT_STATUSES = %w[queued inspecting review ready applying done failed duplicate superseded].freeze
  SEVERITY = { type: :string, enum: %w[error warning ambiguity] }.freeze
  DATE_ORDER = { type: :string, enum: %w[dmy mdy] }.freeze
  DECIMAL_MARK = { type: :string, enum: [",", "."] }.freeze
  ENCODING = { type: :string, enum: %w[UTF-8 Windows-1251 Windows-1252 ISO-8859-2] }.freeze
  CHOICES = %i[date_order decimal_mark encoding].freeze

  def import
    object({ id: INTEGER, source_id: INTEGER, filename: STRING, byte_size: INTEGER, checksum: STRING,
             status: { type: :string, enum: IMPORT_STATUSES }, duplicate_of: nullable(INTEGER),
             dialect: nullable(ref("Dialect")), counts: object(COUNTS.index_with { INTEGER }),
             file_issues: list("Issue"), reconciliation: nullable(ref("Reconciliation")),
             error: nullable(STRING), created_at: TIME, finished_at: nullable(TIME) })
  end

  def dialect
    object({ encoding: STRING, encoding_guessed: BOOLEAN, col_sep: STRING, decimal_mark: DECIMAL_MARK,
             decimal_mark_guessed: BOOLEAN, date_order: { type: :string, enum: %w[dmy mdy ymd unknown] } },
           optional: %i[decimal_mark_guessed])
  end

  def issue
    object({ line: INTEGER, field: STRING, severity: SEVERITY, code: STRING, value: nullable(STRING), hint: STRING })
  end

  def order
    object({ id: INTEGER, external_id: STRING, ordered_on: { type: :string, format: :date },
             amount: { type: :string, pattern: '^-?\d+\.\d+$' }, currency: { type: :string, pattern: "^[A-Z]{3}$" },
             customer: object({ email: STRING, name: nullable(STRING) }), source_id: INTEGER, import_id: INTEGER,
             line: INTEGER, updated_at: TIME })
  end

  def choices
    object({ date_order: DATE_ORDER, decimal_mark: DECIMAL_MARK, encoding: ENCODING }, optional: CHOICES)
  end

  def records
    {
      User: object({ id: INTEGER, email: STRING }), Session: object({ user: ref("User") }), SourceRules: choices,
      Source: object({ id: INTEGER, name: STRING, rules: ref("SourceRules"), imports_count: INTEGER,
                       last_import_at: nullable(TIME) }),
      Dialect: dialect, Issue: issue, Import: import, Order: order,
      Reconciliation: object({ ok: BOOLEAN, problems: list(STRING) }),
      IssueGroup: object({ code: STRING, field: STRING, severity: SEVERITY, hint: STRING, count: INTEGER,
                           lines: list(INTEGER), values: list(nullable(STRING)) }),
      Row: object({ line: INTEGER, status: { type: :string, enum: %w[accepted rejected ambiguous] },
                    change: { type: :string, enum: ["create", "update", "same", nil], nullable: true },
                    issues: list("Issue") })
    }
  end

  def all
    records.merge(
      SourcesResponse: object({ sources: list("Source") }), ResolutionRequest: choices,
      ImportsPage: page(:imports, "Import"), RowsPage: page(:rows, "Row"), OrdersPage: page(:orders, "Order"),
      IssueGroupsResponse: object({ groups: list("IssueGroup") }),
      ApiError: object({ error: STRING, details: { type: :object } }, optional: %i[details])
    )
  end
end
