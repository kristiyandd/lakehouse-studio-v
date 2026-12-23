import { fireEvent, screen, waitFor, within } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

import { makeOrder, mockApi, renderWithClient } from "../../test/api";
import { axeViolations } from "../../test/axe";
import { OrdersPage } from "./OrdersPage";

function pageOf(from: number, count: number) {
  return Array.from({ length: count }, (_, index) => makeOrder(from + index));
}

describe("OrdersPage", () => {
  beforeEach(() => {
    vi.spyOn(HTMLElement.prototype, "clientHeight", "get").mockReturnValue(440);
    vi.spyOn(HTMLElement.prototype, "clientWidth", "get").mockReturnValue(1000);
  });

  it("shows the customer exactly as the API masked it", async () => {
    mockApi({ "GET /orders": { status: 200, body: { orders: [makeOrder(1)], next_cursor: null } } });
    renderWithClient(<OrdersPage sourceId={null} />);

    const table = await screen.findByRole("table", { name: "Orders" });
    const rows = within(table).getAllByRole("row");
    const cells = within(rows[1] ?? table).getAllByRole("cell");
    expect(cells.map((cell) => cell.textContent)).toEqual([
      "ORD-1001",
      "3 Apr 2026",
      "€1,234.50",
      "a***@shop.example",
      "I*** P***",
      "#7, line 2",
    ]);
  });

  it("renders only the visible slice of a long list", async () => {
    mockApi({ "GET /orders": { status: 200, body: { orders: pageOf(1, 500), next_cursor: null } } });
    renderWithClient(<OrdersPage sourceId={null} />);

    const table = await screen.findByRole("table", { name: "Orders" });
    const rendered = within(table).getAllByRole("row").length - 1;
    expect(table.getAttribute("aria-rowcount")).toBe("501");
    expect(rendered).toBeGreaterThan(0);
    expect(rendered).toBeLessThan(50);
  });

  it("loads the next keyset page for one source", async () => {
    const calls = mockApi({
      "GET /sources": {
        status: 200,
        body: { sources: [{ id: 3, name: "Sofia shop", rules: {}, imports_count: 1, last_import_at: null }] },
      },
      "GET /orders?source_id=3": { status: 200, body: { orders: pageOf(1, 2), next_cursor: "c2" } },
      "GET /orders?source_id=3&cursor=c2": { status: 200, body: { orders: pageOf(3, 1), next_cursor: null } },
    });
    renderWithClient(<OrdersPage sourceId={3} />);

    fireEvent.click(await screen.findByRole("button", { name: "Load more orders" }));

    await waitFor(() => {
      expect(screen.getByRole("table", { name: "Orders" }).getAttribute("aria-rowcount")).toBe("4");
    });
    expect(calls.map((call) => call.path).filter((path) => path.startsWith("/orders"))).toEqual([
      "/orders?source_id=3",
      "/orders?source_id=3&cursor=c2",
    ]);
    expect(screen.getByText(/Showing Sofia shop\./)).toBeDefined();
    expect(screen.queryByRole("button", { name: "Load more orders" })).toBeNull();
  });

  it("invites an import when there are no orders", async () => {
    mockApi({ "GET /orders": { status: 200, body: { orders: [], next_cursor: null } } });
    renderWithClient(<OrdersPage sourceId={null} />);

    expect(await screen.findByText("No orders yet. Apply an import to add them.")).toBeDefined();
  });

  it("shows the API error and refuses a malformed page", async () => {
    mockApi({ "GET /orders": { status: 200, body: { orders: [{ id: 1 }], next_cursor: null } } });
    renderWithClient(<OrdersPage sourceId={null} />);

    expect((await screen.findByRole("alert")).textContent).toContain(
      "The server sent data this page does not understand.",
    );
  });

  it("has no axe violations", async () => {
    mockApi({ "GET /orders": { status: 200, body: { orders: pageOf(1, 3), next_cursor: "next" } } });
    const { container } = renderWithClient(<OrdersPage sourceId={3} />);
    await screen.findByRole("table", { name: "Orders" });

    expect(await axeViolations(container)).toEqual([]);
  });
});
