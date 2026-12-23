import type { ImportStatus, Issue, IssueGroup, Severity } from "../../shared/api/types";
import { plural } from "../../shared/format";
import { ErrorNote, Loading } from "../../shared/ui/QueryStates";
import type { Inspection } from "./status";
import { useIssueGroups } from "./api";

const SEVERITY_LABELS: Record<Severity, string> = {
  error: "Refused",
  warning: "Kept, flagged",
  ambiguity: "Two readings",
};

function SeverityTag({ severity }: { severity: Severity }) {
  return (
    <span className="severity" data-severity={severity}>
      {SEVERITY_LABELS[severity]}
    </span>
  );
}

export function displayValue(value: string | null): string {
  if (value === null) return "hidden";
  return value === "" ? "(empty)" : value;
}

function issueLabel(code: string): string {
  const words = code.replaceAll("_", " ");
  return words.charAt(0).toUpperCase() + words.slice(1);
}

function sampleLines(group: IssueGroup): string {
  const shown = group.lines.map(String).join(", ");
  return group.count > group.lines.length ? `${shown} and more` : shown;
}

function GroupItem({ group }: { group: IssueGroup }) {
  return (
    <li className="issue-group" data-severity={group.severity}>
      <div className="issue-group-head">
        <SeverityTag severity={group.severity} />
        <h3>
          <code>{group.field}</code> {issueLabel(group.code)}
        </h3>
        <span className="issue-count">{plural(group.count, "row", "rows")}</span>
      </div>
      <p>{group.hint}</p>
      <p className="muted small">
        {group.count === 1 ? "Line" : "Lines"} {sampleLines(group)}
      </p>
      {group.values.length > 0 ? (
        <ul className="samples" aria-label={`Sample values of ${group.field}`}>
          {group.values.map((value, index) => (
            <li key={`${String(index)}-${value ?? "null"}`} data-hidden={value === null}>
              {displayValue(value)}
            </li>
          ))}
        </ul>
      ) : null}
    </li>
  );
}

function FileIssues({ issues }: { issues: Issue[] }) {
  if (issues.length === 0) return null;
  return (
    <div className="file-issues">
      <h3>About the whole file</h3>
      <ul>
        {issues.map((issue) => (
          <li key={`${issue.code}-${String(issue.line)}-${issue.field}`}>
            <SeverityTag severity={issue.severity} /> {issue.hint}
          </li>
        ))}
      </ul>
    </div>
  );
}

interface Props {
  importId: number;
  status: ImportStatus;
  inspection: Inspection;
  fileIssues: Issue[];
}

export function IssueGroups({ importId, status, inspection, fileIssues }: Props) {
  const groups = useIssueGroups(importId, status, inspection);

  return (
    <section className="section" aria-labelledby="issues-title">
      <h2 id="issues-title">Problems found</h2>
      <FileIssues issues={fileIssues} />
      {groups.isLoading ? <Loading label="Loading problems…" /> : null}
      {groups.isError ? (
        <ErrorNote
          error={groups.error}
          onRetry={() => {
            void groups.refetch();
          }}
        />
      ) : null}
      {groups.data?.length === 0 && fileIssues.length === 0 ? (
        <p className="muted">No problems. Every row reads one way only.</p>
      ) : null}
      {groups.data !== undefined && groups.data.length > 0 ? (
        <ul className="issue-groups">
          {groups.data.map((group) => (
            <GroupItem key={`${group.severity}-${group.field}-${group.code}`} group={group} />
          ))}
        </ul>
      ) : null}
    </section>
  );
}
