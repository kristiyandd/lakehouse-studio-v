import { createEvent, fireEvent, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it } from "vitest";

import { makeImport, mockApi, renderWithClient } from "../../test/api";
import { axeViolations } from "../../test/axe";
import { MAX_UPLOAD_BYTES } from "./upload";
import { UploadPanel } from "./UploadPanel";

function csv(name = "orders.csv", content = "order_id;amount\n1;2,50\n"): File {
  return new File([content], name, { type: "text/csv" });
}

function chooseFile(file: File) {
  fireEvent.change(screen.getByLabelText("Choose a CSV file"), { target: { files: [file] } });
}

function dropFile(file: File) {
  const zone = screen.getByText("Drag an order export here, or").parentElement;
  if (zone === null) throw new Error("drop zone missing");
  const drop = createEvent.drop(zone);
  Object.defineProperty(drop, "dataTransfer", { value: { files: [file] } });
  fireEvent(zone, drop);
}

describe("UploadPanel", () => {
  beforeEach(() => {
    window.history.replaceState(null, "", "/sources/3");
  });

  it("refuses a file that is not a CSV before uploading", () => {
    const calls = mockApi({});
    renderWithClient(<UploadPanel sourceId={3} />);

    chooseFile(new File(["x"], "photo.png", { type: "image/png" }));

    expect(screen.getByRole("alert").textContent).toBe(
      "photo.png is not a CSV file. Choose a .csv, .tsv or .txt export.",
    );
    expect(calls).toHaveLength(0);
  });

  it("refuses a file over 50 MB before uploading", () => {
    const calls = mockApi({});
    renderWithClient(<UploadPanel sourceId={3} />);
    const big = csv("big.csv");
    Object.defineProperty(big, "size", { value: MAX_UPLOAD_BYTES + 1 });

    chooseFile(big);

    expect(screen.getByRole("alert").textContent).toBe("big.csv is over the 50 MB limit.");
    expect(calls).toHaveLength(0);
  });

  it("shows the uploading state, then opens the new import", async () => {
    let finish: () => void = () => undefined;
    mockApi({
      "POST /sources/3/imports": () =>
        new Promise((resolve) => {
          finish = () => {
            resolve({ status: 202, body: makeImport({ id: 42, status: "queued" }) });
          };
        }),
    });
    renderWithClient(<UploadPanel sourceId={3} />);

    chooseFile(csv());

    expect(screen.getByRole("status").textContent).toBe("Uploading orders.csv…");
    expect(screen.getByLabelText("Choose a CSV file")).toHaveProperty("disabled", true);
    await waitFor(() => {
      finish();
      expect(window.location.pathname).toBe("/imports/42");
    });
  });

  it("sends the file as multipart form data with the session cookie", async () => {
    const calls = mockApi({ "POST /sources/3/imports": { status: 202, body: makeImport({ id: 43 }) } });
    renderWithClient(<UploadPanel sourceId={3} />);

    chooseFile(csv());

    await waitFor(() => {
      expect(window.location.pathname).toBe("/imports/43");
    });
    const post = calls.find((call) => call.method === "POST");
    expect(post?.init?.body).toBeInstanceOf(FormData);
    expect(post?.init?.credentials).toBe("same-origin");
    expect(post?.init?.headers).not.toHaveProperty("Content-Type");
  });

  it("opens the earlier import page when the API says the file is a duplicate", async () => {
    mockApi({
      "POST /sources/3/imports": {
        status: 200,
        body: makeImport({ id: 44, status: "duplicate", duplicate_of: 12 }),
      },
    });
    renderWithClient(<UploadPanel sourceId={3} />);

    chooseFile(csv());

    await waitFor(() => {
      expect(window.location.pathname).toBe("/imports/44");
    });
  });

  it("explains a refused upload", async () => {
    mockApi({ "POST /sources/3/imports": { status: 415 } });
    renderWithClient(<UploadPanel sourceId={3} />);

    chooseFile(csv());

    expect((await screen.findByRole("alert")).textContent).toBe(
      "Upload failed. Only CSV or plain-text files can be imported.",
    );
  });

  it("marks the drop zone while a file is dragged over it and uploads a dropped file", async () => {
    const calls = mockApi({ "POST /sources/3/imports": { status: 202, body: makeImport({ id: 45 }) } });
    renderWithClient(<UploadPanel sourceId={3} />);
    const zone = screen.getByText("Drag an order export here, or").parentElement;
    if (zone === null) throw new Error("drop zone missing");

    fireEvent.dragOver(zone);
    expect(zone.dataset["state"]).toBe("dragging");
    expect(screen.getByRole("status").textContent).toBe("Drop the file to upload it.");
    fireEvent.dragLeave(zone);
    expect(zone.dataset["state"]).toBe("idle");

    dropFile(csv("dropped.csv"));

    await waitFor(() => {
      expect(calls.some((call) => call.method === "POST")).toBe(true);
    });
  });

  it("has no axe violations", async () => {
    const { container } = renderWithClient(<UploadPanel sourceId={3} />);

    expect(await axeViolations(container)).toEqual([]);
  });
});
