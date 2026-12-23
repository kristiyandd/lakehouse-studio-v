import { plural } from "../../shared/format";
import { useSources } from "../sources/api";
import { Link } from "../../shared/router/navigation";
import { paths } from "../../shared/router/routes";
import { Empty, ErrorNote, Loading, LoadMore, retryPages } from "../../shared/ui/QueryStates";
import { useOrders } from "./api";
import { OrdersTable } from "./OrdersTable";

export function OrdersPage({ sourceId }: { sourceId: number | null }) {
  const orders = useOrders(sourceId);
  const sources = useSources();
  const sourceName = sources.data?.find((source) => source.id === sourceId)?.name;
  const rows = orders.data?.pages.flatMap((page) => page.orders) ?? [];

  return (
    <>
      <header className="page-header">
        {sourceId === null ? null : (
          <p className="crumbs">
            <Link to={paths.source(sourceId)}>Back to the source</Link>
          </p>
        )}
        <h1>Orders</h1>
        <p className="lede">
          Newest first. Customer details are masked; each order shows the import and line it came from.
        </p>
        {sourceId === null ? null : (
          <p className="small">
            Showing {sourceName ?? "one source"}. <Link to={paths.orders()}>Show all sources</Link>
          </p>
        )}
      </header>
      {orders.isPending ? <Loading label="Loading orders…" /> : null}
      {orders.isError ? (
        <ErrorNote
          error={orders.error}
          onRetry={() => {
            void retryPages(orders);
          }}
        />
      ) : null}
      {orders.isSuccess && rows.length === 0 ? (
        <Empty>No orders yet. Apply an import to add them.</Empty>
      ) : null}
      {rows.length > 0 ? <OrdersTable orders={rows} /> : null}
      <p role="status" className="muted small">
        {rows.length > 0
          ? `${plural(rows.length, "order", "orders")} loaded${orders.hasNextPage ? ", more available" : ""}.`
          : ""}
      </p>
      <LoadMore
        hasMore={orders.hasNextPage}
        loading={orders.isFetchingNextPage}
        label="Load more orders"
        onLoad={() => {
          void orders.fetchNextPage();
        }}
      />
    </>
  );
}
