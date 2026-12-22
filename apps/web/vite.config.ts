import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

export default defineConfig({
  plugins: [react()],
  server: {
    port: 5173,
    proxy: {
      "/api": {
        target: process.env.IBD_API_BASE ?? "http://127.0.0.1:3000",
        changeOrigin: true,
      },
    },
  },
  build: {
    outDir: "dist",
    rollupOptions: {
      output: {
        // P2-11：入口 chunk 2.19 MB → 拆出 echarts / exceljs，门禁阈值 400 kB
        manualChunks(id) {
          if (!id.includes("node_modules")) return undefined;
          // react 栈单独成 chunk：否则会被 echarts 手动 chunk 的依赖合并逻辑
          // 一起吞进去，导致入口静态 import echarts chunk（预加载失效）
          if (
            id.includes("node_modules/react") ||
            id.includes("node_modules/scheduler") ||
            id.includes("node_modules/@remix-run")
          ) {
            return "react";
          }
          // echarts / zrender / echarts-for-react 同属图表栈，合并为一个 vendor chunk
          if (
            id.includes("node_modules/echarts") ||
            id.includes("node_modules/zrender")
          ) {
            return "echarts";
          }
          if (id.includes("node_modules/exceljs")) {
            return "exceljs";
          }
          return undefined;
        },
      },
    },
  },
});
