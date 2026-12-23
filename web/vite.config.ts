import react from "@vitejs/plugin-react";
import { defineConfig } from "vitest/config";

const coverageGate = process.env["COVERAGE"] === "1";
const pollFiles = process.env["VITE_POLL_FILES"] === "1";

export default defineConfig({
  plugins: [react()],
  server: {
    proxy: { "/api": { target: process.env["API_URL"] ?? "http://localhost:3000", changeOrigin: true } },
    ...(pollFiles ? { watch: { usePolling: true, interval: 300 } } : {}),
  },
  test: {
    environment: "jsdom",
    include: ["src/**/*.test.{ts,tsx}"],
    setupFiles: ["src/test/setup.ts"],
    sequence: { shuffle: true },
    restoreMocks: true,
    coverage: {
      provider: "v8",
      include: ["src/**/*.{ts,tsx}"],
      exclude: ["src/main.tsx", "src/generated/**", "src/**/*.test.{ts,tsx}", "src/test/**"],
      thresholds: coverageGate ? { lines: 90, branches: 85, functions: 90, statements: 90 } : {},
    },
  },
});
