import { describe, expect, it } from "vitest";

import { mockApi } from "../test/api";
import { arrayOf, checked, num, ShapeError, str } from "./api/checked";
import { isImport, isSource } from "./api/guards";
import { afterEach, vi } from "vitest";

import {
  ApiError,
  errorMessage,
  fieldErrors,
  NetworkError,
  request,
  retryable,
  uploadTimeout,
  withQuery,
} from "./api/http";
import { formatAmount, formatBytes, formatCalendarDate, formatDateTime, plural } from "./format";
import { parseRoute, paths } from "./router/routes";

describe("retryable", () => {
  it("never retries a 4xx and retries anything else up to 3 times", () => {
    expect(retryable(0, new ApiError(401, "x"))).toBe(false);
    expect(retryable(0, new ApiError(422, "x"))).toBe(false);
    expect(retryable(0, new ApiError(503, "x"))).toBe(true);
    expect(retryable(2, new TypeError("network"))).toBe(true);
    expect(retryable(3, new TypeError("network"))).toBe(false);
  });

  it("does not retry data of the wrong shape, which no retry can fix", () => {
    expect(retryable(0, new ShapeError("the import"))).toBe(false);
    expect(errorMessage(new ShapeError("the import"))).toContain("Reload the page");
  });
});

describe("request failures", () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("says the server cannot be reached instead of the browser's own words", async () => {
    vi.spyOn(globalThis, "fetch").mockRejectedValue(new TypeError("Failed to fetch"));

    const error: unknown = await request("/sources").catch((caught: unknown) => caught);
    expect(error).toBeInstanceOf(NetworkError);
    expect(errorMessage(error)).toBe("Cannot reach the server. Check the connection, then try again.");
  });

  it("gives up on a request that runs past its deadline", async () => {
    vi.spyOn(AbortSignal, "timeout").mockReturnValue(
      AbortSignal.abort(new DOMException("late", "TimeoutError")),
    );
    vi.spyOn(globalThis, "fetch").mockRejectedValue(new DOMException("late", "TimeoutError"));

    await expect(request("/sources")).rejects.toThrow("The server did not answer in time. Try again.");
  });

  it("maps a connection that drops while the answer is read", async () => {
    const broken = new Response("{}", { status: 200 });
    vi.spyOn(broken, "text").mockRejectedValue(new TypeError("network error"));
    vi.spyOn(globalThis, "fetch").mockResolvedValue(broken);

    await expect(request("/sources")).rejects.toThrow("Cannot reach the server.");
  });

  it("gives an upload time to match its size on a slow link", () => {
    expect(uploadTimeout(0)).toBe(60_000);
    expect(uploadTimeout(50 * 1024 * 1024)).toBeGreaterThan(25 * 60_000);
  });

  it("passes on the caller's own cancel untouched", async () => {
    const cancel = new AbortController();
    cancel.abort();
    const reason = new DOMException("gone", "AbortError");
    vi.spyOn(globalThis, "fetch").mockRejectedValue(reason);

    await expect(request("/sources", { signal: cancel.signal })).rejects.toBe(reason);
  });

  it("explains a conflict and a server error without the raw status", async () => {
    mockApi({ "GET /a": { status: 409 }, "GET /b": { status: 500 } });

    await expect(request("/a")).rejects.toThrow("This changed in the meantime.");
    await expect(request("/b")).rejects.toThrow("The server hit an error. Try again in a moment.");
  });
});

