import { defineConfig } from "@hey-api/openapi-ts";

export default defineConfig({
  input: "../api/swagger/v1/openapi.yaml",
  output: { path: "src/generated" },
  plugins: ["@hey-api/typescript"],
});
