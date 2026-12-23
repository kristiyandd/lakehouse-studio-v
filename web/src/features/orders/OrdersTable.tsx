import { useVirtualizer } from "@tanstack/react-virtual";
import { useRef } from "react";

import type { Order } from "../../shared/api/types";
import { formatAmount, formatCalendarDate } from "../../shared/format";

const ROW_HEIGHT = 44;
const COLUMNS = ["Order", "Ordered on", "Amount", "Customer email", "Customer name", "From"] as const;

function OrderCells({ order }: { order: Order }) {
  return (
    <>
      <span role="cell" className="mono">
        {order.external_id}
      </span>
      <span role="cell">{formatCalendarDate(order.ordered_on)}</span>
      <span role="cell" className="num">
        {formatAmount(order.amount, order.currency)}
      </span>
      <span role="cell" className="masked">
        {order.customer.email}
      </span>
      <span role="cell" className="masked">
        {order.customer.name ?? "—"}
      </span>
      <span role="cell" className="muted">
        #{order.import_id}, line {order.line}
      </span>
    </>
  );
}

export function OrdersTable({ orders }: { orders: Order[] }) {
  const scrollRef = useRef<HTMLDivElement>(null);
  // eslint-disable-next-line react-hooks/incompatible-library -- TanStack Virtual returns fresh functions each render; this component is not memoised
  const virtualizer = useVirtualizer({
    count: orders.length,
    getScrollElement: () => scrollRef.current,
    estimateSize: () => ROW_HEIGHT,
    overscan: 10,
  });

  return (
    <div role="table" aria-label="Orders" aria-rowcount={orders.length + 1} className="vtable">
      <div role="rowgroup" className="vtable-head">
        <div role="row" aria-rowindex={1} className="vtable-row">
          {COLUMNS.map((column) => (
            <span key={column} role="columnheader" className={column === "Amount" ? "num" : undefined}>
              {column}
            </span>
          ))}
        </div>
      </div>
      <div
        ref={scrollRef}
        role="rowgroup"
        className="vtable-body"
        tabIndex={0}
        aria-label="Order rows, scrollable"
      >
        <div style={{ height: `${String(virtualizer.getTotalSize())}px`, position: "relative" }}>
          {virtualizer.getVirtualItems().map((item) => {
            const order = orders[item.index];
            if (order === undefined) return null;
            return (
              <div
                key={order.id}
                role="row"
                aria-rowindex={item.index + 2}
                className="vtable-row"
                style={{ height: `${String(item.size)}px`, transform: `translateY(${String(item.start)}px)` }}
              >
                <OrderCells order={order} />
              </div>
            );
          })}
        </div>
      </div>
    </div>
  );
}
