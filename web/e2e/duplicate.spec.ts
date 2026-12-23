import {
  createSourceAndOpen,
  expectNoA11yViolations,
  openSources,
  uniqueShopName,
  uploadFixture,
  expect,
  test,
} from "./support.ts";

test("duplicate upload: the same file again is recognised and changes nothing", async ({
  page,
}, testInfo) => {
  const shop = uniqueShopName(testInfo);
  await openSources(page);
  await createSourceAndOpen(page, shop);

  await uploadFixture(page);
  const heading = page.getByRole("heading", { level: 1, name: /^Import #\d+/ });
  const firstTitle = await heading.textContent();
  const firstId = /#(\d+)/.exec(firstTitle ?? "")?.[1];
  expect(firstId).toBeDefined();

  await page.getByRole("link", { name: "Source imports" }).click();
  await expect(page.getByRole("heading", { level: 1, name: shop })).toBeVisible();
  await uploadFixture(page);

  await expect(page.getByText("Duplicate", { exact: true })).toBeVisible();
  const notice = page.getByRole("region", { name: "Nothing to apply" });
  await expect(notice).toContainText(`Already imported as #${firstId ?? ""}`);
  await expect(page.getByRole("button", { name: "Apply changes" })).toHaveCount(0);
  await expectNoA11yViolations(page);

  await page.getByRole("link", { name: "Source imports" }).click();
  const imports = page.getByRole("region", { name: "Imports" });
  await expect(imports.getByRole("row")).toHaveCount(3);
  await expect(imports.getByText("Duplicate", { exact: true })).toBeVisible();
});
