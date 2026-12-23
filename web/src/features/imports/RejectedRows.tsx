import type { ImportRow, ImportStatus } from "../../shared/api/types";
import { ErrorNote, Loading, LoadMore, retryPages } from "../../shared/ui/QueryStates";
import type { Inspection } from "./status";
import { useRows } from "./api";
import { displayValue } from "./IssueGroups";

function RejectedRow({ row }: { row: ImportRow }) {
  return (
    <tr>
      <th scope="row" className="num">
        {row.line}
      </th>
      <td>
        <ul className="row-issues">
          {row.issues.map((issue) => (
            <li key={`${issue.field}-${issue.code}`}>
              <code>{issue.field}</code> <span className="value">{displayValue(issue.value)}</span>{" "}
              <span className="muted">{issue.hint}</span>
            </li>
          ))}
        </ul>
      </td>
    </tr>
  );
}

interface Props {
  importId: number;
  status: ImportStatus;
  inspection: Inspection;
}

export function RejectedRows({ importId, status, inspection }: Props) {
  const rows = useRows(importId, "rejected", status, inspection);
  const items = rows.data?.pages.flatMap((page) => page.rows) ?? [];

  return (
    <section className="section" aria-labelledby="rejected-title">
      <h2 id="rejected-title">Rejected rows</h2>
      {rows.isLoading ? <Loading label="Loading rejected rows…" /> : null}
      {rows.isError ? (
        <ErrorNote
          error={rows.error}
          onRetry={() => {
            void retryPages(rows);
          }}
        />
      ) : null}
      {rows.isSuccess && items.length === 0 ? <p className="muted">No rows were rejected.</p> : null}
      {items.length > 0 ? (
        <div className="table-wrap">
          <table className="data-table">
            <caption className="visually-hidden">Rows that were refused, with the reason</caption>
            <thead>
              <tr>
                <th scope="col" className="num">
                  Line
                </th>
                <th scope="col">Why it was refused</th>
              </tr>
            </thead>
            <tbody>
              {items.map((row) => (
                <RejectedRow key={row.line} row={row} />
              ))}
            </tbody>
          </table>
        </div>
      ) : null}
      <LoadMore
        hasMore={rows.hasNextPage}
        loading={rows.isFetchingNextPage}
        label="Load more rejected rows"
        onLoad={() => {
          void rows.fetchNextPage();
        }}
      />
    </section>
  );
}
