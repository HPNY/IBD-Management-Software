import { lazy, Suspense } from "react";
import { NavLink, Route, Routes } from "react-router-dom";

// 路由懒加载：echarts（趋势页）与 exceljs（导出页）不再进首屏 chunk（B6 规格 1.16）
const ParseBatch = lazy(() => import("./pages/ParseBatch"));
const Trends = lazy(() => import("./pages/Trends"));
const ClinicalEdit = lazy(() => import("./pages/ClinicalEdit"));
const DataExport = lazy(() => import("./pages/DataExport"));
const SkillCommunity = lazy(() => import("./pages/SkillCommunity"));
const Skills = lazy(() => import("./pages/Skills"));

const tabs = [
  { to: "/", label: "趋势分析" },
  { to: "/parse", label: "批量解析" },
  { to: "/clinical", label: "检查/手术" },
  { to: "/export", label: "数据导出" },
  { to: "/skills", label: "Skill 模板" },
  { to: "/skill-community", label: "Skill 社区" },
];

export default function App() {
  return (
    <div className="shell">
      <header className="top">
        <div className="brand">
          <span className="logo">IBDers</span>
          <span className="sub">PC Web · 深度分析</span>
        </div>
        <nav className="nav">
          {tabs.map((t) => (
            <NavLink
              key={t.to}
              to={t.to}
              end={t.to === "/"}
              className={({ isActive }) => (isActive ? "tab on" : "tab")}
            >
              {t.label}
            </NavLink>
          ))}
        </nav>
      </header>
      <main className="main">
        <Suspense fallback={<div className="msg">加载中…</div>}>
          <Routes>
            <Route path="/" element={<Trends />} />
            <Route path="/parse" element={<ParseBatch />} />
            <Route path="/clinical" element={<ClinicalEdit />} />
            <Route path="/export" element={<DataExport />} />
            <Route path="/skills" element={<Skills />} />
            <Route path="/skill-community" element={<SkillCommunity />} />
          </Routes>
        </Suspense>
      </main>
    </div>
  );
}
