import { defineConfig } from "vitest/config";

const proxy = {
  "/api/": {
    target: process.env.BACKEND_ORIGIN ?? "http://127.0.0.1:5000",
    // バックエンドがブラウザーのオリジンを検証できるように Host を維持する。
    changeOrigin: false,
  },
};

export default defineConfig({
  build: { outDir: "dist" },
  server: { proxy },
  preview: { proxy },
  test: { environment: "jsdom" },
});
