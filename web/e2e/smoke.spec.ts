import AxeBuilder from "@axe-core/playwright";
import { expect, test } from "./support.ts";

test.use({ storageState: { cookies: [], origins: [] } });

test("home page loads and has no accessibility violations", async ({ page }) => {
  await page.goto("/");

  await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
  const results = await new AxeBuilder({ page }).analyze();
  expect(results.violations).toEqual([]);
});
