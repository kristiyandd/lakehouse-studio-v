import { Link } from "../../shared/router/navigation";
import { paths } from "../../shared/router/routes";
import { ErrorNote, Loading } from "../../shared/ui/QueryStates";
import { describeRules, useSources } from "./api";

export function SourceHeader({ sourceId }: { sourceId: number }) {
  const sources = useSources();

  if (sources.isPending) return <Loading label="Loading source…" />;
  if (sources.isError) {
    return (
      <ErrorNote
        error={sources.error}
        onRetry={() => {
          void sources.refetch();
        }}
      />
    );
  }
  const source = sources.data.find((item) => item.id === sourceId);
  if (source === undefined) {
    return (
      <>
        <h1>Source not found</h1>
        <p>
          <Link to={paths.sources()}>Back to sources</Link>
        </p>
      </>
    );
  }
  const rules = describeRules(source.rules);

  return (
    <header className="page-header">
      <p className="crumbs">
        <Link to={paths.sources()}>Sources</Link>
      </p>
      <h1>{source.name}</h1>
      <div className="rule-line">
        <h2 className="inline-heading">Rules</h2>
        {rules.length === 0 ? (
          <span className="muted">None yet. Settling a question on an import saves it here.</span>
        ) : (
          <ul className="chips">
            {rules.map((rule) => (
              <li key={rule}>{rule}</li>
            ))}
          </ul>
        )}
        <Link to={paths.orders(source.id)}>Orders from this source</Link>
      </div>
    </header>
  );
}
