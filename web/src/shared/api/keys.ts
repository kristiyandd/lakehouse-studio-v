import type { RowStatus } from "./types";

export const queryKeys = {
  session: ["session"] as const,
  sources: ["sources"] as const,
  imports: (sourceId: number) => ["imports", "list", sourceId] as const,
  importDetail: (id: number) => ["imports", "detail", id] as const,
  issues: (id: number) => ["imports", "issues", id] as const,
  rows: (id: number, status: RowStatus) => ["imports", "rows", id, status] as const,
  importActions: (id: number) => ["imports", "action", id] as const,
  importAction: (id: number, action: "resolutions" | "apply") => ["imports", "action", id, action] as const,
  orders: (sourceId: number | null) => ["orders", sourceId] as const,
  ordersAll: ["orders"] as const,
};
