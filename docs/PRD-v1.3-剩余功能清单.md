# PRD v1.3 剩余功能清单（对齐后差距盘点）

> 生成：2026-12-22，来源＝`docs/IBD病程管理程序PRD-v1.3.md` 中所有 ⚠️/🧩/❌ 状态行 + `docs/session-worklist.md` 的 T/R/SWIPER 台账。
> 目的：V13-01…V13-44 完成后，把「还没做的功能」变成可执行、可验收的任务号 R14-XX。
> 原则：只收「PRD 已写但未实现」的项；纯设计目标（AI/ML 预测、贡献积分）单列，不默认排期。

## 批次与优先级

| 批次 | 范围 | 项数 | 依赖外部 |
|---|---|---|---|
| 批1 | App 端 P0 交互与数据补齐 | 6 | 无 |
| 批2 | App 端 P1 提醒/报告/预警 | 6 | 无 |
| 批3 | 服务端化（实体/API/解析管线） | 4 | 无 |
| 批4 | 工程与体验（i18n/相机/门禁/小程序） | 4 | 部分（小程序需 appid） |
| 批5 | 阻塞项（真机/凭据/分支保护） | 3 | 有 |

## 批1 App 端 P0（立即执行）

| 编号 | 任务 | PRD 依据 | 验收 | 规模 |
|---|---|---|---|---|
| R14-01 | 时间轴事件详情 + 年/月缩放 | §2.4.1 :608–610 | 点击任一事件弹出详情（类型/时间/标题/副标题/来源记录 id）；视图可切「月/年」分组，切换后事件不丢不重 | M ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-01.md`；flutter test 637 项通过） |
| R14-02 | 疾病事件（确诊/复发/并发症）录入并进时间轴 | §2.4.1 :602 | 新增事件类型 disease；可录入日期/类型/描述；时间轴出现且排序权重正确 | M ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-02.md`；flutter test 645 项通过） |
| R14-03 | 不良反应事件 App 录入/列表 + 进时间轴 | §2.4.1 :603；§2.2.2 :440 | `adverse_events` 表有 UI；时间轴出现 adverse 事件；只记事实不给建议 | M ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-03.md`；flutter test 653 项通过） |
| R14-04 | 检查记录补「诊断结论 / 与前次对比」录入 | §2.1.4 :314 | 检查记录可填结论与对比文字；列表/详情可见；留空存 NULL | S ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-04.md`；flutter test 656 项通过） |
| R14-05 | 手术记录补「术中所见 / 吻合方式」录入 | §2.3 :557,:560 | 手术表有录入页，两列可填可改；空值不写空串 | M ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-05.md`；flutter test 659 项通过） |
| R14-06 | 趋势分析增强：多指标叠加 + 时间范围 + 用药节点 | §2.6 :298–301 | 可选 2–3 个指标同轴；3M/6M/1Y/全部可切；用药变更日期以竖线标注 | L ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-06.md`；flutter test 667 项通过） |

## 批2 App 端 P1

| 编号 | 任务 | PRD 依据 | 验收 | 规模 |
|---|---|---|---|---|
| R14-07 | 副作用记录 UI（接现有 API） | §2.2.2 :440；T12 | 可记录副作用名称/严重程度/日期；列表可查；与用药关联 | M ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-07.md`；flutter test 674 项通过） |
| R14-08 | 年度报告关键指标趋势图 | §2.6 :715；T18 | 年报含 1 张年度趋势图（核心指标），数据来自本机 | M ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-08.md`；flutter test 680 项通过） |
| R14-09 | 复查提醒项目列表 + 复查倒计时 | :684,:707 | 可维护「下次复查」项目与日期；首页显示倒计时；到期只提示 | M ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-09.md`；flutter test 688 项通过） |
| R14-10 | 给药频次联动提醒（隔日等） | :689 | 支持每日/隔日/每周 N 次；提醒按频次生成，漏服不判依从性 | M ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-10.md`；flutter test 696 项通过） |
| R14-11 | Flare 评估持久化 + 摘要复制 | :782,:796–799；T14 | 每次评估落库（时间/级别/触发项）；摘要可一键复制 | M ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-11.md`；flutter test 704 项通过） |
| R14-12 | 就诊摘要补患者信息与影像段 + 分享 | :616；T10 | 摘要含患者基本信息与近期检查段；可分享文本/打印 | M ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-12.md`；flutter test 719 项通过） |

## 批3 服务端化

