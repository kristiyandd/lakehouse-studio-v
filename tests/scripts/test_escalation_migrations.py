import importlib.util
import sys
import time
from pathlib import Path
from types import ModuleType

import pytest

ROOT = Path(__file__).resolve().parents[2]


def _load() -> ModuleType:
    spec = importlib.util.spec_from_file_location("escalation_migrations", ROOT / "scripts" / "escalation_check.py")
    assert spec is not None
    assert spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


CHECK = _load()


def _migration(body: str) -> str:
    lines = "\n".join(f"    {line}" if line else "" for line in body.splitlines())
    return f"class Change < ActiveRecord::Migration[8.1]\n  def change\n{lines}\n  end\nend\n"


@pytest.mark.parametrize(
    ("body", "loss"),
    [
        ("remove_column :orders, :note, :text", "remove_column"),
        ("remove_columns :orders, :note, :total", "remove_column"),
        ("remove_reference :orders, :customer, index: true", "remove_reference/remove_timestamps"),
        ("remove_timestamps :orders", "remove_reference/remove_timestamps"),
        ("drop_table :orders", "drop_table"),
        ("drop_table(:orders) { |t| t.string :note }", "drop_table"),
        ("drop_join_table :orders, :tags", "drop_table"),
        ("rename_column :orders, :note, :remark", "rename_column"),
        ("rename_table :orders, :purchases", "rename_table"),
        ("change_column :orders, :total, :integer", "change_column"),
        ("change_table :orders do |t|\n  t.remove :note\nend", "t.remove"),
        ("change_table :orders do |t|\n  t.rename :note, :remark\nend", "t.rename"),
        ("change_table :orders do |t|\n  t.change :total, :integer\nend", "t.change"),
        ("change_table :orders do |t|\n  t.remove_references :customer\nend", "t.remove"),
        ("create_table :orders, force: :cascade do |t|\nend", "create_table force:"),
        ("Order.where(total: nil).delete_all", "delete_all/destroy_all"),
        ("remove_index :users, :email, unique: true", "remove_index of a unique index"),
        ("remove_index :users, name: 'index_users_on_email_unique'", "remove_index of a unique index"),
        ('execute "DROP TABLE orders"', "execute DROP TABLE"),
        ("execute 'TRUNCATE orders'", "execute TRUNCATE"),
        ('execute("DELETE FROM orders WHERE total IS NULL")', "execute DELETE FROM"),
        ('execute "ALTER TABLE orders DROP COLUMN note"', "execute DROP COLUMN"),
        ("execute <<~SQL\n  ALTER TABLE orders ALTER COLUMN total TYPE integer;\nSQL", "execute ALTER COLUMN ... TYPE"),
        ("execute <<-'SQL'\n  ALTER TABLE orders RENAME COLUMN a TO b\nSQL", "execute RENAME"),
        ("execute <<~SQL\n  UPDATE orders SET status = 'new' WHERE status IS NULL;\nSQL", "execute UPDATE"),
        ("drop_schema :reporting", "drop_schema"),
        ("drop_enum :order_status", "drop_enum"),
        ("drop_view :order_totals, cascade: true", "drop_view cascade/force"),
        ("drop_view :order_totals, force: :cascade", "drop_view cascade/force"),
        ("truncate :orders", "truncate"),
        ("truncate_tables :orders, :lines", "truncate"),
        ("Order.where(status: nil).update_all(status: 'new')", "update_all/update_columns"),
        ("order.update_columns(total_cents: 0)", "update_all/update_columns"),
        ("Order.delete_by(status: 'stale')", "delete_all/destroy_all"),
        ("Order.destroy_by(status: 'stale')", "delete_all/destroy_all"),
        ("connection.execute(sql)", "execute (not analysed)"),
        ('execute "DROP TABLE #{table}"', "execute (not analysed)"),
    ],
)
def test_each_data_losing_operation_is_flagged(body: str, loss: str) -> None:
    assert loss in CHECK.destructive_statements(_migration(body))


@pytest.mark.parametrize(
    "body",
    [
        "add_column :orders, :note, :text",
        "add_column :orders, :total_cents, :bigint, null: false, default: 0",
        "add_index :orders, :customer_id, algorithm: :concurrently",
        "add_reference :orders, :customer, foreign_key: true",
        "create_table :orders do |t|\n  t.string :note\n  t.timestamps\nend",
        "change_column_null :orders, :note, false",
        "change_column_default :orders, :status, from: nil, to: 'new'",
        "change_column_comment :orders, :note, 'free text'",
        "add_check_constraint :orders, 'total_cents >= 0', name: 'orders_total_positive'",
        "remove_check_constraint :orders, name: 'orders_total_positive'",
        "# drop_table :orders was considered\ncreate_table :carts",
        "add_column :orders, :note, :text, comment: 'never remove_column this'",
        "execute 'CREATE INDEX CONCURRENTLY a_idx ON orders (note)'",
        "drop_view :order_totals",
        "add_column :orders, :truncated_note, :text",
        "execute 'DROP VIEW order_totals'",
        "change_table :orders do |t|\n  t.string :remark\n  t.index :remark\nend",
    ],
)
def test_additive_or_rebuildable_operations_pass(body: str) -> None:
    assert CHECK.destructive_statements(_migration(body)) == []


def test_a_block_comment_is_not_code() -> None:
    source = "=begin\ndrop_table :orders\n=end\n" + _migration("create_table :carts")
    assert CHECK.destructive_statements(source) == []


def test_a_rollback_body_is_not_a_forward_loss() -> None:
    source = (
        "class CreateOrders < ActiveRecord::Migration[8.1]\n"
        "  def up\n    create_table :orders\n  end\n\n"
        "  def down\n    drop_table :orders\n    remove_column :carts, :order_id\n  end\nend\n"
    )
    assert CHECK.destructive_statements(source) == []


def test_a_reversible_block_drops_only_its_down_part() -> None:
    source = _migration(
        "reversible do |dir|\n  dir.up do\n    execute 'DELETE FROM orders'\n  end\n"
        "  dir.down do\n    drop_table :orders\n  end\nend"
    )
    assert CHECK.destructive_statements(source) == ["execute DELETE FROM"]


def test_an_up_after_the_down_is_still_read() -> None:
    source = (
        "class X < ActiveRecord::Migration[8.1]\n"
        "  def down\n    create_table :orders\n  end\n\n"
        "  def up\n    drop_table :orders\n  end\nend\n"
    )
    assert CHECK.destructive_statements(source) == ["drop_table"]


def test_a_plain_index_removal_is_shown_without_blocking() -> None:
    [finding] = CHECK.review(
        [CHECK.Change("A", "api/db/migrate/20261222120000_drop_index.rb")],
        lambda _path: _migration("remove_index :orders, :note"),
    )
    assert not finding.blocking
    assert "unique" in finding.reason


def test_the_check_stays_fast_on_a_large_migration() -> None:
    body = "add_column :orders, :note, :text # a note\n" * 20_000
    started = time.perf_counter()
    assert CHECK.destructive_statements(_migration(body)) == []
    assert time.perf_counter() - started < 2.0
