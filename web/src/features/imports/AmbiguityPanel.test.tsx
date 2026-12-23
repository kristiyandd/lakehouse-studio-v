import { fireEvent, screen, waitFor } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { makeImport, mockApi, renderWithClient } from "../../test/api";
import { axeViolations } from "../../test/axe";
import { AmbiguityPanel } from "./AmbiguityPanel";

const unknownDates = makeImport({
  status: "review",
  dialect: {
    encoding: "UTF-8",
    encoding_guessed: false,
    col_sep: ";",
    decimal_mark: ",",
    date_order: "unknown",
  },
});

const guessedEncoding = makeImport({
  status: "ready",
  dialect: {
    encoding: "windows-1251",
    encoding_guessed: true,
    col_sep: ",",
    decimal_mark: ".",
    date_order: "dmy",
  },
});

const guessedDecimal = makeImport({
  status: "review",
  dialect: {
    encoding: "UTF-8",
    encoding_guessed: false,
    col_sep: ";",
    decimal_mark: ".",
    decimal_mark_guessed: true,
    date_order: "dmy",
  },
});

function jsonBody(init: RequestInit | undefined): unknown {
  return typeof init?.body === "string" ? JSON.parse(init.body) : null;
}

describe("AmbiguityPanel", () => {
  it("offers both readings of an unknown date order", () => {
    renderWithClient(<AmbiguityPanel record={unknownDates} />);

    expect(screen.getByRole("group", { name: "How are dates written in this source?" })).toBeDefined();
    expect(screen.getByRole("radio", { name: "Day first (03/04 = 3 April)" })).toBeDefined();
    expect(screen.getByRole("radio", { name: "Month first (03/04 = March 4)" })).toBeDefined();
    expect(screen.queryByRole("combobox")).toBeNull();
  });

  it("asks for a choice before it sends anything", () => {
    const calls = mockApi({});
    renderWithClient(<AmbiguityPanel record={unknownDates} />);

    fireEvent.click(screen.getByRole("button", { name: "Save rule and inspect again" }));

    expect(screen.getByRole("alert").textContent).toBe("Choose how dates in this source are written.");
    expect(calls).toHaveLength(0);
  });

  it("posts the chosen date order as JSON to /resolutions", async () => {
    const calls = mockApi({
      "POST /imports/7/resolutions": { status: 202, body: { ...unknownDates, status: "queued" } },
    });
    renderWithClient(<AmbiguityPanel record={unknownDates} />);

    fireEvent.click(screen.getByRole("radio", { name: "Day first (03/04 = 3 April)" }));
    fireEvent.click(screen.getByRole("button", { name: "Save rule and inspect again" }));

    await waitFor(() => {
      expect(calls.filter((call) => call.method === "POST")).toHaveLength(1);
    });
    const post = calls.find((call) => call.method === "POST");
    expect(jsonBody(post?.init)).toEqual({ date_order: "dmy" });
    expect(post?.init?.credentials).toBe("same-origin");
    expect(post?.init?.headers).toMatchObject({ "Content-Type": "application/json" });
  });

  it("preselects a guessed encoding and lets the user pick another", async () => {
    const calls = mockApi({ "POST /imports/7/resolutions": { status: 202, body: guessedEncoding } });
    renderWithClient(<AmbiguityPanel record={guessedEncoding} />);

    const select = screen.getByRole("combobox", { name: /Text encoding \(detected windows-1251/ });
    expect(select).toHaveProperty("value", "Windows-1251");
    expect(screen.queryByRole("radio")).toBeNull();

    fireEvent.change(select, { target: { value: "ISO-8859-2" } });
    fireEvent.click(screen.getByRole("button", { name: "Save rule and inspect again" }));

    await waitFor(() => {
      expect(jsonBody(calls[0]?.init)).toEqual({ encoding: "ISO-8859-2" });
    });
  });

  it("confirms the detected encoding together with the date order", async () => {
    const both = makeImport({
      status: "review",
      dialect: {
        encoding: "UTF-8",
        encoding_guessed: true,
        col_sep: ";",
        decimal_mark: ",",
        date_order: "unknown",
      },
    });
    const calls = mockApi({ "POST /imports/7/resolutions": { status: 202, body: both } });
    renderWithClient(<AmbiguityPanel record={both} />);

    fireEvent.click(screen.getByRole("radio", { name: "Month first (03/04 = March 4)" }));
    fireEvent.click(screen.getByRole("button", { name: "Save rule and inspect again" }));

    await waitFor(() => {
      expect(jsonBody(calls[0]?.init)).toEqual({ date_order: "mdy", encoding: "UTF-8" });
    });
  });

  it("asks for the decimal mark when the file gave no evidence and posts the choice", async () => {
    const calls = mockApi({
      "POST /imports/7/resolutions": { status: 202, body: { ...guessedDecimal, status: "queued" } },
    });
    renderWithClient(<AmbiguityPanel record={guessedDecimal} />);

    fireEvent.click(screen.getByRole("button", { name: "Save rule and inspect again" }));
    expect(screen.getByRole("alert").textContent).toBe("Choose the decimal mark of this source.");

    fireEvent.click(screen.getByRole("radio", { name: /^Comma/ }));
    fireEvent.click(screen.getByRole("button", { name: "Save rule and inspect again" }));
    await waitFor(() => {
      expect(calls.filter((call) => call.method === "POST")).toHaveLength(1);
    });
    expect(jsonBody(calls.find((call) => call.method === "POST")?.init)).toEqual({ decimal_mark: "," });
  });

  it("shows the API's reason when the resolution is refused", async () => {
    mockApi({
      "POST /imports/7/resolutions": { status: 422, body: { error: "This import is already applied." } },
    });
    renderWithClient(<AmbiguityPanel record={unknownDates} />);

    fireEvent.click(screen.getByRole("radio", { name: "Day first (03/04 = 3 April)" }));
    fireEvent.click(screen.getByRole("button", { name: "Save rule and inspect again" }));

    expect((await screen.findByRole("alert")).textContent).toBe("This import is already applied.");
  });

  it("has no axe violations", async () => {
    const { container } = renderWithClient(
      <AmbiguityPanel
        record={makeImport({
          status: "review",
          dialect: {
            encoding: "UTF-8",
            encoding_guessed: true,
            col_sep: ";",
            decimal_mark: ",",
            date_order: "unknown",
          },
        })}
      />,
    );

    expect(await axeViolations(container)).toEqual([]);
  });
});
