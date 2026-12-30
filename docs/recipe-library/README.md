# M-27 食谱字典库

食谱字典：**内容由 Web 后台维护（含社区投稿审核），发布后所有患者的 App 同步展示**；断网时读本地副本。
内置的 535 道是**预备数据（seed）**——仅在「从未同步过任何发布版本」时作为兜底，不是发版即冻结的固定内容。
**不记录任何用户数据**（无收藏、无最近查看、无筛选历史），与病程/打卡/饮食记录零关联。

> **架构变更（2026-12-30，M-28）**：此前内容是「随 App 内置的只读内容包」，实现时把 v0.2 原设计的
> 「后台内容工具 + 内容更新」收窄掉了。M-28 补回这一半：内容服务端化 + Web 维护 + 投稿审核 + 发布快照。
> 设计与接口契约见 [`M28-内容服务端与Web维护-v1.md`](M28-内容服务端与Web维护-v1.md)。

## 一眼看全

| 你想知道 | 去哪 |
|---|---|
| 需求原文与验收标准 | [`M27-食谱字典库需求模块-v3.1.md`](M27-食谱字典库需求模块-v3.1.md) |
| 11 个功能点与当前状态 | [`M27-功能点清单-v3.0.csv`](M27-功能点清单-v3.0.csv) |
| 内容包字段契约、校验、口径决策 | [`M27-内容包契约-v1.md`](M27-内容包契约-v1.md)（**单一事实源**） |
| **M-28 内容服务端与 Web 维护**（设计与接口契约） | [`M28-内容服务端与Web维护-v1.md`](M28-内容服务端与Web维护-v1.md) |
| 表结构 | [`M27-数据字典-v3.0.csv`](M27-数据字典-v3.0.csv) |
| 已知数据缺陷（19 条） | [`M27-数据缺陷清单-v3.0.csv`](M27-数据缺陷清单-v3.0.csv) |
| 需求跟踪表（Excel 版） | [`M27-需求跟踪表-v3.1.xlsx`](M27-需求跟踪表-v3.1.xlsx)（由 CSV 生成，勿手改） |
| 内容侧补标队列（已产出 8 行，裁定为不补标、带角标发布） | [`M27-补标队列.csv`](M27-补标队列.csv) |
| 代码评审记录 | [`../code-review-2026-12-M27.md`](../code-review-2026-12-M27.md) |

## 代码在哪

| 层 | 路径 | 说明 |
|---|---|---|
| 内容包产物 | `apps/mobile/assets/recipe/*.json` | manifest + recipes + labels + nutrients_zh，2.18 MB |
| 内容包构建 | `gutfriendly-recipes/build_bundle.py` | 从实采数据生成内容包（幂等） |
| 标签一致性核对 | `gutfriendly-recipes/recipe_conflicts.py` | M-27.11 的离线词边界核对 |
| 发版审计 | `gutfriendly-recipes/audit_bundle.py` | 11 项检查，exit 0 才可发版（CI 已接） |
| 内容层（建表/校验/自愈） | `apps/mobile/lib/core/recipe/` | 9 张内容表、状态机、损坏自愈、图片缓存 |
| 查询与纯逻辑 | `apps/mobile/lib/core/recipe_query/` | 筛选/搜索/相关食谱/只读模型 |
| 页面 | `apps/mobile/lib/features/recipe/` | 列表、分类浏览、详情、筛选面板、关于页、打印卡 |
| 入口 | 首页「快捷入口」→ 食谱字典 | 不新增底部 Tab（需求 C-05） |
| **M-28 服务端内容模块** | `services/api/src/modules/recipe-content/` | 内容 CRUD、字典、发布快照、投稿审核、App 读取 |
| **M-28 服务端实体/迁移** | `services/api/src/database/entities/recipe-content.entity.ts`、`migrations/1729100000000-AddRecipeContent.ts` | 6 张表（纯新增、无外键） |
| **M-28 服务端验收** | `services/api/scripts/recipe-content-smoke.ts`（pg-mem）、`e2e-recipe-content.mjs`（真 PG + 真 HTTP） | 冒烟 9 组 / e2e 12 组断言 |
| **M-28 Web 管理端** | `apps/web/src/pages/`（食谱内容 / 投稿审核 / 发布版本） | 完整 CRUD + 标签字典 + 导入导出 |
| **M-28 App 同步** | `apps/mobile/lib/core/recipe/recipe_pack_syncer.dart` | 比版本 → 下载 → 校验 → 切换 source |

