# IBDers 整改提交清单（S1 执行记录）

> 生成时间：2026-12-22 · 分支 `main` · 起点 `88c6448`（2026-11-13 最后一次提交）
> 对应任务树：`tree-e8dde37e972ae816`（S1-1 ~ S1-5）

## 1. 提交顺序与内容

| 顺序 | commit | 类型 | 主题 | 文件数 | 问题编号 |
|---|---|---|---|---|---|
| 0 | `6e1b96a` | chore | 基线：入库 V13/R14 等此前会话的未提交工作 | 311 | —（历史遗留） |
| 1 | `8ed9ffb` | chore | 清理 doctor.controller.ts 未使用导入与格式（U18） | 1 | U18 |
| 2 | `731190b` | fix | **B1** 入口与导航一致性 | 5 | P0-1 |
| 3 | `dc5ed8c` | fix | **B2** 核心流程健壮性 | 14 | P0-4、P0-3、P1-3、P1-2 |
| 4 | `d71eed1` | fix | **B3** 数据可信度与删除闭环 | 15 | P1-4、P2-2、P2-3、P2-5 |
| 5 | `879d2d4` | fix | **B8** 无障碍与国际化 | 16 | P1-1、P1-5、P1-6 |
| 6 | `f1af8c6` | fix | **B4** 解析失败隐私闭环 | 11 | P0-5、P2-8 |
| 7 | `a1ec170` | fix | **B5** 身份模型与越权 | 13 | P0-6、P1-14、P1-15、P2-9 |
| 8 | `ac465b9` | fix | **B6** Web 可用性与工程化 | 9 | P0-2、P2-6、P2-11 |
| 9 | `c1b4a43` | fix | **B7** 多端协同 | 14 | P1-7..P1-13、P2-10 |
| 10 | （本文件所在 commit） | docs | 整改报告、任务总册、8 批规格/决策/验收记录与提交清单 | 22 | — |

批次提交顺序遵循《IBDERS-整改任务总册》§6.3：B1→B2→B3→B8→B4→B5→B6→B7（先移动端与数据可信度，再无障碍/国际化，然后服务端隐私与身份，最后 Web 与多端）。

## 2. 归属规则

### 2.1 为什么需要「基线 + 分片」

- 起点 HEAD `88c6448` 停在 2026-11-13；此后 V13-01..44、R14-01..20、P8.x 多轮会话的成果全部停留在工作区未提交，与本次 8 批改动混在一起，**没有会话开始前的 git 快照**，无法还原「每批动手前的树」。
- 因此按文件 mtime 划界：`mtime < 2026-12-22 11:30` 的 326 条视为此前会话遗留，先入基线 `6e1b96a`；`mtime >= 11:30` 的 115 条 + 3 个被 B7 删除的文件 + U18 的 1 个文件，共 119 条，按批次归属提交。
- 执行前已用 `git stash create` 生成备份 commit `fc0129498ae7c258e18d6c842252dc5e257ab43f`（dangling object，仅作应急，不在任何分支上）。

### 2.2 跨批共用文件的归属（按主责/改动量判定，整文件随主责批次入库）

| 文件 | 涉及批次 | 实际落入 | 理由 |
|---|---|---|---|
| apps/mobile/lib/features/lab/lab_entry_page.dart | B2/B4/B8 等 | **B2** | B2 的 P0-4 日期校验是主要改动；同文件含 B4 的 purgeAfterParse 接线、B8 错误文案 |
| apps/mobile/lib/features/lab/lab_records_page.dart | B2/B8 等 | **B2** | P1-3 单项编辑为主 |
| apps/mobile/lib/features/symptom/symptom_page.dart | B2/B8 | **B2** | P0-3 重试加载为主 |
| apps/mobile/lib/core/db/repositories.dart | B2/B3 | **B2** | 先落入较早的 B2（updateItemValue、upsertPatch）；B3 的 deleteById/updateById/restoreRow/deleteTimelineProjection/deleteBlockers 同随本批 |
| apps/mobile/lib/core/i18n/app_locale.dart | B1/B8 | **B1** | B1 新增 simpleMode* key；B8 的 strings 合并已在最终内容中 |
| apps/mobile/lib/core/ui/state_views.dart | B2/B8 | **B8** | diff 全为 B8 的 ibdErrorMessage / IbdInlineError |
| apps/mobile/lib/features/settings/settings_page.dart | B1/B5/B8 | **B8** | P1-6 设置页 102 key 国际化为主 |
| apps/mobile/lib/features/analysis/{survey_page,clinical_pages}.dart、features/medication/medication_page.dart | B3/B8（clinical 另有 B5） | **B3** | 删除守卫/历史行删除为主 |
| apps/mobile/lib/features/records/{disease,adverse_event,encounter,immunization,nutrition,psych}_page.dart | B3/B8 | **B3** | 六类记录操作菜单与守卫为主；含 B8 错误文案接入 |
| apps/mobile/lib/core/i18n/strings/{dashboard,settings}.dart | B1/B8 | **B8** | B8 新建的 i18n 资源文件 |
| services/api/src/modules/parse/parse.service.ts | B4/B5 等 | **B4** | P0-5 失败删原件与 sweep 为主；含 B5 的归属校验 |
| services/parse-worker/app/pdf.py、app/tests/test_pdf_engine.py | B4 | **B4** | — |
| services/parse-worker/app/main.py | B4/B5 | **B5** | 改动量以 B5 的 token 鉴权 / rediss 为主；含 B4 的 PDF 503 接线 |
| services/api/src/config/env-guard.ts、auth/auth.service.ts、scripts/env-guard-smoke.ts | B5（B6 提及） | **B5** | 安全加固 |
| .env.example、services/api/.env.example、docker-compose.yml | B4/B5 | **B5** | 同文件同时含 B4 的 `PARSE_SOURCE_*` 与 B5 的 `REDIS_PASSWORD` / `PARSE_WORKER_TOKEN` / 去端口发布 |
| services/api/package.json | B4/B5 + 此前会话 | **B5** | 新增 smoke 脚本集合；含 B4 的 smoke:parse-source-purge 与此前会话脚本 |
| .github/workflows/ci.yml | B4/B5/B6/B7 | **B7** | 新增 web-build 三端门禁为主；同时含 B5 pop smoke、B4 purge smoke、B6 check:bundle 步骤 |
| packages/api-client/src/index.ts、apps/miniapp/src/lib/api.ts | B5/B6/B7 | **B7** | 27 DTO / 47 方法补全为主 |
| apps/web/src/App.tsx、pages/Trends.tsx、pages/DataExport.tsx、pages/ParseBatch.tsx、vite.config.ts、apps/web/package.json | B6/B7 | **B6** | Web 数据源、拆包、check:bundle 为主 |
| apps/doctor-web/package.json、pnpm-lock.yaml | B6/B7 | **B7** | qrcode 依赖 |
| docs/compliance/informed-consent-template.md | B4 | **B4** | 「24 小时内删除」口径 |
| docs/IBD模块功能规格-v1.0.md 及全部 `docs/IBDers-*`、`docs/IBDERS-*`、`docs/IBDers-remediation/*` | 各批 | **docs commit** | 报告、总册、任务树、规格/决策/验收记录统一入库 |

