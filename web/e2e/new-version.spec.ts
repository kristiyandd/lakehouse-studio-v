import { expectNoA11yViolations, openNewSource, sample, uploadFixture, expect, test } from "./support.ts";

test("a Windows-1251 export: confirm the encoding once, apply, then a new version shows only its diff", async ({
  page,
}, testInfo) => {
  test.slow();
  await openNewSource(page, testInfo);
  await uploadFixture(page, sample("sofia-shop.csv"));

  await expect(
    page.getByText("Inspected. Some values have two readings; settle them before applying."),
  ).toBeVisible({
    timeout: 30_000,
  });
  await page.getByLabel(/Text encoding/).selectOption("Windows-1251");
  await page.getByRole("button", { name: "Save rule and inspect again" }).click();
  await expect(page.getByText("Inspected. Ready to apply.")).toBeVisible({ timeout: 30_000 });

  const rows = page.getByRole("region", { name: "Rows" });
  await expect(rows.getByRole("definition").nth(1)).toHaveText("6");
  await expect(rows.getByRole("definition").nth(2)).toHaveText("6");
  await page.getByRole("button", { name: "Apply changes" }).click();
  const changed = page.getByRole("region", { name: "What changed" });
  await expect(changed.getByRole("definition")).toHaveText(["6", "0", "0"], { timeout: 30_000 });

  await page.getByRole("link", { name: "Source imports" }).click();
  await uploadFixture(page, sample("sofia-shop-v2.csv"));
  await expect(page.getByText("Inspected. Ready to apply.")).toBeVisible({ timeout: 30_000 });
  await expect(page.getByLabel(/Text encoding/)).toHaveCount(0);
  const diff = page.getByRole("region", { name: "What applying will change" });
  await expect(diff.getByRole("definition")).toHaveText(["1", "1", "5"]);
  await expectNoA11yViolations(page);

  await diff.getByRole("button", { name: "Apply changes" }).click();
  await expect(changed.getByRole("definition")).toHaveText(["1", "1", "5"], { timeout: 30_000 });
  await expect(page.getByRole("alert")).toHaveCount(0);

  await changed.getByRole("link", { name: "See the orders" }).click();
  const orders = page.getByRole("table", { name: "Orders" });
  await expect(orders.getByRole("row").filter({ hasText: "S-1001" })).toContainText("1,299.00");
  await expect(orders.getByText("ivan.petrov@example.test")).toHaveCount(0);
  await expect(orders.getByText("Иван Петров")).toHaveCount(0);
});