| 编号 | 任务 | PRD 依据 | 验收 | 规模 |
|---|---|---|---|---|
| R14-13 | 就诊/营养/疫苗/心理 服务端实体 + API | :598–600,:1157,:1166,:1174,:1182 | 四组实体/迁移/CRUD + smoke；App 可推送 | L ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-13.md`；`encounters`/`immunizations`/`nutrition_records`/`psych_checks` 四实体 + 迁移 `1728100000000-AddRecordModules.ts` + `modules/records` 八个路由；`smoke:records` ok:true、typecheck/build 0 错误） |
| R14-14 | 用药监测 + 七类变更史 服务端 | :1148,:1227,:1228 | 监测表与七类变更事件 API；七类可区分 | L ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-14.md`；`smoke:medication-history` ok:true、typecheck/build 0 错误） |
| R14-15 | 解析核对队列 + 已处理清单 服务端 | :359,:1188,:1198 | `awaiting_review` 真正启用；enqueue/confirm 走队列 | L ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-15.md`；`parse_review_queue`/`processed_pdf_log` 两实体 + 迁移 `1728200000000-AddParseReview.ts` + `modules/parse-review` 七条路由；`enqueue(needsReview)` 真正写入 `awaiting_review` 并落队列、`confirm` 按 jobId 闭合返回 `reviewResolved`；`smoke:parse-review` ok:true、typecheck 0 错误、回归 `smoke:records` 通过） |
| R14-16 | 检查解析服务端管线 + 图片型 OCR | :81,:339–341 | 服务端可接收检查报告并落 exams；图片型走 OCR（可先用本地 OCR 工具） | XL ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-16.md`；`modules/exam-parse` 四文件：`exam-parse.rules.ts`（六值类型/五层日期/字段摘录/多报告切块）、`ocr.ts`（tesseract 探测，`IBD_OCR_ENGINE`）、`exam-parse.service.ts`（落 exams 或入待核对队列）、controller 三条路由；`smoke:exams-parse` ok:true、typecheck/build 0 错误、回归 `smoke:records` 与 `smoke:parse-review` 通过） |

## 批4 工程与体验

| 编号 | 任务 | 依据 | 验收 | 规模 |
|---|---|---|---|---|
| R14-17 | i18n 界面文案接入 + 简洁模式精简 | :1454,:1456；T15 | 中/英切换后主界面文案生效；简洁模式隐藏次要卡片 | L ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-17.md`；`app_locale.dart` 三态（zh/en/system）+ SharedPreferences `ibd_locale`；底部导航/AppBar/按钮/空态走 `t()`；分析页 13 项、设置页 4 组次要内容在简洁模式下隐藏；`flutter test` 738 项通过） |
| R14-18 | 相机拍照上传（保留文件选择） | :1295,:1303；T17 | 可拍照或选图上传；真机验证单列阻塞 | M ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-18.md`；`flutter test` 725 项通过；真机相机验证仍阻塞，见批5） |
| R14-19 | 门禁补齐：T8.5 lint 基线 / T8.6 tsconfig / T8.7 dart format | session-worklist :293–:295（原引用 :275–277 有误，已更正） | 存量 lint 违规清零；两包纳入 typecheck；dart format 增量门禁 | M ✅ 已完成（2026-12-22，证据 `docs/audit-evidence/R14-19.md`；`pnpm lint` 0 error、`pnpm -r typecheck` 7/8 包全绿、`node scripts/check-dart-format-changed.mjs` 通过） |
| R14-20 | 小程序范围评估：本地群组 / 就诊指南 / Skill 社区 | :1324–:1353、:868–:881、:1451（原引用 :1322/:1323/:866 有误，已更正） | 结论已出：本期不做，维持 5 页壳；唯一可行切片 = Skill 社区只读浏览页（M1，0.5–1 人日），阻塞于微信 appid + HTTPS 合法域名（同 R14-21） | L ✅ 评估完成（2026-12-22，证据 `docs/audit-evidence/R14-20.md`） |

## 批5 阻塞（需外部条件）

