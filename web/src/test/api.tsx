import { QueryClientProvider } from "@tanstack/react-query";
import { render } from "@testing-library/react";
import type { ReactElement } from "react";
import { vi } from "vitest";

import { createQueryClient } from "../app/queryClient";
import type { Import, Order } from "../shared/api/types";

interface ReplyData {
  status: number;
  body?: unknown;
}

type Reply = ReplyData | ((init: RequestInit | undefined, url: URL) => ReplyData | Promise<ReplyData>);

export interface RecordedCall {
  method: string;
  path: string;
  init: RequestInit | undefined;
}

function urlOf(input: RequestInfo | URL): URL {
  const raw = input instanceof Request ? input.url : input.toString();
  return new URL(raw, "http://localhost");
}

function toResponse(reply: ReplyData): Response {
  const text = reply.body === undefined ? "" : JSON.stringify(reply.body);
  return new Response(reply.status === 204 ? null : text, { status: reply.status });
}

export function mockApi(routes: Record<string, Reply>): RecordedCall[] {
  const calls: RecordedCall[] = [];
  vi.spyOn(globalThis, "fetch").mockImplementation((input, init) => {
    const url = urlOf(input);
    const method = init?.method ?? "GET";
    const path = url.pathname.replace(/^\/api\/v1/, "");
    calls.push({ method, path: `${path}${url.search}`, init });
    const route = routes[`${method} ${path}${url.search}`] ?? routes[`${method} ${path}`];
    if (route === undefined)
      return Promise.resolve(toResponse({ status: 404, body: { error: "Not found." } }));
    const reply = typeof route === "function" ? route(init, url) : route;
    return Promise.resolve(reply).then(toResponse);
  });
  return calls;
}

export function renderWithClient(ui: ReactElement) {
  const client = createQueryClient();
  client.setDefaultOptions({ queries: { retry: false, staleTime: Infinity }, mutations: { retry: false } });
  return { client, ...render(<QueryClientProvider client={client}>{ui}</QueryClientProvider>) };
}

export function makeImport(overrides: Partial<Import> = {}): Import {
  return {
    id: 7,
    source_id: 3,
    filename: "orders-march.csv",
    byte_size: 2048,
    checksum: "abc123",
    status: "ready",
    duplicate_of: null,
    dialect: {
      encoding: "UTF-8",
      encoding_guessed: false,
      col_sep: ";",
      decimal_mark: ",",
      date_order: "dmy",
    },
    counts: {
      rows: 10,
      accepted: 8,
      rejected: 2,
      ambiguous: 0,
      warnings: 1,
      to_create: 6,
      to_update: 1,
      unchanged: 1,
      created: 0,
      updated: 0,
    },
    file_issues: [],
    reconciliation: null,
    error: null,
    created_at: "2026-12-22T09:30:00Z",
    finished_at: null,
    ...overrides,
  };
}

export function makeOrder(id: number): Order {
  return {
    id,
    external_id: `ORD-${String(1000 + id)}`,
    ordered_on: "2026-04-03",
    amount: "1234.50",
    currency: "EUR",
    customer: { email: "a***@shop.example", name: "I*** P***" },
    source_id: 3,
    import_id: 7,
    line: id + 1,
    updated_at: "2026-12-22T09:30:00Z",
  };
}
