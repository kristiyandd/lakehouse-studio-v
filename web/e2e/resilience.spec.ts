import { openNewSource, uploadFixture, expect, test } from "./support.ts";

test("an API outage on the import page shows a retry that recovers once the API is back", async ({
  page,
}, testInfo) => {
  test.slow();
  await openNewSource(page, testInfo);
  await uploadFixture(page);
  const url = page.url();

  await page.route("**/api/v1/imports/*", (route) => route.fulfill({ status: 503, body: "" }));
  await page.goto(url);
  const alert = page.getByRole("alert");
  await expect(alert).toContainText("The server is busy or being updated. Try again in a moment.", {
    timeout: 30_000,
  });

  await page.unroute("**/api/v1/imports/*");
  await alert.getByRole("button", { name: "Try again" }).click();
  await expect(page.getByRole("heading", { level: 1, name: /^Import #\d+/ })).toBeVisible();
});

test("an answer the client cannot read is shown as an error, not rendered half-way", async ({
  page,
}, testInfo) => {
  await openNewSource(page, testInfo);
  await uploadFixture(page);
  const url = page.url();

  await page.route("**/api/v1/imports/*", (route) =>
    route.fulfill({
      status: 200,
      contentType: "application/json",
      body: '{"id":"not-a-number","status":42}',
    }),
  );
  await page.goto(url);
  await expect(page.getByRole("alert")).toHaveText(
    "The server sent data this page does not understand. Reload the page; if it stays, report it.Try again",
    {
      timeout: 30_000,
    },
  );
  await expect(page.getByRole("button", { name: "Apply changes" })).toHaveCount(0);
});

test("a double click on apply sends one apply", async ({ page }, testInfo) => {
  await openNewSource(page, testInfo);
  await uploadFixture(page);
  await page.getByRole("radio", { name: "Day first (03/04 = 3 April)" }).check({ timeout: 30_000 });
  await page.getByRole("button", { name: "Save rule and inspect again" }).click();
  await expect(page.getByText("Inspected. Ready to apply.")).toBeVisible({ timeout: 30_000 });

  const applies: string[] = [];
  page.on("request", (request) => {
    if (request.method() === "POST" && request.url().endsWith("/apply")) applies.push(request.url());
  });
  await page.getByRole("button", { name: "Apply changes" }).dblclick();
  await expect(page.getByText("Applied.", { exact: true })).toBeVisible({ timeout: 30_000 });
  expect(applies).toHaveLength(1);
});
