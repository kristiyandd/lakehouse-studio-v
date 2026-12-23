import type {
  DateOrder,
  DecimalMark,
  Dialect,
  Import,
  ImportStatus,
  ResolutionRequest,
  ResolvableEncoding,
} from "../../shared/api/types";

const POLL_INTERVAL_MS = 1500;

const ACTIVE: readonly ImportStatus[] = ["queued", "inspecting", "applying"];
const INSPECTED: readonly ImportStatus[] = ["review", "ready", "applying", "done"];

export const ENCODINGS: readonly ResolvableEncoding[] = [
  "UTF-8",
  "Windows-1251",
  "Windows-1252",
  "ISO-8859-2",
];

export type Inspection = string;

export function inspectionOf(record: Import): Inspection {
  const { rows, accepted, rejected, ambiguous, warnings } = record.counts;
  return JSON.stringify([
    record.dialect,
    rows,
    accepted,
    rejected,
    ambiguous,
    warnings,
    record.file_issues.length,
  ]);
}

export function isActive(status: ImportStatus | undefined): boolean {
  return status !== undefined && ACTIVE.includes(status);
}

export function hasInspection(status: ImportStatus): boolean {
  return INSPECTED.includes(status);
}

export function pollInterval(status: ImportStatus | undefined): number | false {
  return isActive(status) ? POLL_INTERVAL_MS : false;
}

export function statusText(record: Import): string {
  switch (record.status) {
    case "queued":
      return "Queued. Inspection starts shortly.";
    case "inspecting":
      return "Inspecting the file…";
    case "review":
      return "Inspected. Some values have two readings; settle them before applying.";
    case "ready":
      return "Inspected. Ready to apply.";
    case "applying":
      return "Applying changes…";
    case "done":
      return "Applied.";
    case "failed":
      return `Failed: ${record.error ?? "the file could not be read."}`;
    case "superseded":
      return "Applied earlier. A newer upload of the same file replaced it.";
    case "duplicate":
      return record.duplicate_of === null
        ? "This exact file was imported before. Nothing new to apply."
        : `This exact file was already imported as #${String(record.duplicate_of)}. Nothing new to apply.`;
  }
}

export function needsDateOrder(dialect: Dialect | null): boolean {
  return dialect?.date_order === "unknown";
}

export function needsEncoding(dialect: Dialect | null): boolean {
  return dialect?.encoding_guessed === true;
}

export function needsDecimalMark(dialect: Dialect | null): boolean {
  return dialect?.decimal_mark_guessed === true;
}

export function canResolve(record: Import): boolean {
  return (
    (record.status === "review" || record.status === "ready") &&
    (needsDateOrder(record.dialect) || needsEncoding(record.dialect) || needsDecimalMark(record.dialect))
  );
}

export function defaultEncoding(detected: string | undefined): ResolvableEncoding {
  return ENCODINGS.find((encoding) => encoding.toLowerCase() === detected?.toLowerCase()) ?? "UTF-8";
}

interface ResolutionChoice {
  askDateOrder: boolean;
  dateOrder: DateOrder | null;
  askEncoding: boolean;
  encoding: ResolvableEncoding;
  askDecimalMark?: boolean;
  decimalMark?: DecimalMark | null;
}

export type ResolutionResult = { ok: true; request: ResolutionRequest } | { ok: false; message: string };

export function buildResolution(choice: ResolutionChoice): ResolutionResult {
  const request: ResolutionRequest = {};
  if (choice.askDateOrder) {
    if (choice.dateOrder === null)
      return { ok: false, message: "Choose how dates in this source are written." };
    request.date_order = choice.dateOrder;
  }
  if (choice.askDecimalMark === true) {
    if (choice.decimalMark === null || choice.decimalMark === undefined)
      return { ok: false, message: "Choose the decimal mark of this source." };
    request.decimal_mark = choice.decimalMark;
  }
  if (choice.askEncoding) request.encoding = choice.encoding;
  if (Object.keys(request).length === 0) return { ok: false, message: "There is nothing to settle." };
  return { ok: true, request };
}

const SEPARATORS: Record<string, string> = { ";": "semicolon", ",": "comma", "\t": "tab", "|": "pipe" };

export function describeSeparator(colSep: string): string {
  const name = SEPARATORS[colSep];
  return name === undefined ? colSep : `${colSep === "\t" ? "⇥" : colSep} ${name}`;
}

export function describeDecimalMark(mark: string): string {
  return mark === "," ? "comma, 12,50" : "point, 12.50";
}

export function describeDateOrder(order: Dialect["date_order"]): string {
  switch (order) {
    case "dmy":
      return "day first";
    case "mdy":
      return "month first";
    case "ymd":
      return "year first";
    case "unknown":
      return "unknown, two readings";
  }
}
