import type { Import } from "../../shared/api/types";
import { formatBytes, formatDateTime } from "../../shared/format";
import { Link } from "../../shared/router/navigation";
import { paths } from "../../shared/router/routes";
import { ErrorNote, Loading } from "../../shared/ui/QueryStates";
import { AmbiguityPanel } from "./AmbiguityPanel";
import { useActionConflict, useImport } from "./api";
import { ApplyPanel } from "./ApplyPanel";
import { DialectStrip, Figures } from "./Inspection";
import { IssueGroups } from "./IssueGroups";
import { RejectedRows } from "./RejectedRows";
import { StatusBadge } from "./StatusBadge";
import { canResolve, hasInspection, inspectionOf, isActive, statusText } from "./status";

function StatusLine({ record }: { record: Import }) {
  return (
    <div className="status-line" data-status={record.status}>
      <StatusBadge status={record.status} />
      <p role="status" aria-live="polite" aria-atomic="true">
        {statusText(record)}
      </p>
      {isActive(record.status) ? <span className="pulse" aria-hidden="true" /> : null}
    </div>
  );
}

function Body({ record }: { record: Import }) {
  const inspected = hasInspection(record.status);
  const inspection = inspectionOf(record);
  const conflict = useActionConflict(record.id);
  return (
    <>
      <header className="page-header">
        <p className="crumbs">
          <Link to={paths.sources()}>Sources</Link> <span aria-hidden="true">/</span>{" "}
          <Link to={paths.source(record.source_id)}>Source imports</Link>
        </p>
        <h1>
          Import #{record.id} <span className="filename">{record.filename}</span>
        </h1>
        <p className="muted small">
          {formatBytes(record.byte_size)}, uploaded {formatDateTime(record.created_at)}
          {record.finished_at === null ? "" : `, finished ${formatDateTime(record.finished_at)}`}
        </p>
      </header>
      <StatusLine record={record} />
      {conflict === null ? null : (
        <p role="alert" className="notice notice-error">
          {conflict}
        </p>
      )}
      <DialectStrip dialect={record.dialect} />
      {canResolve(record) ? <AmbiguityPanel key={record.status} record={record} /> : null}
      {inspected ? <Figures counts={record.counts} /> : null}
      {inspected || record.status === "duplicate" ? <ApplyPanel record={record} /> : null}
      {inspected ? (
        <IssueGroups
          importId={record.id}
          status={record.status}
          inspection={inspection}
          fileIssues={record.file_issues}
        />
      ) : null}
      {inspected && record.counts.rejected > 0 ? (
        <RejectedRows importId={record.id} status={record.status} inspection={inspection} />
      ) : null}
    </>
  );
}

export function ImportDetail({ importId }: { importId: number }) {
  const query = useImport(importId);

  if (query.isPending) return <Loading label="Loading import…" />;
  if (query.isError) {
    return (
      <ErrorNote
        error={query.error}
        onRetry={() => {
          void query.refetch();
        }}
      />
    );
  }
  return <Body record={query.data} />;
}
