import { fireEvent, screen, waitFor, within } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { makeImport, mockApi, renderWithClient } from "../../test/api";
import { axeViolations } from "../../test/axe";
import type { Import } from "../../shared/api/types";
import { ImportDetail } from "./ImportDetail";

const groups = [
  {
    code: "invalid_email",
    field: "customer_email",
    severity: "error",
    hint: "The email has no @.",
    count: 25,
    lines: [4, 9],
    values: [null],
  },
  {
    code: "ambiguous_date",
    field: "ordered_on",
    severity: "ambiguity",
    hint: "03/04/2026 reads as 3 April or March 4.",
    count: 3,
    lines: [2, 3, 5],
    values: ["03/04/2026", ""],
  },
];

const rejected = {
  rows: [
    {
      line: 4,
      status: "rejected",
      change: null,
      issues: [
        {
          line: 4,
          field: "customer_email",
          severity: "error",
          code: "invalid_email",
          value: null,
          hint: "The email has no @.",
        },
      ],
    },
  ],
  next_cursor: null,
};

function inspectedRoutes(record = makeImport()) {
  return {
    "GET /imports/7": { status: 200, body: record },
    "GET /imports/7/issues": { status: 200, body: { groups } },
    "GET /imports/7/rows?status=rejected": { status: 200, body: rejected },
  };
}