| 编号 | 任务 | 阻塞原因 | 解除条件 |
|---|---|---|---|
| R14-21 | T20 小程序订阅消息模板接入 | 缺微信 appid/模板 ID | 用户提供 appid 与模板 ID |
| R14-22 | FCM/APNs 真机推送验收 | 缺 Firebase 凭据与真机 | 提供凭据 + 真机 |
| R14-23 | SWIPER-R1 真机、R0.8/R0.13 收尾、main 分支保护 | 真机/管理员权限 | 真机执行人；仓库管理员开启保护 |
| R14-20（实现切片 M1） | Skill 社区只读浏览页 | 缺微信 appid + HTTPS 合法域名（开发者工具可勾「不校验合法域名」本机验收） | 用户提供 appid 与域名；解除后按 `docs/audit-evidence/R14-20.md` §5.1 实施 |

## 明确不做（PRD 已标「目标设计」）

- AI/ML 疾病活动预测、历史发作模式学习（§5.2 ❌，目标设计）。
- 贡献积分/荣誉体系（§5.3 ❌）。
- 执业证自动核验、扫码授权（§5.1 ❌；授权码已实现）。
- 本地群组、就诊流程攻略、医保政策分享（§2.7 ❌；并入 R14-20 评估）。

## 完成记录

| 编号 | 完成日期 | 证据 | 门禁 |
|---|---|---|---|
| R14-01 | 2026-12-22 | `docs/audit-evidence/R14-01.md` | flutter analyze 仅 2 条存量 info；flutter test 637 项通过 |
| R14-02 | 2026-12-22 | `docs/audit-evidence/R14-02.md` | flutter analyze 仅 2 条存量 info；flutter test 645 项通过 |
| R14-03 | 2026-12-22 | `docs/audit-evidence/R14-03.md` | flutter analyze 仅 2 条存量 info；flutter test 653 项通过 |
| R14-04 | 2026-12-22 | `docs/audit-evidence/R14-04.md` | flutter analyze 仅 2 条存量 info；flutter test 656 项通过 |
| R14-05 | 2026-12-22 | `docs/audit-evidence/R14-05.md` | flutter analyze 仅 2 条存量 info；flutter test 659 项通过 |
| R14-06 | 2026-12-22 | `docs/audit-evidence/R14-06.md` | flutter analyze 仅 2 条存量 info；flutter test 667 项通过 |
| R14-07 | 2026-12-22 | `docs/audit-evidence/R14-07.md` | flutter analyze 仅 2 条存量 info；flutter test 674 项通过 |
| R14-08 | 2026-12-22 | `docs/audit-evidence/R14-08.md` | flutter analyze 仅 2 条存量 info；flutter test 680 项通过 |
| R14-09 | 2026-12-22 | `docs/audit-evidence/R14-09.md` | flutter analyze 仅 2 条存量 info；flutter test 688 项通过 |
| R14-10 | 2026-12-22 | `docs/audit-evidence/R14-10.md` | flutter analyze 仅 2 条存量 info；flutter test 696 项通过 |
| R14-11 | 2026-12-22 | `docs/audit-evidence/R14-11.md` | flutter analyze 仅 2 条存量 info；flutter test 704 项通过 |
| R14-12 | 2026-12-22 | `docs/audit-evidence/R14-12.md` | flutter analyze 仅 2 条存量 info；flutter test 719 项通过 |
| R14-13 | 2026-12-22 | `docs/audit-evidence/R14-13.md` | `smoke:records` ok:true（四组 CRUD、归属隔离 0 条、越权 8 个 404、非法枚举/越界 400 不落库）；`typecheck`/`build` 0 错误；回归 `smoke:entities`/`smoke:migration`/`smoke:medication-history` 通过 |
| R14-14 | 2026-12-22 | `docs/audit-evidence/R14-14.md` | `smoke:medication-history` ok:true；`typecheck`/`build` 0 错误；回归 `smoke:entities`/`smoke:migration` 通过 |
| R14-15 | 2026-12-22 | `docs/audit-evidence/R14-15.md` | `smoke:parse-review` ok:true（合并计数 failCount=2、resolveByJob=1、跨用户 404、清单幂等不新增行、非法枚举/日期 400 不落库）；`typecheck` 0 错误；回归 `smoke:records` ok:true |
| R14-16 | 2026-12-22 | `docs/audit-evidence/R14-16.md` | `smoke:exams-parse` ok:true（created=1、duplicate=1、needsReview=3、examRowsA=1、queueRowsA=3、processedRowsA=4、ocrAvailable=false）；`typecheck` 0 错误；`build` 通过；回归 `smoke:records` 与 `smoke:parse-review` ok:true |
| R14-17 | 2026-12-22 | `docs/audit-evidence/R14-17.md` | 新增 13 项测试通过（导航 zh/en、system 跟随、持久化、脏数据回落、分析页 22 项开关、设置页 10 项开关）；`flutter analyze` 2 条存量 info（复跑复核：原 3 条，`survey_page.dart:372` 已修）；`flutter test` 738 项通过 |
| R14-18 | 2026-12-22 | `docs/audit-evidence/R14-18.md` | 新增 6 项测试通过（空图/超限/文件名/取消/报错三分支）；`flutter analyze` 仅 2 条存量 info；`flutter test` 725 项通过；真机相机验证仍阻塞 |
| R14-19 | 2026-12-22 | `docs/audit-evidence/R14-19.md` | `pnpm lint` 0 error / 4 warning；`pnpm -r typecheck` EXIT=0（7/8 包）；`node scripts/check-dart-format-changed.mjs` 通过 + 阳性对照 |
| R14-20 | 2026-12-22 | `docs/audit-evidence/R14-20.md` | 只读评估（未改代码/配置）：结论本期不做，唯一切片 M1 阻塞于微信 appid |

