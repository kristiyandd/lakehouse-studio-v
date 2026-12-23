import { describe, expect, it } from "vitest";

import { makeImport } from "../../test/api";
import {
  buildResolution,
  canResolve,
  defaultEncoding,
  describeDateOrder,
  describeDecimalMark,
  describeSeparator,
  hasInspection,
  pollInterval,
  statusText,
} from "./status";
import { checkFile } from "./upload";

describe("polling", () => {
  it("polls every 1.5 s only while the job runs", () => {
    expect(pollInterval("queued")).toBe(1500);
    expect(pollInterval("inspecting")).toBe(1500);
    expect(pollInterval("applying")).toBe(1500);
    expect(pollInterval("review")).toBe(false);
    expect(pollInterval("done")).toBe(false);
    expect(pollInterval(undefined)).toBe(false);
  });

  it("knows which statuses have an inspection to show", () => {
    expect(hasInspection("review")).toBe(true);
    expect(hasInspection("queued")).toBe(false);
    expect(hasInspection("duplicate")).toBe(false);
  });
});

describe("statusText", () => {
  it("describes every status", () => {
    expect(statusText(makeImport({ status: "inspecting" }))).toBe("Inspecting the file…");
    expect(statusText(makeImport({ status: "superseded" }))).toBe(
      "Applied earlier. A newer upload of the same file replaced it.",
    );
    expect(statusText(makeImport({ status: "failed", error: null }))).toBe(
      "Failed: the file could not be read.",
    );
    expect(statusText(makeImport({ status: "duplicate", duplicate_of: 3 }))).toBe(
      "This exact file was already imported as #3. Nothing new to apply.",
    );
    expect(statusText(makeImport({ status: "duplicate", duplicate_of: null }))).toBe(
      "This exact file was imported before. Nothing new to apply.",
    );
    expect(statusText(makeImport({ status: "done" }))).toBe("Applied.");
  });
});

describe("resolution", () => {
  it("is offered only for an inspected import with an open question", () => {
    const unknown = {
      encoding: "UTF-8",
      encoding_guessed: false,
      col_sep: ";",
      decimal_mark: ",",
      date_order: "unknown",
    } as const;
    expect(canResolve(makeImport({ status: "review", dialect: unknown }))).toBe(true);
    expect(canResolve(makeImport({ status: "done", dialect: unknown }))).toBe(false);
    expect(canResolve(makeImport({ status: "ready" }))).toBe(false);
    expect(canResolve(makeImport({ status: "review", dialect: null }))).toBe(false);
  });

  it("builds only the parts that were asked", () => {
    expect(
      buildResolution({ askDateOrder: true, dateOrder: "dmy", askEncoding: false, encoding: "UTF-8" }),
    ).toEqual({
      ok: true,
      request: { date_order: "dmy" },
    });
    expect(
      buildResolution({ askDateOrder: false, dateOrder: null, askEncoding: true, encoding: "Windows-1252" }),
    ).toEqual({
      ok: true,
      request: { encoding: "Windows-1252" },
    });
    expect(
      buildResolution({ askDateOrder: true, dateOrder: null, askEncoding: true, encoding: "UTF-8" }).ok,
    ).toBe(false);
    expect(
      buildResolution({ askDateOrder: false, dateOrder: null, askEncoding: false, encoding: "UTF-8" }),
    ).toEqual({
      ok: false,
      message: "There is nothing to settle.",
    });
  });

  it("matches the detected encoding case-insensitively and falls back to UTF-8", () => {
    expect(defaultEncoding("iso-8859-2")).toBe("ISO-8859-2");
    expect(defaultEncoding("KOI8-R")).toBe("UTF-8");
    expect(defaultEncoding(undefined)).toBe("UTF-8");
  });
});

describe("dialect wording", () => {
  it("names separators, decimal marks and date orders", () => {
    expect(describeSeparator("\t")).toBe("⇥ tab");
    expect(describeSeparator(",")).toBe(", comma");
    expect(describeSeparator("~")).toBe("~");
    expect(describeDecimalMark(".")).toBe("point, 12.50");
    expect(describeDateOrder("dmy")).toBe("day first");
    expect(describeDateOrder("mdy")).toBe("month first");
    expect(describeDateOrder("ymd")).toBe("year first");
  });
});

describe("checkFile", () => {
  it("accepts a csv and refuses an empty file", () => {
    expect(checkFile(new File(["a"], "Orders.CSV"))).toBeNull();
    expect(checkFile(new File([], "empty.csv"))).toBe("empty.csv is empty.");
  });
});