## 数据流

**M-28 起（主路径）**：

```
Web 后台维护 / 社区投稿 → 审核
        │ services/api  modules/recipe-content
        ▼
recipe_content_release（不可变发布快照：三份 pack 原文 + SHA-256）
        │ GET /api/v1/recipe-content/pack/*
        ▼
App  RecipePackSyncer：比版本 → 下载 → 校验字节 → 落盘
        │ RecipeAssetSource.directory(下载目录)
        ▼
RecipeContentLoader：校验 SHA-256 / 条数 / min_app_version   ← 与内置包同一条管线
        ▼
本地库 9 张内容表           (v33 迁移，幂等)
```

**兜底路径**：服务端不可达 / 从未发布 / 校验失败 → 用 `apps/mobile/assets/recipe/` 的内置预备数据。

**内置预备数据的生成（M-27 时期，现降级为 seed）**：

```
gutfriendly-recipes/output/  (实采 + 机翻，gitignored)
        │ build_bundle.py
        ▼
apps/mobile/assets/recipe/   (内容包，入库，2.18 MB)
        │ RecipeContentRepository（只读）
        ▼
RecipeQueryDoc / RecipeDetail / RecipeLabelBook / RecipeNutrientBook
        │ 纯函数：applyRecipeFilter / searchRecipes / relatedRecipes
        ▼
features/recipe/ 页面
```

## 常用命令

```bash
# 重新构建内容包（幂等；重复执行字节一致）
python gutfriendly-recipes/build_bundle.py

# 发版前审计（11 项检查，exit 0 = 可发版）
python gutfriendly-recipes/audit_bundle.py

# 需求跟踪表与 CSV 是否同步
python gutfriendly-recipes/make_tracking_xlsx.py --check

# 只跑本模块测试
cd apps/mobile && flutter test test/recipe_
```

也可用 npm scripts：`pnpm recipe:audit`、`pnpm recipe:tracking:check`。

## 边界与已知限制

- **不产生用户数据**：9 张表全是内容表，无收藏/最近查看/筛选历史（有测试断言）。
- **图片不进包**（C-03）：按需下载缓存，上限 150 MB，LRU 淘汰；失败降级占位图，不阻塞文字。
- **「查看官网原文」需要 `url_launcher`**：打开失败会退回复制并如实说明。
- **内容来源（M-28 起）**：优先用服务端最新发布版本；服务端不可达 / 从未发布过 / 校验失败时，回退到上一次同步的副本，再回退到内置预备数据。**任何一级失败都不影响已加载内容**。
- **内容包随 App 发版**：没有在线增量包；`build_bundle.py --content-mode excerpt` 可切授权模式。**2026-12-30 裁定：本项目为非商用个人/开源项目，`content_mode` 保持 `full`**（C-04 不作为阻塞项）；来源署名见仓库根 `NOTICE`。

## 口径已定（2026-12-28 用户裁定，均已落地）

六项口径已裁定并核对到实现，详见 [`M27-内容包契约-v1.md`](M27-内容包契约-v1.md) §10.5：无贝类保留 5 道（验收口径「≥3 且含点名的 3 道」）、无乳制品=allergen / 无乳糖=preference、53 条白话说明由工程侧重写、残留拉丁词译为中文、`content_mode` 保持 full + 构建开关、不补标而带角标发布。

仍存在的**需求自相矛盾**（非待确认项，已登记在 §10.9）：5.6 主流程「覆盖率<90% 不显示」与字段规则「折叠可展开」冲突；5.4「用 SQL 直接聚合」与实现的内存纯函数。
