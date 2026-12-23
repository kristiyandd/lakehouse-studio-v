# frozen_string_literal: true

class CreateRecords < ActiveRecord::Migration[8.1]
  def change
    create_table :customers do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :email, null: false, limit: 510
      t.string :name, limit: 1000
      t.timestamps
    end
    add_index :customers, %i[user_id email], unique: true

    create_table :orders do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :source, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :customer, null: false, foreign_key: true
      t.references :import, null: false, foreign_key: true, index: false
      t.string :external_id, null: false, limit: 64
      t.date :ordered_on, null: false
      t.decimal :amount, precision: 15, scale: 4, null: false
      t.string :currency, null: false, limit: 3
      t.string :digest, null: false, limit: 64
      t.integer :line, null: false
      t.timestamps
    end
    add_index :orders, %i[source_id external_id], unique: true
    add_index :orders, %i[source_id ordered_on amount]
    add_index :orders, %i[source_id id], order: { id: :desc }
    add_index :orders, %i[user_id id], order: { id: :desc }
    add_index :orders, %i[import_id id]
    add_check_constraint :orders, "currency ~ '^[A-Z]{3}$'", name: "orders_currency_iso"
  end
end
