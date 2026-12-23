# frozen_string_literal: true

class CreateIdentity < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :email, null: false, limit: 254
      t.string :password_digest, null: false
      t.timestamps
    end
    add_index :users, :email, unique: true
    add_check_constraint :users, "email = lower(email)", name: "users_email_lowercase"

    create_table :sessions do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.string :user_agent, limit: 255
      t.datetime :last_seen_at, null: false
      t.timestamps
    end
  end
end
