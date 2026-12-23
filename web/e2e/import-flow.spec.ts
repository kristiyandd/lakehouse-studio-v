import {
  createSourceAndOpen,
  expectNoA11yViolations,
  openSources,
  uniqueShopName,
  uploadFixture,
  expect,
  test,
} from "./support.ts";

test("sign in, create a source, upload, settle the date order, apply and see the orders", async ({
  page,
}, testInfo) => {
  const shop = uniqueShopName(testInfo);
  await openSources(page);
  await expectNoA11yViolations(page);
  await createSourceAndOpen(page, shop);
  await expectNoA11yViolations(page);

  await uploadFixture(page);

  const status = page.getByRole("status").filter({ hasText: "Inspected" });
  await expect(status).toHaveText("Inspected. Some values have two readings; settle them before applying.", {
    timeout: 30_000,
  });
  const dialect = page.getByRole("region", { name: "How the file is written" });
  await expect(dialect.getByText("; semicolon")).toBeVisible();
  await expect(dialect.getByText("comma, 12,50")).toBeVisible();
  await expect(dialect.getByText("unknown, two readings")).toBeVisible();

  const problems = page.getByRole("region", { name: "Problems found" });
  await expect(problems.getByText("Not a valid email address.")).toBeVisible();
  await expect(problems.getByText("The same order id appears earlier in this file.")).toBeVisible();
  await expect(page.getByRole("button", { name: "Apply changes" })).toHaveCount(0);
  await expectNoA11yViolations(page);

  await page.getByRole("radio", { name: "Day first (03/04 = 3 April)" }).check();
  await page.getByRole("button", { name: "Save rule and inspect again" }).click();

  await expect(page.getByText("Inspected. Ready to apply.")).toBeVisible({ timeout: 30_000 });
  await expect(
    page.getByRole("region", { name: "How the file is written" }).getByText("day first"),
  ).toBeVisible();
  const rows = page.getByRole("region", { name: "Rows" });
  await expect(rows.getByRole("term")).toHaveText([
    "Rows read",
    "Accepted",
    "Rejected",
    "Two readings",
    "Warnings",
  ]);
  await expect(rows.getByRole("definition").nth(0)).toHaveText("5");
  await expect(rows.getByRole("definition").nth(1)).toHaveText("3");
  await expect(rows.getByRole("definition").nth(2)).toHaveText("2");
  const rejected = page.getByRole("table", { name: "Rows that were refused, with the reason" });
  await expect(rejected.getByRole("rowheader")).toHaveText(["4", "5"]);
  const diff = page.getByRole("region", { name: "What applying will change" });
  await expect(diff.getByRole("term")).toHaveText(["To create", "To update", "Unchanged"]);
  await expect(diff.getByRole("definition")).toHaveText(["3", "0", "0"]);

  await diff.getByRole("button", { name: "Apply changes" }).click();
  await expect(page.getByText("Applied.", { exact: true })).toBeVisible({ timeout: 30_000 });
  const changed = page.getByRole("region", { name: "What changed" });
  await expect(changed.getByRole("term")).toHaveText(["Created", "Updated", "Unchanged"]);
  await expect(changed.getByRole("definition")).toHaveText(["3", "0", "0"]);
  await expectNoA11yViolations(page);

  await changed.getByRole("link", { name: "See the orders" }).click();
  const orders = page.getByRole("table", { name: "Orders" });
  await expect(orders.getByRole("row")).toHaveCount(4);
  const first = orders.getByRole("row").filter({ hasText: "E2E-1001" });
  await expect(first.getByRole("cell").nth(1)).toHaveText("3 Apr 2026");
  await expect(first.getByRole("cell").nth(3)).toHaveText(/\*\*\*@/);
  await expect(orders.getByText("buyer.one@example.test")).toHaveCount(0);
  await expectNoA11yViolations(page);

  await page.setViewportSize({ width: 390, height: 844 });
  const [pageWidth, shown, content] = await page.evaluate<[number, number, number]>(
    `(() => {
      const table = document.querySelector('[role="table"][aria-label="Orders"]');
      return [document.documentElement.scrollWidth, table.clientWidth, table.scrollWidth];
    })()`,
  );
  expect(pageWidth).toBeLessThanOrEqual(390);
  expect(content).toBeGreaterThan(shown);
  await page.setViewportSize({ width: 1280, height: 720 });

  await page.getByRole("link", { name: "Back to the source" }).click();
  await expect(page.getByText("Dates are day first")).toBeVisible();
});
