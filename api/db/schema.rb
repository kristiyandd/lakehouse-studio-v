# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_23_090000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "customers", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "email", limit: 2048, null: false
    t.string "name", limit: 2048
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "email"], name: "index_customers_on_user_id_and_email", unique: true
  end

  create_table "import_rows", force: :cascade do |t|
    t.bigint "import_id", null: false
    t.integer "line", null: false
    t.string "status", null: false
    t.string "change"
    t.string "external_id", limit: 64
    t.string "digest", limit: 64
    t.text "payload"
    t.jsonb "issues", default: [], null: false
    t.index ["import_id", "line"], name: "index_import_rows_on_import_id_and_line", unique: true
    t.index ["import_id", "status", "line"], name: "index_import_rows_on_import_id_and_status_and_line"
    t.check_constraint "change IS NULL OR (change::text = ANY (ARRAY['create'::character varying::text, 'update'::character varying::text, 'same'::character varying::text]))", name: "import_rows_change_known"
    t.check_constraint "status::text = ANY (ARRAY['accepted'::character varying::text, 'rejected'::character varying::text, 'ambiguous'::character varying::text])", name: "import_rows_status_known"
  end

  create_table "imports", force: :cascade do |t|
    t.bigint "source_id", null: false
    t.bigint "duplicate_of_id"
    t.string "filename", limit: 255, null: false
    t.bigint "byte_size", null: false
    t.string "checksum", limit: 64, null: false
    t.string "status", default: "queued", null: false
    t.jsonb "dialect"
    t.jsonb "counts", default: {}, null: false
    t.jsonb "file_issues", default: [], null: false
    t.jsonb "issue_summary"
    t.jsonb "reconciliation"
    t.bigint "inspected_seq"
    t.bigint "applied_seq"
    t.datetime "exported_at"
    t.string "error", limit: 500
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["duplicate_of_id"], name: "index_imports_on_duplicate_of_id"
    t.index ["source_id", "checksum"], name: "index_imports_one_live_per_checksum", unique: true, where: "((duplicate_of_id IS NULL) AND ((status)::text <> ALL (ARRAY[('failed'::character varying)::text, ('superseded'::character varying)::text])))"
    t.index ["source_id", "id"], name: "index_imports_on_source_id_and_id", order: { id: :desc }
    t.check_constraint "byte_size > 0", name: "imports_byte_size_positive"
    t.check_constraint "status::text = ANY (ARRAY['queued'::character varying::text, 'inspecting'::character varying::text, 'review'::character varying::text, 'ready'::character varying::text, 'applying'::character varying::text, 'done'::character varying::text, 'failed'::character varying::text, 'duplicate'::character varying::text, 'superseded'::character varying::text])", name: "imports_status_known"
  end

  create_table "orders", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "source_id", null: false
    t.bigint "customer_id", null: false
    t.bigint "import_id", null: false
    t.string "external_id", limit: 64, null: false
    t.date "ordered_on", null: false
    t.decimal "amount", precision: 15, scale: 4, null: false
    t.string "currency", limit: 3, null: false
    t.string "digest", limit: 64, null: false
    t.integer "line", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["customer_id"], name: "index_orders_on_customer_id"
    t.index ["import_id", "id"], name: "index_orders_on_import_id_and_id"
    t.index ["source_id", "external_id"], name: "index_orders_on_source_id_and_external_id", unique: true
    t.index ["source_id", "id"], name: "index_orders_on_source_id_and_id", order: { id: :desc }
    t.index ["source_id", "ordered_on", "amount"], name: "index_orders_on_source_id_and_ordered_on_and_amount"
    t.index ["user_id", "id"], name: "index_orders_on_user_id_and_id", order: { id: :desc }
    t.check_constraint "currency::text ~ '^[A-Z]{3}$'::text", name: "orders_currency_iso"
  end

  create_table "sessions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "user_agent", limit: 255
    t.datetime "last_seen_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "sources", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "name", limit: 120, null: false
    t.jsonb "rules", default: {}, null: false
    t.bigint "write_seq", default: 0, null: false
    t.bigint "held_by_import_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "user_id, lower((name)::text)", name: "index_sources_on_user_and_name", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.string "email", limit: 254, null: false
    t.string "password_digest", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.check_constraint "email::text = lower(email::text)", name: "users_email_lowercase"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "customers", "users", on_delete: :cascade
  add_foreign_key "import_rows", "imports", on_delete: :cascade
  add_foreign_key "imports", "imports", column: "duplicate_of_id", on_delete: :nullify
  add_foreign_key "imports", "sources", on_delete: :cascade
  add_foreign_key "orders", "customers"
  add_foreign_key "orders", "imports"
  add_foreign_key "orders", "sources", on_delete: :cascade
  add_foreign_key "orders", "users", on_delete: :cascade
  add_foreign_key "sessions", "users", on_delete: :cascade
  add_foreign_key "sources", "users", on_delete: :cascade
end
