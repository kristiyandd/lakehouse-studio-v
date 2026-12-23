# frozen_string_literal: true

class CreateImports < ActiveRecord::Migration[8.1]
  STATUSES = %w[queued inspecting review ready applying done failed duplicate superseded].freeze

  def change
    create_table :sources do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :name, null: false, limit: 120
      t.jsonb :rules, null: false, default: {}
      t.bigint :write_seq, null: false, default: 0
      t.bigint :held_by_import_id
      t.timestamps
    end
    add_index :sources, "user_id, lower(name)", unique: true, name: "index_sources_on_user_and_name"

    create_table :imports do |t|
      t.references :source, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :duplicate_of, foreign_key: { to_table: :imports, on_delete: :nullify }
      t.string :filename, null: false, limit: 255
      t.bigint :byte_size, null: false
      t.string :checksum, null: false, limit: 64
      t.string :status, null: false, default: "queued"
      t.jsonb :dialect
      t.jsonb :counts, null: false, default: {}
      t.jsonb :file_issues, null: false, default: []
      t.jsonb :issue_summary
      t.jsonb :reconciliation
      t.bigint :inspected_seq
      t.bigint :applied_seq
      t.datetime :exported_at
      t.string :error, limit: 500
      t.datetime :finished_at
      t.timestamps
    end
    add_index :imports, %i[source_id id], order: { id: :desc }
    add_index :imports, %i[source_id checksum],
              unique: true, name: "index_imports_one_live_per_checksum",
              where: "duplicate_of_id IS NULL AND status NOT IN ('failed', 'superseded')"
    add_check_constraint :imports, "byte_size > 0", name: "imports_byte_size_positive"
    add_check_constraint :imports, "status IN (#{STATUSES.map { |s| "'#{s}'" }.join(", ")})",
                         name: "imports_status_known"

    create_table :import_rows do |t|
      t.references :import, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.integer :line, null: false
      t.string :status, null: false
      t.string :change
      t.string :external_id, limit: 64
      t.string :digest, limit: 64
      t.text :payload
      t.jsonb :issues, null: false, default: []
    end
    add_index :import_rows, %i[import_id line], unique: true
    add_index :import_rows, %i[import_id status line]
    add_check_constraint :import_rows, "status IN ('accepted', 'rejected', 'ambiguous')",
                         name: "import_rows_status_known"
    add_check_constraint :import_rows, "change IS NULL OR change IN ('create', 'update', 'same')",
                         name: "import_rows_change_known"
  end
end
