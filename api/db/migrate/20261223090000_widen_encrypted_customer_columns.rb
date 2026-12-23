# frozen_string_literal: true

class WidenEncryptedCustomerColumns < ActiveRecord::Migration[8.1]
  def up
    change_table :customers, bulk: true do |t|
      t.change :email, :string, limit: 2048, null: false
      t.change :name, :string, limit: 2048
    end
  end

  def down
    change_table :customers, bulk: true do |t|
      t.change :email, :string, limit: 510, null: false
      t.change :name, :string, limit: 1000
    end
  end
end