### 2.3 其他归属说明

- **3 个删除文件**（`apps/miniapp/src/lib/wx_auth.ts`、`apps/miniapp/src/pages/injection/index.scss`、`apps/miniapp/src/pages/injection/index.tsx`）由 B7 下线产生，虽然状态导出时 mtime 较早，仍归入 `c1b4a43`（B7）。
- **U18** `services/api/src/modules/doctor/doctor.controller.ts` 是此前会话遗留的 lint 清理（删 2 个未使用导入、合并换行、文件尾补换行，+3/-11），不属于任何整改批次，单独成 `8ed9ffb`。
- **5 个 tracked 文件**（push_api.dart、diagnostics_prefs.dart、local_identity.dart、push_bootstrap.dart、push_service.dart）在状态导出时为 `M`，但 `git add -A` 后 git 判定与 HEAD 无内容差异（racily-clean / 行尾归一化），最终未产生改动，不属于遗漏。

## 3. 已知偏差与限制（如实披露）

1. **中间 commit 不保证可独立编译/通过测试**：由于共用文件整文件入库，且 window 文件可能同时包含此前会话的未提交改动，`731190b`（B1）等较早的 commit 单独 checkout 时可能缺少后续批次才提交的符号（例如 `app_locale.dart` 在 B1 已引用 B8 才新增的 `strings/dashboard.dart`）。**验证以最终 HEAD 为准**：全 workspace typecheck、flutter test、三端构建、smoke 均在最终树上执行，结果见 §4。
2. **window 文件含此前会话改动**：例如 `repositories.dart`、`lab_entry_page.dart`、`settings_page.dart` 等文件在本次会话前已被修改过但未提交，其完整 diff 随主责批次入库，因此各批 stat 行数大于该批自身改动量。
3. **一个文件只能进一个 commit**：跨批共用文件按主责判定整文件入库，另一批的改动在 git 层面记在主责批次名下；各批 commit message 与本表 §2.2 已逐项写明。
4. **基线为事后重建**：`6e1b96a` 不是会话开始前的真实状态，而是把此前会话遗留改动一次性入库；它本身代表 2026-12-22 11:30 前的工作区内容（不含本次整改）。
5. **`.gitignore` 增补**：本地临时产物 `.workbuddy-ai/`、`apps/mobile/cap.txt`、`apps/mobile/full-test*.txt`、`var-gaps.txt` 未入库，随基线 commit 加入忽略规则（文件仍保留在磁盘）。
6. **文档统一提交**：各批规格/决策/验收记录与总册、报告不在对应代码 commit 内，而是最后一个 docs commit。

## 4. 验证

- `git status --porcelain -uall` 在 docs commit 后为空。
- 最终树与执行前备份 `fc01294` 对比：已跟踪文件无差异（备份不含未跟踪文件，新增文件均为本次入库的 untracked 源文件）。
- 全量验证（typecheck / flutter test / 三端 build / check:bundle / smoke:pop / env-guard / smoke:parse-source-purge）结果记录在《IBDers 整改收尾任务树》S1-4 与最终答复中。

## 5. 回滚

- 整体回到起点：`git reset --hard 88c6448`（会丢弃全部提交与工作区内容，慎用）。
- 仅撤销某批：`git revert <hash>`（注意共用文件批次可能需手工解冲突）。
- 应急恢复本次执行前工作区：`git checkout fc0129498ae7c258e18d6c842252dc5e257ab43f -- .`（仅含 tracked 改动）。
