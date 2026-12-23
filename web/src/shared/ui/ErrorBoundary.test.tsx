import { render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";

import { ErrorBoundary } from "./ErrorBoundary";

function Broken(): never {
  throw new Error("render failed");
}

describe("ErrorBoundary", () => {
  it("keeps the rest of the app and explains that one view failed", () => {
    vi.spyOn(console, "error").mockImplementation(() => undefined);
    render(
      <>
        <p>Navigation</p>
        <ErrorBoundary>
          <Broken />
        </ErrorBoundary>
      </>,
    );

    expect(screen.getByText("Navigation")).toBeDefined();
    expect(screen.getByRole("alert").textContent).toContain("This view could not be shown.");
  });

  it("renders its children when nothing fails", () => {
    render(
      <ErrorBoundary>
        <p>Fine</p>
      </ErrorBoundary>,
    );

    expect(screen.getByText("Fine")).toBeDefined();
  });
});
