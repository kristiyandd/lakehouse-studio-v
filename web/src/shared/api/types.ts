export interface User {
  id: number;
  email: string;
}

export interface SessionResponse {
  user: User;
}

export type DateOrder = "dmy" | "mdy";
type DetectedDateOrder = DateOrder | "ymd" | "unknown";
export type DecimalMark = "," | ".";
export type ResolvableEncoding = "UTF-8" | "Windows-1251" | "Windows-1252" | "ISO-8859-2";

export interface SourceRules {
  date_order?: DateOrder;
  decimal_mark?: DecimalMark;
  encoding?: ResolvableEncoding;
}

export interface Source {
  id: number;
  name: string;
  rules: SourceRules;
  imports_count: number;
  last_import_at: string | null;
}

export interface SourcesResponse {
  sources: Source[];
}

export interface CreateSourceRequest {
  name: string;
}

export type ImportStatus =
  "queued" | "inspecting" | "review" | "ready" | "applying" | "done" | "failed" | "duplicate" | "superseded";

export type Severity = "error" | "warning" | "ambiguity";

export interface Dialect {
  encoding: string;
  encoding_guessed: boolean;
  col_sep: string;
  decimal_mark: DecimalMark;
  decimal_mark_guessed?: boolean;
  date_order: DetectedDateOrder;
}

interface Reconciliation {
  ok: boolean;
  problems: string[];
}

export interface ImportCounts {
  rows: number;
  accepted: number;
  rejected: number;
  ambiguous: number;
  warnings: number;
  to_create: number;
  to_update: number;
  unchanged: number;
  created: number;
  updated: number;
}

export interface Issue {
  line: number;
  field: string;
  severity: Severity;
  code: string;
  value: string | null;
  hint: string;
}

export interface Import {
  id: number;
  source_id: number;
  filename: string;
  byte_size: number;
  checksum: string;
  status: ImportStatus;
  duplicate_of: number | null;
  dialect: Dialect | null;
  counts: ImportCounts;
  file_issues: Issue[];
  reconciliation: Reconciliation | null;
  error: string | null;
  created_at: string;
  finished_at: string | null;
}

export interface ImportsPage {
  imports: Import[];
  next_cursor: string | null;
}

export interface IssueGroup {
  code: string;
  field: string;
  severity: Severity;
  hint: string;
  count: number;
  lines: number[];
  values: (string | null)[];
}

export interface IssueGroupsResponse {
  groups: IssueGroup[];
}

export type RowStatus = "rejected" | "ambiguous" | "accepted";
type RowChange = "create" | "update" | "same";

export interface ImportRow {
  line: number;
  status: RowStatus;
  change: RowChange | null;
  issues: Issue[];
}

export interface RowsPage {
  rows: ImportRow[];
  next_cursor: string | null;
}

export interface ResolutionRequest {
  date_order?: DateOrder;
  decimal_mark?: DecimalMark;
  encoding?: ResolvableEncoding;
}

interface MaskedCustomer {
  email: string;
  name: string | null;
}

export interface Order {
  id: number;
  external_id: string;
  ordered_on: string;
  amount: string;
  currency: string;
  customer: MaskedCustomer;
  source_id: number;
  import_id: number;
  line: number;
  updated_at: string;
}

export interface OrdersPage {
  orders: Order[];
  next_cursor: string | null;
}

export interface ApiErrorBody {
  error: string;
  details?: Record<string, unknown>;
}
