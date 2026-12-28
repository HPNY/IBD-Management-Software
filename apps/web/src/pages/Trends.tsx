import { lazy, Suspense, useEffect, useMemo, useState } from "react";
import { Link } from "react-router-dom";
import { CORE_LAB_NAMES } from "@ibd/domain-types";
import type { EChartsCoreOption } from "echarts/core";
import { LAB_STORAGE_KEY, readLabs } from "../lib/lab-local";

// 组件级懒加载：本机无数据时不渲染图表，echarts 也就不会被下载（B6 规格 1.16）
const TrendChart = lazy(() => import("../components/TrendChart"));

const RANGES = [
  { key: "3m", label: "近 3 月", days: 90 },
  { key: "1y", label: "近 1 年", days: 365 },
  { key: "all", label: "全部", days: 0 },
];

export default function Trends() {
  const [range, setRange] = useState("1y");
  const [selected, setSelected] = useState<string[]>(["超敏C反应蛋白", "粪便钙卫蛋白"]);
  // U17 A-min（只读订阅）：挂载时先全量读一次，之后仅在同源其他标签页改写
  // ibd_web_labs（或 clear）时重读本机数据；本页永不写回存储，也不覆盖
  // range/selected 等本页视图偏好。可编辑页（/clinical、/skills）不在范围内。
  const [{ list: labs, error: err }, setLabState] = useState(() => readLabs());

  useEffect(() => {
    const onStorage = (e: StorageEvent) => {
      if (e.storageArea !== window.localStorage) return;
      if (e.key !== LAB_STORAGE_KEY && e.key !== null) return;
      // 只读 + setState：禁止在 handler 内调用任何 localStorage 写 API，避免跨标签回环。
      setLabState(readLabs());
    };
    window.addEventListener("storage", onStorage);
    return () => window.removeEventListener("storage", onStorage);
  }, []);

  const filtered = useMemo(() => {
    const r = RANGES.find((x) => x.key === range)!;
    if (!r.days) return labs;
    const cutoff = new Date();
    cutoff.setDate(cutoff.getDate() - r.days);
    return labs.filter((l) => new Date(l.date) >= cutoff);
  }, [labs, range]);

  const option = useMemo<EChartsCoreOption>(() => {
    const dates = filtered.map((l) => l.date).sort();
    const series = selected.map((name) => ({
      name,
      type: "line" as const,
      smooth: true,
      showSymbol: true,
      data: dates.map((d) => {
        const rec = filtered.find((l) => l.date === d);
        const item = rec?.items.find((i) => i.nameNorm === name);
        return item ? item.value : null;
      }),
    }));
    return {
      tooltip: { trigger: "axis" },
      legend: { data: selected },
      grid: { left: 48, right: 24, top: 40, bottom: 40 },
      xAxis: { type: "category", data: dates },
      yAxis: { type: "value", scale: true },
      series,
    };
  }, [filtered, selected]);

  const toggle = (name: string) => {
    setSelected((prev) => (prev.includes(name) ? prev.filter((n) => n !== name) : [...prev, name]));
  };

  return (
    <div>
      <h1>趋势分析</h1>
      <p className="hint">
        多指标叠加 · 时间范围筛选。数据来自本机/导入的检验记录（domain-types 核心指标）。
      </p>

      <div className="card">
        <div className="row">
          {RANGES.map((r) => (
            <span
              key={r.key}
              className={range === r.key ? "chip on" : "chip"}
              onClick={() => setRange(r.key)}
            >
              {r.label}
            </span>
          ))}
        </div>
        <div className="chips">
          {CORE_LAB_NAMES.map((n) => (
            <span
              key={n}
              className={selected.includes(n) ? "chip on" : "chip"}
              onClick={() => toggle(n)}
            >
              {n}
            </span>
          ))}
        </div>
      </div>

      <div className="card">
        {err && <div className="msg err">{err}</div>}
        {filtered.length === 0 ? (
          <div className="msg">
            暂无本机检验数据。<Link to="/parse">去批量解析</Link> 或{" "}
            <Link to="/export">从 JSON 导入</Link>（数据只存本机）
          </div>
        ) : (
          <Suspense fallback={<div className="msg">图表加载中…</div>}>
            <TrendChart option={option} />
          </Suspense>
        )}
      </div>
    </div>
  );
}
