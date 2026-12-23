import { spawnSync } from "node:child_process";
import { mkdirSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const web = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const markers = process.env["TESTS_MARKER_DIR"] ?? resolve(web, "..", "var");
const marker = join(markers, "vitest-passed");
const args = process.argv.slice(2);
const coverage = args.includes("--coverage");

rmSync(marker, { force: true });
const run = spawnSync("npx", ["vitest", "run", "--passWithNoTests=false", ...args], {
  cwd: web,
  stdio: "inherit",
  shell: process.platform === "win32",
  env: { ...process.env, COVERAGE: coverage ? "1" : (process.env["COVERAGE"] ?? "") },
});
const status = run.status ?? 1;
if (status === 0) {
  mkdirSync(markers, { recursive: true });
  writeFileSync(marker, `${new Date().toISOString()} ${args.length ? args.join(" ") : "full"}\n`);
}
process.exit(status);
