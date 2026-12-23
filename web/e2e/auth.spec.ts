import { expectNoA11yViolations, openSources, signIn, workerEmail, expect, test } from "./support.ts";

test.describe("without a stored session", () => {
  test.use({ storageState: { cookies: [], origins: [] } });

  test("a wrong password is refused and shows nothing from the account", async ({ page }) => {
    await page.goto("/");
    await page.getByLabel("Email").fill("demo@example.com");
    await page.getByLabel("Password").fill("not-the-password");
    await page.getByRole("button", { name: "Sign in" }).click();

    await expect(page.getByRole("alert")).toBeVisible();
    await expect(page.getByRole("heading", { level: 1, name: "Sources" })).toHaveCount(0);
    await expectNoA11yViolations(page);
  });

  test("signing out ends the session for the page and for the API", async ({ page }, testInfo) => {
    await signIn(page, workerEmail(testInfo.parallelIndex));
    await page.getByRole("button", { name: "Sign out" }).click();
    await expect(page.getByRole("button", { name: "Sign in" })).toBeVisible();

    await page.reload();
    await expect(page.getByRole("button", { name: "Sign in" })).toBeVisible();
    const response = await page.request.get("/api/v1/sources");
    expect(response.status()).toBe(401);
  });
});

test("an expired session mid-work brings back the sign-in form instead of a broken page", async ({
  page,
}) => {
  await openSources(page);
  await page.route("**/api/v1/**", (route) =>
    route.fulfill({ status: 401, contentType: "application/json", body: '{"error":"Sign in to continue."}' }),
  );
  await page.getByLabel("Shop name").fill("Never saved");
  await page.getByRole("button", { name: "Add source" }).click();

  await expect(page.getByRole("button", { name: "Sign in" })).toBeVisible();
});
