import { fireEvent, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it } from "vitest";

import { mockApi, renderWithClient } from "../test/api";
import { axeViolations } from "../test/axe";
import { App } from "./App";

const user = { id: 1, email: "demo@example.com" };
const source = { id: 3, name: "Rila Outdoor", rules: {}, imports_count: 0, last_import_at: null };

function signIn(password = "demo-password-1") {
  fireEvent.change(screen.getByLabelText("Email"), { target: { value: "demo@example.com" } });
  fireEvent.change(screen.getByLabelText("Password"), { target: { value: password } });
  fireEvent.click(screen.getByRole("button", { name: "Sign in" }));
}

describe("App", () => {
  beforeEach(() => {
    window.history.replaceState(null, "", "/");
  });

  it("shows the sign-in form when there is no session", async () => {
    mockApi({ "GET /session": { status: 401, body: { error: "Not signed in." } } });
    const { container } = renderWithClient(<App />);

    expect(await screen.findByRole("heading", { level: 1, name: "CSV Triage" })).toBeDefined();
    expect(await axeViolations(container)).toEqual([]);
  });

  it("returns to the sign-in form when any request answers 401", async () => {
    mockApi({
      "GET /session": { status: 200, body: { user } },
      "GET /sources": { status: 401, body: { error: "Your session has ended." } },
    });
    renderWithClient(<App />);

    expect(await screen.findByRole("button", { name: "Sign in" })).toBeDefined();
    expect(screen.queryByRole("navigation", { name: "Main" })).toBeNull();
  });

  it("shows why a sign-in was refused", async () => {
    mockApi({
      "GET /session": { status: 401 },
      "POST /session": { status: 401, body: { error: "Email or password is wrong." } },
    });
    renderWithClient(<App />);
    await screen.findByLabelText("Email");

    signIn("wrong");

    expect((await screen.findByRole("alert")).textContent).toBe("Email or password is wrong.");
  });

  it("signs in and loads the sources", async () => {
    let signedIn = false;
    const calls = mockApi({
      "GET /session": () => (signedIn ? { status: 200, body: { user } } : { status: 401 }),
      "POST /session": () => {
        signedIn = true;
        return { status: 201, body: { user } };
      },
      "GET /sources": () =>
        signedIn
          ? { status: 200, body: { sources: [source] } }
          : { status: 401, body: { error: "Sign in." } },
    });
    const { container } = renderWithClient(<App />);
    await screen.findByLabelText("Email");

    signIn();

    expect(await screen.findByRole("link", { name: "Rila Outdoor" })).toBeDefined();
    expect(screen.getByText("demo@example.com")).toBeDefined();
    const post = calls.find((call) => call.method === "POST");
    expect(post?.init?.headers).toMatchObject({ "Content-Type": "application/json" });
    expect(post?.init?.credentials).toBe("same-origin");
    expect(await axeViolations(container)).toEqual([]);
  });

  it("signs out back to the sign-in form", async () => {
    const calls = mockApi({
      "GET /session": { status: 200, body: { user } },
      "GET /sources": { status: 200, body: { sources: [] } },
      "DELETE /session": { status: 204 },
    });
    renderWithClient(<App />);

    fireEvent.click(await screen.findByRole("button", { name: "Sign out" }));

    expect(await screen.findByRole("button", { name: "Sign in" })).toBeDefined();
    expect(calls.some((call) => call.method === "DELETE")).toBe(true);
  });

  it("navigates between screens without a page load", async () => {
    mockApi({
      "GET /session": { status: 200, body: { user } },
      "GET /sources": { status: 200, body: { sources: [] } },
      "GET /orders": { status: 200, body: { orders: [], next_cursor: null } },
    });
    renderWithClient(<App />);

    fireEvent.click(await screen.findByRole("link", { name: "Orders" }));

    expect(await screen.findByRole("heading", { level: 1, name: "Orders" })).toBeDefined();
    expect(window.location.pathname).toBe("/orders");
    expect(screen.getByRole("link", { name: "Orders" }).getAttribute("aria-current")).toBe("page");
    expect(document.title).toBe("Orders · CSV Triage");
    expect(document.activeElement).toBe(screen.getByRole("main"));
  });

  it("stays signed in and says why when signing out cannot reach the server", async () => {
    mockApi({
      "GET /session": { status: 200, body: { user } },
      "GET /sources": { status: 200, body: { sources: [] } },
      "DELETE /session": { status: 503 },
    });
    renderWithClient(<App />);

    fireEvent.click(await screen.findByRole("button", { name: "Sign out" }));

    expect((await screen.findByRole("alert")).textContent).toContain("The server is busy");
    expect(screen.getByRole("navigation", { name: "Main" })).toBeDefined();
  });

  it("shows a not-found page for an unknown path", async () => {
    window.history.replaceState(null, "", "/nowhere/at/all");
    mockApi({ "GET /session": { status: 200, body: { user } } });
    renderWithClient(<App />);

    expect(await screen.findByRole("heading", { level: 1, name: "Page not found" })).toBeDefined();
  });

  it("offers a retry when the session check fails", async () => {
    let attempts = 0;
    mockApi({
      "GET /session": () => {
        attempts += 1;
        return attempts === 1 ? { status: 500 } : { status: 401 };
      },
    });
    renderWithClient(<App />);

    fireEvent.click(await screen.findByRole("button", { name: "Try again" }));

    await waitFor(() => {
      expect(screen.getByRole("button", { name: "Sign in" })).toBeDefined();
    });
  });
});
