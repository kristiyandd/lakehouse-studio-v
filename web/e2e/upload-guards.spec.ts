import { expectNoA11yViolations, fixture, openNewSource, uploadFixture, expect, test } from "./support.ts";

const CSV = "external_id,ordered_at,customer_email,customer_name,amount,currency\n";

test("files the browser can refuse never reach the server", async ({ page }, testInfo) => {
  await openNewSource(page, testInfo);
  const uploads: string[] = [];
  page.on("request", (request) => {
    if (request.method() === "POST" && request.url().includes("/imports")) uploads.push(request.url());
  });
  const input = page.getByLabel("Choose a CSV file");

  await input.setInputFiles({
    name: "orders.xlsx",
    mimeType: "application/octet-stream",
    buffer: Buffer.from("PK"),
  });
  await expect(page.getByRole("alert")).toHaveText(
    "orders.xlsx is not a CSV file. Choose a .csv, .tsv or .txt export.",
  );

  await input.setInputFiles({ name: "empty.csv", mimeType: "text/csv", buffer: Buffer.alloc(0) });
  await expect(page.getByRole("alert")).toHaveText("empty.csv is empty.");

  expect(uploads).toEqual([]);
  await expectNoA11yViolations(page);
});

test("a file with a header and no rows fails with the reason, not as an empty success", async ({
  page,
}, testInfo) => {
  await openNewSource(page, testInfo);
  await uploadFixture(page, fixture("header-only.csv"));

  await expect(page.getByText("Failed: The file has a header but no data rows.")).toBeVisible({
    timeout: 30_000,
  });
  await expect(page.getByRole("button", { name: "Apply changes" })).toHaveCount(0);
});

test("broken CSV quoting fails at the line where it breaks", async ({ page }, testInfo) => {
  await openNewSource(page, testInfo);
  await uploadFixture(page, fixture("broken-quote.csv"));

  await expect(page.getByText(/Failed: The file breaks CSV quoting at line \d+/)).toBeVisible({
    timeout: 30_000,
  });
  await expect(page.getByRole("button", { name: "Apply changes" })).toHaveCount(0);
  await expectNoA11yViolations(page);
});

test("a server error during upload is shown and the next try works", async ({ page }, testInfo) => {
  await openNewSource(page, testInfo);
  await page.route("**/api/v1/sources/*/imports", (route) =>
    route.request().method() === "POST"
      ? route.fulfill({ status: 500, contentType: "text/html", body: "<h1>oops</h1>" })
      : route.fallback(),
  );
  const file = {
    name: "one.csv",
    mimeType: "text/csv",
    buffer: Buffer.from(`${CSV}R-1,2026-01-02,a@example.test,Ann,1.00,EUR\n`),
  };

  await page.getByLabel("Choose a CSV file").setInputFiles(file);
  await expect(page.getByRole("alert")).toHaveText(
    "Upload failed. The server hit an error. Try again in a moment.",
  );

  await page.unroute("**/api/v1/sources/*/imports");
  await page.getByLabel("Choose a CSV file").setInputFiles(file);
  await expect(page).toHaveURL(/\/imports\/\d+$/);
});

test("the server's 50 MB limit is explained when the browser check is bypassed", async ({
  page,
}, testInfo) => {
  await openNewSource(page, testInfo);
  await page.route("**/api/v1/sources/*/imports", (route) =>
    route.fulfill({ status: 413, contentType: "application/json", body: "{}" }),
  );
  await page
    .getByLabel("Choose a CSV file")
    .setInputFiles({ name: "big.csv", mimeType: "text/csv", buffer: Buffer.from(CSV) });
  await expect(page.getByRole("alert")).toHaveText("Upload failed. The file is over the 50 MB limit.");
});
