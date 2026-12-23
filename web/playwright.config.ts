import { defineConfig, devices } from "@playwright/test";

const ci = process.env["CI"] === "true";
const baseURL = process.env["E2E_BASE_URL"] ?? "http://localhost:5173";
const servedByBuild = baseURL.endsWith(":8080");

export default defineConfig({
  testDir: "e2e",
  testIgnore: servedByBuild ? [] : ["**/*.build.spec.ts"],
  fullyParallel: true,
  forbidOnly: ci,
  retries: ci ? 1 : 0,
  workers: ci ? 2 : 6,
  reporter: ci ? [["github"], ["html", { open: "never" }]] : [["list"]],
  use: {
    baseURL,
    trace: "on-first-retry",
    video: "on-first-retry",
    testIdAttribute: "data-testid",
  },
  projects: [{ name: "chromium", use: { ...devices["Desktop Chrome"] } }],
});