> 说明：批1（R14-01…R14-06）全部完成；批2 已完成 R14-07（副作用记录接服务端 API，库 v31 + `core/records/adverse_sync.dart`）、R14-08（年报关键指标趋势图，`AnnualTrendBuilder` + 年报页趋势卡）、R14-09（复查项目列表 + 首页复查倒计时，`core/notify/recheck.dart` + `features/settings/followup_page.dart`）、R14-10（给药频次联动提醒，`core/notify/medication_schedule.dart` + 设置页文案）、R14-11（Flare 评估持久化 + 摘要复制，库 v32 `flare_assessments` + `core/flare/flare_repository.dart` + `flare_summary.dart` + 预警页复制/分享）与 R14-12（就诊摘要补【患者基本信息】与【近期检查】段，`encounter_facts.dart` 的 `patientInfoLines`/`recentExamLines` + `composeVisitSummary` + 分享/复制按钮）；批3 已完成 R14-13（就诊/营养/疫苗/心理四组服务端实体 + API，`encounters`/`immunizations`/`nutrition_records`/`psych_checks` + 迁移 `1728100000000-AddRecordModules.ts` + `modules/records`）、R14-14（用药监测 + 七类变更史服务端化，`medication_changes`/`monitoring_items` 实体 + 迁移 `1728000000000-AddMedicationHistory.ts` + `modules/medication-history`）与 R14-15（解析核对队列 + 已处理清单服务端化，`parse_review_queue`/`processed_pdf_log` 实体 + 迁移 `1728200000000-AddParseReview.ts` + `modules/parse-review`；`parse.service.ts` 的 `enqueue` 在 `needsReview` 时真正写入 `awaiting_review` 并落队列，`confirm` 按 jobId 闭合队列并返回 `reviewResolved`）。批4 已完成 R14-18（相机拍照上传，`core/parse/report_capture.dart` + 录入页「拍照/选择文件」双入口，真机验证仍阻塞）、R14-19（门禁补齐：lint 基线清零、两包 tsconfig/typecheck、dart format 增量门禁）与 R14-20（小程序范围评估：本期不做，唯一切片 M1 阻塞于微信 appid）。批4 的 R14-16（检查解析服务端管线 + 图片型 OCR，`modules/exam-parse` 四文件 + `smoke:exams-parse` ok:true）与 R14-17（i18n 三态 + 简洁模式精简，`flutter test` 738 项通过）亦已完成。至此批1–批4 全部完成，仅剩批5 阻塞项（R14-21 订阅消息模板、R14-22 真机推送、R14-23）待微信 appid / Firebase 凭据与真机。

> **收口门禁复跑（2026-12-22 10:07–10:09）**：`pnpm --filter @ibd/api typecheck` 0 错误、`pnpm --filter @ibd/api build` 通过；6 个 smoke（`records` / `parse-review` / `exams` / `injections` / `exams-parse` / `medication-history`）全部 exit=0 且无 `ok:false`；`apps/mobile` 下 `flutter analyze` 2 条存量 info（`food_stool_page.dart:306`、`geo_community_page.dart:116`，与基线一致）、`flutter test` **738 项全部通过**。临时文件 `.tmp-cn-truncated.bak`、`.tmp-en-recon.md`、`.tmp-recover-scan.py` 已清理。批5 三项（R14-21/22/23）保持阻塞登记，解除条件见上表「解除条件」列。
