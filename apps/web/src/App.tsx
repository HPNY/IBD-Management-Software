import { lazy, Suspense } from "react";
import { NavLink, Route, Routes } from "react-router-dom";

// 路由懒加载：echarts（趋势页）与 exceljs（导出页）不再进首屏 chunk（B6 规格 1.16）
const ParseBatch = lazy(() => import("./pages/ParseBatch"));
const Trends = lazy(() => import("./pages/Trends"));
const ClinicalEdit = lazy(() => import("./pages/ClinicalEdit"));
const DataExport = lazy(() => import("./pages/DataExport"));
const SkillCommunity = lazy(() => import("./pages/SkillCommunity"));
const Skills = lazy(() => import("./pages/Skills"));
// M-28 食谱内容：Web 后台维护 + 社区投稿审核 + 发布（契约 docs/recipe-library/M28-*.md）
const RecipeContent = lazy(() => import("./pages/RecipeContent"));
const RecipeSubmissions = lazy(() => import("./pages/RecipeSubmissions"));
const RecipeReleases = lazy(() => import("./pages/RecipeReleases"));

const tabs = [
  { to: "/", label: "趋势分析" },
  { to: "/parse", label: "批量解析" },
  { to: "/clinical", label: "检查/手术" },
  { to: "/export", label: "数据导出" },
  { to: "/skills", label: "Skill 模板" },
  { to: "/skill-community", label: "Skill 社区" },
  { to: "/recipes", label: "食谱内容" },
  { to: "/recipe-submissions", label: "投稿审核" },
  { to: "/recipe-releases", label: "发布与版本" },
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
            <Route path="/recipes" element={<RecipeContent />} />
            <Route path="/recipe-submissions" element={<RecipeSubmissions />} />
            <Route path="/recipe-releases" element={<RecipeReleases />} />
          </Routes>
        </Suspense>
      </main>
    </div>
  );
}
