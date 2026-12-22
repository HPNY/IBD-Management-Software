import { LineChart } from "echarts/charts";
import { GridComponent, LegendComponent, TooltipComponent } from "echarts/components";
import { CanvasRenderer } from "echarts/renderers";
import * as echarts from "echarts/core";
import type { EChartsCoreOption } from "echarts/core";
import ReactEChartsCore from "echarts-for-react/lib/core";

// 按需注册：只打包折线图 + 网格/提示/图例 + canvas 渲染器。
// 整包 echarts 实测 1,052.71 kB，按需后 714.95 kB（B6 规格 1.15d）。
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
 */
export default function TrendChart({ option }: { option: EChartsCoreOption }) {
  return (
    <ReactEChartsCore
      echarts={echarts}
      option={option}
      className="chart"
      notMerge
    />
  );
}