describe("request", () => {
  it("sends JSON writes with the content type and the same-origin cookie", async () => {
    const calls = mockApi({ "POST /sources": { status: 201, body: { ok: true } } });

    await expect(request("/sources", { method: "POST", json: { name: "A" } })).resolves.toEqual({ ok: true });

    expect(calls[0]?.init).toMatchObject({
      method: "POST",
      credentials: "same-origin",
      headers: { "Content-Type": "application/json" },
      body: '{"name":"A"}',
    });
  });

  it("sends a JSON content type on a body-less DELETE and reads a 204 as null", async () => {
    const calls = mockApi({ "DELETE /session": { status: 204 } });

    await expect(request("/session", { method: "DELETE" })).resolves.toBeNull();
    expect(calls[0]?.init?.headers).toMatchObject({ "Content-Type": "application/json" });
  });

  it("turns an error body into an ApiError with its details", async () => {
    mockApi({
      "POST /sources": { status: 422, body: { error: "Invalid", details: { name: ["is blank"] } } },
    });

    const error: unknown = await request("/sources", { method: "POST", json: {} }).catch(
      (caught: unknown) => caught,
    );

    expect(error).toBeInstanceOf(ApiError);
    expect(errorMessage(error)).toBe("Invalid");
    expect(fieldErrors(error, "name")).toEqual(["is blank"]);
    expect(fieldErrors(error, "other")).toEqual([]);
    expect(fieldErrors(new Error("x"), "name")).toEqual([]);
  });

  it("falls back to a plain message when the body is not the error shape", async () => {
    mockApi({ "GET /a": { status: 429 }, "GET /b": { status: 418, body: "teapot" } });

    await expect(request("/a")).rejects.toThrow("Too many attempts. Wait a few minutes, then try again.");
    await expect(request("/b")).rejects.toThrow("Request failed (418).");
  });

  it("builds query strings without empty values", () => {
    expect(withQuery("/orders", { source_id: 3, cursor: undefined })).toBe("/orders?source_id=3");
    expect(withQuery("/orders", { source_id: null, cursor: "" })).toBe("/orders");
  });

  it("describes a thrown non-error", () => {
    expect(errorMessage("boom")).toBe("Something went wrong.");
  });
});

describe("checked", () => {
  it("passes a matching value and refuses another shape", () => {
    expect(
      checked({ id: 1, name: "A", rules: {}, imports_count: 0, last_import_at: null }, isSource, "s").name,
    ).toBe("A");
    expect(() => checked({ id: "1" }, isSource, "the source")).toThrow(ShapeError);
    expect(isImport(null)).toBe(false);
    expect(arrayOf(num)([1, 2])).toBe(true);
    expect(arrayOf(str)([1])).toBe(false);
    expect(num(Number.NaN)).toBe(false);
  });
});

describe("format", () => {
  it("formats dates in the domain zone and calendar dates without shifting", () => {
    expect(formatDateTime("2026-12-22T22:30:00Z")).toBe("23 Dec 2026, 00:30 EET");
    expect(formatDateTime("not a date")).toBe("not a date");
    expect(formatCalendarDate("2026-04-03")).toBe("3 Apr 2026");
    expect(formatCalendarDate("03/04")).toBe("03/04");
  });

  it("formats decimal strings as money without float arithmetic", () => {
    expect(formatAmount("1234.50", "BGN")).toBe("BGN\u00a01,234.50");
    expect(formatAmount("12,50", "EUR")).toBe("12,50 EUR");
    expect(formatAmount("1.00", "NOPE1")).toBe("1.00 NOPE1");
    expect(formatAmount("12.3456", "EUR")).toBe("€12.3456");
    expect(formatAmount("12.5", "EUR")).toBe("€12.50");
    expect(formatAmount("100.5000", "JPY")).toBe("JP¥100.5");
    expect(formatAmount("100", "JPY")).toBe("JP¥100");
  });

  it("formats sizes and counts", () => {
    expect(formatBytes(512)).toBe("512 B");
    expect(formatBytes(2048)).toBe("2.0 KB");
    expect(formatBytes(5 * 1024 * 1024)).toBe("5.0 MB");
    expect(plural(1, "import", "imports")).toBe("1 import");
    expect(plural(1200, "import", "imports")).toBe("1,200 imports");
  });
});

describe("routes", () => {
  it("parses every screen", () => {
    expect(parseRoute("/", "")).toEqual({ name: "sources" });
    expect(parseRoute("/sources", "")).toEqual({ name: "sources" });
    expect(parseRoute("/sources/12", "")).toEqual({ name: "source", id: 12 });
    expect(parseRoute("/imports/7", "")).toEqual({ name: "import", id: 7 });
    expect(parseRoute("/orders", "?source_id=3")).toEqual({ name: "orders", sourceId: 3 });
    expect(parseRoute("/orders", "?source_id=x")).toEqual({ name: "orders", sourceId: null });
    expect(parseRoute("/imports/0", "")).toEqual({ name: "notFound" });
    expect(parseRoute("/imports/7/rows", "")).toEqual({ name: "notFound" });
  });

  it("builds the paths it parses", () => {
    expect(paths.orders()).toBe("/orders");
    expect(paths.orders(3)).toBe("/orders?source_id=3");
    expect(paths.importDetail(7)).toBe("/imports/7");
  });
});
