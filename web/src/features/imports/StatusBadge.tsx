import type { ImportStatus } from "../../shared/api/types";

const LABELS: Record<ImportStatus, string> = {
  queued: "Queued",
  inspecting: "Inspecting",
  review: "Needs review",
  ready: "Ready",
  applying: "Applying",
  done: "Applied",
  failed: "Failed",
  duplicate: "Duplicate",
  superseded: "Replaced",
};

export function StatusBadge({ status }: { status: ImportStatus }) {
  return (
    <span className="badge" data-status={status}>
      {LABELS[status]}
    </span>
  );
}
