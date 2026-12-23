export type Route =
  | { name: "sources" }
  | { name: "source"; id: number }
  | { name: "import"; id: number }
  | { name: "orders"; sourceId: number | null }
  | { name: "notFound" };

const ID = /^[1-9]\d*$/;

function parseId(value: string | undefined): number | null {
  return value !== undefined && ID.test(value) ? Number(value) : null;
}

export function parseRoute(pathname: string, search: string): Route {
  const parts = pathname.split("/").filter((part) => part !== "");
  const [head, second, ...rest] = parts;
  if (head === undefined || (head === "sources" && second === undefined)) return { name: "sources" };
  if (rest.length > 0) return { name: "notFound" };
  const id = parseId(second);
  if (head === "sources" && id !== null) return { name: "source", id };
  if (head === "imports" && id !== null) return { name: "import", id };
  if (head === "orders" && second === undefined) {
    return { name: "orders", sourceId: parseId(new URLSearchParams(search).get("source_id") ?? undefined) };
  }
  return { name: "notFound" };
}

export const paths = {
  sources: () => "/sources",
  source: (id: number) => `/sources/${String(id)}`,
  importDetail: (id: number) => `/imports/${String(id)}`,
  orders: (sourceId?: number) =>
    sourceId === undefined ? "/orders" : `/orders?source_id=${String(sourceId)}`,
};
