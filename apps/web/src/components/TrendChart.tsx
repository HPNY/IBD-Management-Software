import { useEffect, useRef } from "react";
import { LineChart } from "echarts/charts";
import { GridComponent, LegendComponent, TooltipComponent } from "echarts/components";
import { CanvasRenderer } from "echarts/renderers";
import * as echarts from "echarts/core";
import type { EChartsCoreOption } from "echarts/core";

// 按需注册：只打包折线图 + 网格/提示/图例 + canvas 渲染器。
// 整包 echarts 实测 1,052.71 kB；B6 按需后 714.95 kB（B6 规格 1.15d）。
echarts.use([
  LineChart,
  GridComponent,
  TooltipComponent,
  LegendComponent,
  CanvasRenderer,
]);

/**
 * 趋势图组件。由 Trends.tsx 以 React.lazy 引入：
 * 本机无数据时不渲染图表，echarts 也就不会被下载。
 * 不引 echarts-for-react（它只用到 init/setOption/resize/dispose，却额外带入
 * React 包装层 + size-sensor + tslib），这里用原生 ResizeObserver 直接驱动实例。
 */
export default function TrendChart({ option }: { option: EChartsCoreOption }) {
  const elRef = useRef<HTMLDivElement>(null);
  const chartRef = useRef<ReturnType<typeof echarts.init> | null>(null);

  useEffect(() => {
    const el = elRef.current;
    if (!el) return;
    const chart = echarts.init(el);
    chartRef.current = chart;
    const ro = typeof ResizeObserver === "undefined" ? null : new ResizeObserver(() => chart.resize());
    ro?.observe(el);
    return () => {
      ro?.disconnect();
      chart.dispose();
      chartRef.current = null;
    };
  }, []);

  useEffect(() => {
    chartRef.current?.setOption(option, { notMerge: true });
  }, [option]);

  return <div ref={elRef} className="chart" />;
}
