import type { Import } from "../../shared/api/types";
import { formatBytes, formatCount, formatDateTime } from "../../shared/format";
import { Link } from "../../shared/router/navigation";
import { paths } from "../../shared/router/routes";
import { Empty, ErrorNote, Loading, LoadMore, retryPages } from "../../shared/ui/QueryStates";
import { useImports } from "./api";
import { StatusBadge } from "./StatusBadge";

function ImportRowItem({ record }: { record: Import }) {
  return (
    <tr>
      <td className="num">
        <Link to={paths.importDetail(record.id)}>#{record.id}</Link>
      </td>
      <td className="filename">{record.filename}</td>
      <td>
        <StatusBadge status={record.status} />
      </td>
      <td className="num">{formatCount(record.counts.rows)}</td>
      <td className="num">{formatCount(record.counts.rejected)}</td>
      <td className="num">{formatBytes(record.byte_size)}</td>
      <td>{formatDateTime(record.created_at)}</td>
    </tr>
  );
}

export function ImportList({ sourceId }: { sourceId: number }) {
  const imports = useImports(sourceId);
  const records = imports.data?.pages.flatMap((page) => page.imports) ?? [];

  return (
    <section className="section" aria-labelledby="imports-title">
      <h2 id="imports-title">Imports</h2>
      {imports.isPending ? <Loading label="Loading imports…" /> : null}
      {imports.isError ? (
        <ErrorNote
          error={imports.error}
          onRetry={() => {
            void retryPages(imports);
          }}
        />
      ) : null}
      {imports.isSuccess && records.length === 0 ? <Empty>No imports yet. Upload a file above.</Empty> : null}
      {records.length > 0 ? (
        <div className="table-wrap">
          <table className="data-table">
            <caption className="visually-hidden">Imports of this source, newest first</caption>
            <thead>
              <tr>
                <th scope="col" className="num">
                  Import
                </th>
                <th scope="col">File</th>
                <th scope="col">Status</th>
                <th scope="col" className="num">
                  Rows
                </th>
                <th scope="col" className="num">
                  Rejected
                </th>
                <th scope="col" className="num">
                  Size
                </th>
                <th scope="col">Uploaded</th>
              </tr>
            </thead>
            <tbody>
              {records.map((record) => (
                <ImportRowItem key={record.id} record={record} />
              ))}
            </tbody>
          </table>
        </div>
      ) : null}
      <LoadMore
        hasMore={imports.hasNextPage}
        loading={imports.isFetchingNextPage}
        label="Load older imports"
        onLoad={() => {
          void imports.fetchNextPage();
        }}
      />
    </section>
  );
}
