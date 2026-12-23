import { errorMessage, hasStatus } from "../../shared/api/http";
import { useSingleFlight } from "../../shared/api/singleFlight";
import type { Import } from "../../shared/api/types";
import { formatCount } from "../../shared/format";
import { Link } from "../../shared/router/navigation";
import { paths } from "../../shared/router/routes";
import { useApply } from "./api";

function DiffFigures({ record }: { record: Import }) {
  const { counts } = record;
  const done = record.status === "done";
  const figures = done
    ? [
        { key: "create", label: "Created", value: counts.created },
        { key: "update", label: "Updated", value: counts.updated },
        { key: "same", label: "Unchanged", value: counts.unchanged },
      ]
    : [
        { key: "create", label: "To create", value: counts.to_create },
        { key: "update", label: "To update", value: counts.to_update },
        { key: "same", label: "Unchanged", value: counts.unchanged },
      ];
  return (
    <dl className="figures diff">
      {figures.map((figure) => (
        <div key={figure.key} className="figure" data-kind={figure.key}>
          <dt>{figure.label}</dt>
          <dd>{formatCount(figure.value)}</dd>
        </div>
      ))}
    </dl>
  );
}

function ApplyAction({ record }: { record: Import }) {
  const apply = useApply(record.id);
  const applyOnce = useSingleFlight(apply.mutate);

  switch (record.status) {
    case "ready":
      return (
        <>
          <button
            type="button"
            className="button button-primary"
            disabled={apply.isPending}
            onClick={() => {
              applyOnce({});
            }}
          >
            {apply.isPending ? "Applying…" : "Apply changes"}
          </button>
          {record.counts.rejected > 0 ? (
            <p className="muted small">Rejected rows are left out; they are listed below.</p>
          ) : null}
          {apply.isError && !hasStatus(apply.error, 409) ? (
            <p role="alert" className="field-error">
              {errorMessage(apply.error)}
            </p>
          ) : null}
        </>
      );
    case "review":
      return <p className="muted">Settle the open questions above before applying.</p>;
    case "applying":
      return <p className="muted">Applying…</p>;
    case "done":
      return (
        <>
          <p>
            Applied. <Link to={paths.orders(record.source_id)}>See the orders</Link>
          </p>
          {record.reconciliation?.ok === false ? (
            <div role="alert" className="notice notice-error">
              <p>The stored orders do not match this file:</p>
              <ul>
                {record.reconciliation.problems.map((problem) => (
                  <li key={problem}>{problem}</li>
                ))}
              </ul>
            </div>
          ) : null}
        </>
      );
    case "queued":
    case "inspecting":
    case "failed":
    case "duplicate":
    case "superseded":
      return null;
  }
}

export function ApplyPanel({ record }: { record: Import }) {
  if (record.status === "duplicate") {
    return (
      <section className="section notice notice-info" aria-labelledby="diff-title">
        <h2 id="diff-title">Nothing to apply</h2>
        {record.duplicate_of === null ? (
          <p>This exact file was already imported into this source.</p>
        ) : (
          <p>
            Already imported as{" "}
            <Link to={paths.importDetail(record.duplicate_of)}>#{record.duplicate_of}</Link>. Uploading the
            same file again changes nothing.
          </p>
        )}
      </section>
    );
  }

  return (
    <section className="section" aria-labelledby="diff-title">
      <h2 id="diff-title">{record.status === "done" ? "What changed" : "What applying will change"}</h2>
      <DiffFigures record={record} />
      <ApplyAction record={record} />
    </section>
  );
}
