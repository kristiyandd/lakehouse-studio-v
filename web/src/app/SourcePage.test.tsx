import { fireEvent, screen, within } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { SourcesPage } from "../features/sources/SourcesPage";
import { makeImport, mockApi, renderWithClient } from "../test/api";
import { axeViolations } from "../test/axe";
import { SourcePage } from "./SourcePage";

const source = {
  id: 3,
  name: "Rila Outdoor",
  rules: { date_order: "dmy", decimal_mark: ",", encoding: "Windows-1251" },
  imports_count: 2,
  last_import_at: "2026-12-22T09:30:00Z",
};

describe("SourcesPage", () => {
  it("lists sources with their rules", async () => {
    mockApi({ "GET /sources": { status: 200, body: { sources: [source] } } });
    const { container } = renderWithClient(<SourcesPage />);

    const link = await screen.findByRole("link", { name: "Rila Outdoor" });
    expect(link.getAttribute("href")).toBe("/sources/3");
    expect(
      screen.getByText("Dates are day first; Decimal comma (12,50); Encoding Windows-1251"),
    ).toBeDefined();
    expect(screen.getByText("2 imports")).toBeDefined();
    expect(await axeViolations(container)).toEqual([]);
  });

  it("invites the first source when there are none", async () => {
    mockApi({ "GET /sources": { status: 200, body: { sources: [] } } });
    renderWithClient(<SourcesPage />);

    expect(await screen.findByText("No sources yet. Add the first shop above.")).toBeDefined();
  });

  it("creates a source and refreshes the list", async () => {
    let created = false;
    const calls = mockApi({
      "GET /sources": () => ({ status: 200, body: { sources: created ? [source] : [] } }),
      "POST /sources": () => {
        created = true;
        return { status: 201, body: source };
      },
    });
    renderWithClient(<SourcesPage />);
    await screen.findByText("No sources yet. Add the first shop above.");

    fireEvent.change(screen.getByLabelText("Shop name"), { target: { value: "  Rila Outdoor " } });
    fireEvent.click(screen.getByRole("button", { name: "Add source" }));

    expect(await screen.findByRole("link", { name: "Rila Outdoor" })).toBeDefined();
    const post = calls.find((call) => call.method === "POST");
    expect(post?.init?.body).toBe(JSON.stringify({ name: "Rila Outdoor" }));
    expect(screen.getByLabelText("Shop name")).toHaveProperty("value", "");
  });

  it("shows the field error of a refused name", async () => {
    mockApi({
      "GET /sources": { status: 200, body: { sources: [] } },
      "POST /sources": {
        status: 422,
        body: { error: "Invalid", details: { name: ["has already been taken"] } },
      },
    });
    renderWithClient(<SourcesPage />);

    fireEvent.change(screen.getByLabelText("Shop name"), { target: { value: "Rila" } });
    fireEvent.click(screen.getByRole("button", { name: "Add source" }));

    expect((await screen.findByRole("alert")).textContent).toBe("Name has already been taken");
    expect(screen.getByLabelText("Shop name").getAttribute("aria-invalid")).toBe("true");
  });
});

describe("SourcePage", () => {
  it("shows the source, its upload panel and its imports", async () => {
    mockApi({
      "GET /sources": { status: 200, body: { sources: [source] } },
      "GET /imports?source_id=3": {
        status: 200,
        body: { imports: [makeImport({ id: 9, status: "review" })], next_cursor: "older" },
      },
      "GET /imports?source_id=3&cursor=older": {
        status: 200,
        body: { imports: [makeImport({ id: 8, status: "done" })], next_cursor: null },
      },
    });
    const { container } = renderWithClient(<SourcePage sourceId={3} />);

    expect(await screen.findByRole("heading", { level: 1, name: "Rila Outdoor" })).toBeDefined();
    expect(screen.getByRole("region", { name: "Upload a file" })).toBeDefined();
    const imports = screen.getByRole("region", { name: "Imports" });
    expect(await within(imports).findByRole("link", { name: "#9" })).toBeDefined();
    expect(within(imports).getByText("Needs review")).toBeDefined();
    expect(await axeViolations(container)).toEqual([]);

    fireEvent.click(within(imports).getByRole("button", { name: "Load older imports" }));
    expect(await within(imports).findByRole("link", { name: "#8" })).toBeDefined();
  });

  it("says so when the source is not one of the user's, and offers no upload into it", async () => {
    const calls = mockApi({ "GET /sources": { status: 200, body: { sources: [] } } });
    renderWithClient(<SourcePage sourceId={99} />);

    expect(await screen.findByRole("heading", { level: 1, name: "Source not found" })).toBeDefined();
    expect(screen.queryByLabelText(/file/i)).toBeNull();
    expect(calls.map((call) => call.path)).toEqual(["/sources"]);
  });

  it("shows an empty import list", async () => {
    mockApi({
      "GET /sources": { status: 200, body: { sources: [{ ...source, rules: {} }] } },
      "GET /imports?source_id=3": { status: 200, body: { imports: [], next_cursor: null } },
    });
    renderWithClient(<SourcePage sourceId={3} />);

    expect(await screen.findByText("No imports yet. Upload a file above.")).toBeDefined();
    expect(screen.getByText("None yet. Settling a question on an import saves it here.")).toBeDefined();
  });
});
