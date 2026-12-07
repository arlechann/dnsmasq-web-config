import { defineConfig } from "vitest/config";

const proxy = {
  "/api/hosts": {
    target: process.env.BACKEND_ORIGIN ?? "http://127.0.0.1:5000",
    changeOrigin: true,
    rewrite: (path: string) => path.replace(/^\/api/, ""),
  },
};

export default defineConfig({
  build: { outDir: "dist" },
  server: { proxy },
  preview: { proxy },
  test: { environment: "jsdom" },
});
