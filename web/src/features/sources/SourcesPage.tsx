import { useState } from "react";
import type { SubmitEvent } from "react";

import { errorMessage, fieldErrors } from "../../shared/api/http";
import { useSingleFlight } from "../../shared/api/singleFlight";
import type { Source } from "../../shared/api/types";
import { formatDateTime, plural } from "../../shared/format";
import { Link } from "../../shared/router/navigation";
import { paths } from "../../shared/router/routes";
import { Empty, ErrorNote, Loading } from "../../shared/ui/QueryStates";
import { describeRules, useCreateSource, useSources } from "./api";

function CreateSourceForm() {
  const [name, setName] = useState("");
  const create = useCreateSource();
  const createOnce = useSingleFlight(create.mutate);
  const nameErrors = fieldErrors(create.error, "name");

  function handleSubmit(event: SubmitEvent<HTMLFormElement>) {
    event.preventDefault();
    createOnce(name.trim(), {
      onSuccess: () => {
        setName("");
      },
    });
  }

  return (
    <form className="inline-form" onSubmit={handleSubmit} aria-labelledby="new-source-title">
      <h2 id="new-source-title">Add a source</h2>
      <label className="field">
        <span>Shop name</span>
        <input
          name="name"
          required
          maxLength={120}
          value={name}
          aria-invalid={nameErrors.length > 0}
          aria-describedby={create.isError ? "new-source-error" : undefined}
          onChange={(event) => {
            setName(event.target.value);
          }}
        />
      </label>
      <button type="submit" className="button button-primary" disabled={create.isPending}>
        {create.isPending ? "Adding…" : "Add source"}
      </button>
      {create.isError ? (
        <p id="new-source-error" role="alert" className="field-error">
          {nameErrors.length > 0 ? `Name ${nameErrors.join(", ")}` : errorMessage(create.error)}
        </p>
      ) : null}
    </form>
  );
}

function SourceRow({ source }: { source: Source }) {
  const rules = describeRules(source.rules);
  return (
    <li className="source-row">
      <Link to={paths.source(source.id)} className="source-name">
        {source.name}
      </Link>
      <span className="muted">{plural(source.imports_count, "import", "imports")}</span>
      <span className="muted">
        {source.last_import_at === null ? "No imports yet" : `Last ${formatDateTime(source.last_import_at)}`}
      </span>
      <span className="rules">{rules.length === 0 ? "No rules yet" : rules.join("; ")}</span>
    </li>
  );
}

export function SourcesPage() {
  const sources = useSources();

  return (
    <>
      <h1>Sources</h1>
      <p className="lede">
        Each source is a shop that sends you order files. Rules you settle are kept per source.
      </p>
      <CreateSourceForm />
      <section aria-labelledby="source-list-title" className="section">
        <h2 id="source-list-title">Your sources</h2>
        {sources.isPending ? <Loading label="Loading sources…" /> : null}
        {sources.isError ? (
          <ErrorNote
            error={sources.error}
            onRetry={() => {
              void sources.refetch();
            }}
          />
        ) : null}
        {sources.data?.length === 0 ? <Empty>No sources yet. Add the first shop above.</Empty> : null}
        {sources.data !== undefined && sources.data.length > 0 ? (
          <ul className="source-list">
            {sources.data.map((source) => (
              <SourceRow key={source.id} source={source} />
            ))}
          </ul>
        ) : null}
      </section>
    </>
  );
}
