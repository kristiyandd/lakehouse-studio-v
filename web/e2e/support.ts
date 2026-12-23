import AxeBuilder from "@axe-core/playwright";
import { test as base, expect, request } from "@playwright/test";
import type { Page, TestInfo } from "@playwright/test";
import { mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
const FIXTURE = join(HERE, "fixtures", "orders-semicolon.csv");

const PASSWORD = "demo-password-1";
const BASE_URL = process.env["E2E_BASE_URL"] ?? "http://localhost:5173";

async function workerSession(worker: number): Promise<string> {
  const file = join(HERE, ".auth", `worker-${String(worker)}.json`);
  mkdirSync(dirname(file), { recursive: true });
  const stored = await request.newContext({ baseURL: BASE_URL, storageState: file }).catch(() => null);
  if (stored !== null) {
    const alive = (await stored.get("/api/v1/session")).ok();
    await stored.dispose();
    if (alive) return file;
  }
  const fresh = await request.newContext({ baseURL: BASE_URL, extraHTTPHeaders: { Origin: BASE_URL } });
  const response = await fresh.post("/api/v1/session", {
    data: { email: workerEmail(worker), password: PASSWORD },
  });
  if (!response.ok())
    throw new Error(`e2e-${String(worker)} could not sign in: ${String(response.status())}`);
  await fresh.storageState({ path: file });
  await fresh.dispose();
  return file;
}

export const test = base.extend<object, { workerStorageState: string }>({
  storageState: async ({ workerStorageState }, provide) => {
    await provide(workerStorageState);
  },
  page: async ({ page }, provide) => {
    const blocked: string[] = [];
    page.on("console", (message) => {
      if (message.type() === "error" && message.text().includes("Content Security Policy"))
        blocked.push(message.text());
    });
    await provide(page);
    expect(blocked).toEqual([]);
  },
  workerStorageState: [
    async ({}, provide, workerInfo) => {
      await provide(await workerSession(workerInfo.parallelIndex));
    },
    { scope: "worker" },
  ],
});

export { expect };

export function fixture(name: string): string {
  return join(HERE, "fixtures", name);
}

export function sample(name: string): string {
  return join(HERE, "..", "..", "samples", name);
}

const WCAG_TAGS = ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"];

export async function expectNoA11yViolations(page: Page): Promise<void> {
  const results = await new AxeBuilder({ page }).withTags(WCAG_TAGS).analyze();
  expect(results.violations.map((violation) => violation.id)).toEqual([]);
}

export function workerEmail(worker: number): string {
  return `e2e-${String(worker)}@example.com`;
}

export async function signIn(page: Page, email = "demo@example.com"): Promise<void> {
  await page.goto("/");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(PASSWORD);
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Sources" })).toBeVisible();
}

export function uniqueShopName(testInfo: TestInfo): string {
  return `E2E shop ${String(testInfo.workerIndex)}-${String(testInfo.repeatEachIndex)}-${Date.now().toString(36)}`;
}

export async function createSourceAndOpen(page: Page, name: string): Promise<void> {
  await page.getByLabel("Shop name").fill(name);
  await page.getByRole("button", { name: "Add source" }).click();
  await page.getByRole("link", { name, exact: true }).click();
  await expect(page.getByRole("heading", { level: 1, name })).toBeVisible();
}

export async function uploadFixture(page: Page, path: string = FIXTURE): Promise<void> {
  await page.getByLabel("Choose a CSV file").setInputFiles(path);
  await expect(page).toHaveURL(/\/imports\/\d+$/);
}

export async function openSources(page: Page): Promise<void> {
  await page.goto("/");
  await expect(page.getByRole("heading", { level: 1, name: "Sources" })).toBeVisible();
}

export async function openNewSource(page: Page, testInfo: TestInfo): Promise<string> {
  const shop = uniqueShopName(testInfo);
  await openSources(page);
  await createSourceAndOpen(page, shop);
  return shop;
}
