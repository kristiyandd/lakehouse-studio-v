import { arrayOf, bool, nullable, num, oneOf, optional, shape, str } from "./checked";
import type {
  ApiErrorBody,
  Import,
  ImportsPage,
  IssueGroupsResponse,
  OrdersPage,
  RowsPage,
  SessionResponse,
  Source,
  SourcesResponse,
} from "./types";

const user = shape({ id: num, email: str });
const severity = oneOf("error", "warning", "ambiguity");

const issue = shape({ line: num, field: str, severity, code: str, value: nullable(str), hint: str });

const dialect = shape({
  encoding: str,
  encoding_guessed: bool,
  col_sep: str,
  decimal_mark: oneOf(",", "."),
  decimal_mark_guessed: optional(bool),
  date_order: oneOf("dmy", "mdy", "ymd", "unknown"),
});

const counts = shape(
  Object.fromEntries(
    [
      "rows",
      "accepted",
      "rejected",
      "ambiguous",
      "warnings",
      "to_create",
      "to_update",
      "unchanged",
      "created",
      "updated",
    ].map((key) => [key, num]),
  ),
);

const source = shape({
  id: num,
  name: str,
  rules: shape({
    date_order: optional(oneOf("dmy", "mdy")),
    decimal_mark: optional(oneOf(",", ".")),
    encoding: optional(oneOf("UTF-8", "Windows-1251", "Windows-1252", "ISO-8859-2")),
  }),
  imports_count: num,
  last_import_at: nullable(str),
});

const importRecord = shape({
  id: num,
  source_id: num,
  filename: str,
  byte_size: num,
  checksum: str,
  status: oneOf(
    "queued",
    "inspecting",
    "review",
    "ready",
    "applying",
    "done",
    "failed",
    "duplicate",
    "superseded",
  ),
  duplicate_of: nullable(num),
  dialect: nullable(dialect),
  reconciliation: nullable(shape({ ok: bool, problems: arrayOf(str) })),
  counts,
  file_issues: arrayOf(issue),
  error: nullable(str),
  created_at: str,
  finished_at: nullable(str),
});

const issueGroup = shape({
  code: str,
  field: str,
  severity,
  hint: str,
  count: num,
  lines: arrayOf(num),
  values: arrayOf(nullable(str)),
});

const row = shape({
  line: num,
  status: oneOf("rejected", "ambiguous", "accepted"),
  change: nullable(oneOf("create", "update", "same")),
  issues: arrayOf(issue),
});

const order = shape({
  id: num,
  external_id: str,
  ordered_on: str,
  amount: str,
  currency: str,
  customer: shape({ email: str, name: nullable(str) }),
  source_id: num,
  import_id: num,
  line: num,
  updated_at: str,
});

const cursor = nullable(str);

export function isSessionResponse(value: unknown): value is SessionResponse {
  return shape({ user })(value);
}

export function isSource(value: unknown): value is Source {
  return source(value);
}

export function isSourcesResponse(value: unknown): value is SourcesResponse {
  return shape({ sources: arrayOf(source) })(value);
}

export function isImport(value: unknown): value is Import {
  return importRecord(value);
}

export function isImportsPage(value: unknown): value is ImportsPage {
  return shape({ imports: arrayOf(importRecord), next_cursor: cursor })(value);
}

export function isIssueGroupsResponse(value: unknown): value is IssueGroupsResponse {
  return shape({ groups: arrayOf(issueGroup) })(value);
}

export function isRowsPage(value: unknown): value is RowsPage {
  return shape({ rows: arrayOf(row), next_cursor: cursor })(value);
}

export function isOrdersPage(value: unknown): value is OrdersPage {
  return shape({ orders: arrayOf(order), next_cursor: cursor })(value);
}

export function isApiErrorBody(value: unknown): value is ApiErrorBody {
  return shape({ error: str })(value);
}