describe("ImportDetail", () => {
  it("polls while queued and announces each status in a live region", async () => {
    let polls = 0;
    mockApi({
      "GET /imports/7": () => {
        polls += 1;
        return { status: 200, body: makeImport({ status: polls === 1 ? "queued" : "ready" }) };
      },
      "GET /imports/7/issues": { status: 200, body: { groups: [] } },
      "GET /imports/7/rows?status=rejected": { status: 200, body: { rows: [], next_cursor: null } },
    });
    renderWithClient(<ImportDetail importId={7} />);

    const status = await screen.findByText("Queued. Inspection starts shortly.");
    expect(status.getAttribute("role")).toBe("status");
    expect(status.getAttribute("aria-live")).toBe("polite");
    await screen.findByText("Inspected. Ready to apply.", {}, { timeout: 4000 });
  });

  it("shows the dialect with the guessed parts marked", async () => {
    mockApi(
      inspectedRoutes(
        makeImport({
          status: "review",
          dialect: {
            encoding: "Windows-1251",
            encoding_guessed: true,
            col_sep: ";",
            decimal_mark: ",",
            date_order: "unknown",
          },
        }),
      ),
    );
    renderWithClient(<ImportDetail importId={7} />);

    const dialect = await screen.findByRole("region", { name: "How the file is written" });
    expect(within(dialect).getAllByText("guessed, please confirm")).toHaveLength(2);
    expect(within(dialect).getByText("; semicolon")).toBeDefined();
    expect(within(dialect).getByText("comma, 12,50")).toBeDefined();
    expect(screen.getByRole("region", { name: "Settle for this source" })).toBeDefined();
    expect(screen.getByText("Settle the open questions above before applying.")).toBeDefined();
  });

  it("lists issue groups with counts, lines and hidden personal values", async () => {
    mockApi(inspectedRoutes());
    const { container } = renderWithClient(<ImportDetail importId={7} />);

    const issues = await screen.findByRole("region", { name: "Problems found" });
    await within(issues).findByText("25 rows");
    expect(within(issues).getAllByRole("heading", { level: 3 })[0]?.textContent).toBe(
      "customer_email Invalid email",
    );
    expect(within(issues).getByText("Lines 4, 9 and more")).toBeDefined();
    expect(within(issues).getByRole("list", { name: "Sample values of customer_email" }).textContent).toBe(
      "hidden",
    );
    expect(within(issues).getByRole("list", { name: "Sample values of ordered_on" }).textContent).toBe(
      "03/04/2026(empty)",
    );
    const rejectedRows = await screen.findByRole("table", {
      name: "Rows that were refused, with the reason",
    });
    expect(within(rejectedRows).getByRole("rowheader").textContent).toBe("4");
    expect(await axeViolations(container)).toEqual([]);
  });

  it("shows the diff and applies a ready import", async () => {
    const calls = mockApi({
      ...inspectedRoutes(),
      "POST /imports/7/apply": { status: 202, body: makeImport({ status: "applying" }) },
    });
    renderWithClient(<ImportDetail importId={7} />);

    const diff = await screen.findByRole("region", { name: "What applying will change" });
    expect(within(diff).getByText("To create").nextElementSibling?.textContent).toBe("6");
    expect(within(diff).getByText("To update").nextElementSibling?.textContent).toBe("1");
    fireEvent.click(within(diff).getByRole("button", { name: "Apply changes" }));

    await screen.findByText("Applying changes…");
    expect(calls.find((call) => call.method === "POST")?.path).toBe("/imports/7/apply");
  });

  it("reports what changed once applied", async () => {
    mockApi(
      inspectedRoutes(
        makeImport({ status: "done", counts: { ...makeImport().counts, created: 6, updated: 1 } }),
      ),
    );
    renderWithClient(<ImportDetail importId={7} />);

    const diff = await screen.findByRole("region", { name: "What changed" });
    expect(within(diff).getByText("Created").nextElementSibling?.textContent).toBe("6");
    expect(within(diff).getByRole("link", { name: "See the orders" }).getAttribute("href")).toBe(
      "/orders?source_id=3",
    );
  });

  it("raises an alert when the stored orders do not match the applied file", async () => {
    mockApi(
      inspectedRoutes(
        makeImport({
          status: "done",
          reconciliation: { ok: false, problems: ["1 accepted rows have no order"] },
        }),
      ),
    );
    renderWithClient(<ImportDetail importId={7} />);

    const alert = await screen.findByRole("alert");
    expect(alert.textContent).toContain("1 accepted rows have no order");
  });

  it("says a duplicate upload was already imported", async () => {
    mockApi({
      "GET /imports/7": { status: 200, body: makeImport({ status: "duplicate", duplicate_of: 5 }) },
    });
    renderWithClient(<ImportDetail importId={7} />);

    const notice = await screen.findByRole("region", { name: "Nothing to apply" });
    expect(notice.textContent).toContain("Already imported as #5");
    expect(within(notice).getByRole("link", { name: "#5" }).getAttribute("href")).toBe("/imports/5");
    expect(screen.queryByRole("button", { name: "Apply changes" })).toBeNull();
  });

  it("shows why a failed import stopped", async () => {
    mockApi({
      "GET /imports/7": { status: 200, body: makeImport({ status: "failed", error: "No header row." }) },
    });
    renderWithClient(<ImportDetail importId={7} />);

    expect(await screen.findByText("Failed: No header row.")).toBeDefined();
  });

  it("shows file issues and the error of a missing import", async () => {
    mockApi(
      inspectedRoutes(
        makeImport({
          file_issues: [
            {
              line: 0,
              field: "file",
              severity: "warning",
              code: "bom",
              value: null,
              hint: "The file starts with a byte-order mark.",
            },
          ],
        }),
      ),
    );
    renderWithClient(<ImportDetail importId={7} />);

    expect(await screen.findByText("The file starts with a byte-order mark.")).toBeDefined();
  });

  it("offers a retry when the server fails and recovers with it", async () => {
    let calls = 0;
    mockApi({
      "GET /imports/7": () => {
        calls += 1;
        return calls === 1 ? { status: 503 } : { status: 200, body: makeImport() };
      },
    });
    renderWithClient(<ImportDetail importId={7} />);

    expect((await screen.findByRole("alert")).textContent).toContain("The server is busy");
    fireEvent.click(screen.getByRole("button", { name: "Try again" }));
    await screen.findByText("Inspected. Ready to apply.");
  });

  it("does not offer a pointless retry for a missing import", async () => {
    mockApi({});
    renderWithClient(<ImportDetail importId={7} />);

    expect((await screen.findByRole("alert")).textContent).toContain("Not found.");
    expect(screen.queryByRole("button", { name: "Try again" })).toBeNull();
  });

  it("reloads the import when applying finds it changed elsewhere", async () => {
    let reads = 0;
    mockApi({
      ...inspectedRoutes(),
      "GET /imports/7": () => {
        reads += 1;
        return { status: 200, body: makeImport({ status: reads === 1 ? "ready" : "queued" }) };
      },
      "POST /imports/7/apply": { status: 409, body: { error: "The import is not ready to apply" } },
    });
    renderWithClient(<ImportDetail importId={7} />);

    const diff = await screen.findByRole("region", { name: "What applying will change" });
    fireEvent.click(within(diff).getByRole("button", { name: "Apply changes" }));

    await screen.findByText("Queued. Inspection starts shortly.");
    expect(reads).toBeGreaterThanOrEqual(2);
    expect(screen.getByRole("alert").textContent).toBe("The import is not ready to apply");
  });

  it("keeps the server's answer when settling a question finds the import already moved on", async () => {
    let reads = 0;
    const open = makeImport({
      status: "review",
      dialect: {
        encoding: "UTF-8",
        encoding_guessed: false,
        col_sep: ";",
        decimal_mark: ",",
        date_order: "unknown",
      },
    });
    mockApi({
      ...inspectedRoutes(),
      "GET /imports/7": () => {
        reads += 1;
        return { status: 200, body: reads === 1 ? open : makeImport({ status: "applying" }) };
      },
      "POST /imports/7/resolutions": {
        status: 409,
        body: { error: "The import is no longer waiting for an answer" },
      },
    });
    renderWithClient(<ImportDetail importId={7} />);

    fireEvent.click(await screen.findByRole("radio", { name: "Day first (03/04 = 3 April)" }));
    fireEvent.click(screen.getByRole("button", { name: "Save rule and inspect again" }));

    await screen.findByText("Applying changes…");
    expect(screen.getByRole("alert").textContent).toBe("The import is no longer waiting for an answer");
  });

  it("fetches the problems again once an inspection reads the file differently", async () => {
    let reads = 0;
    const calls = mockApi({
      ...inspectedRoutes(),
      "GET /imports/7": () => {
        reads += 1;
        const dialect = { ...makeImport().dialect, encoding: reads === 1 ? "UTF-8" : "Windows-1251" };
        return { status: 200, body: makeImport({ status: "review", dialect: dialect as Import["dialect"] }) };
      },
    });
    const { client } = renderWithClient(<ImportDetail importId={7} />);
    await screen.findByText("25 rows");

    await client.refetchQueries({ queryKey: ["imports", "detail", 7] });

    await waitFor(() => {
      expect(calls.filter((call) => call.path === "/imports/7/issues")).toHaveLength(2);
    });
  });

  it("marks a guessed decimal mark as a guess", async () => {
    const dialect = {
      encoding: "UTF-8",
      encoding_guessed: false,
      col_sep: ";",
      decimal_mark: "," as const,
      decimal_mark_guessed: true,
      date_order: "dmy" as const,
    };
    mockApi(inspectedRoutes(makeImport({ status: "review", dialect })));
    renderWithClient(<ImportDetail importId={7} />);

    const strip = await screen.findByRole("region", { name: "How the file is written" });
    const decimal = within(strip).getByText("Decimal mark").parentElement;
    expect(decimal?.getAttribute("data-guessed")).toBe("true");
  });
});
