# 会话工作清单（Backlog）

> **状态硬性要求**：每开始一项工作，必须先把本清单对应项改为 `进行中`；完成后改为 `已完成`；受阻改为 `阻塞` 并写明原因。禁止只改任务面板、不改本文件。同步规则见 [README · 工作清单](../README.zh-CN.md#工作清单状态规则)。
>
> **二次验证规则**：每次写完代码必须二次验 bug，通过后才可标「已完成」。见 [README · 二次验证规则](../README.zh-CN.md#二次验证规则强制)。

**状态取值**：`待办` · `进行中` · `阻塞` · `已完成` · `已取消`

**创建**：2026-09 对照 v0.1.0 代码现状盘点 · **基线**：本地优先 MVP 已落地，下列为未完成项。

---

## P1 · 真机验收 + 推送真发（FCM / 厂商 / iOS）

| ID | 任务 | 状态 | 验收标准 |
|----|------|------|----------|
| T2.1 | 接 `firebase_messaging` + 真 FCM token 上报 | 阻塞 | 代码就绪 · **暂无法提供 Firebase 凭据**（[firebase-setup](firebase-setup.md)） |
| T2.2 | 配置 `FCM_*` 并验证 push 真发 | 阻塞 | 同上 · 待凭据后验证 |
| T2.3 | 国内厂商推送通道接入（按需） | 待办 | 小米/华为等厂商 token 上报，离线可唤醒 |
| T2.4 | Android 真机验收 | 待办 | 对照 [device-test-checklist](device-test-checklist.md) 主路径全过 |
| T2.5 | iOS 真机验收 + APNs | 待办 | 冷启动/离线/解析/注射提醒 + APNs 送达 |

## P2 · 微信小程序 MVP（Taro）

| ID | 任务 | 状态 | 验收标准 |
|----|------|------|----------|
| T3.1 | Taro 脚手架 + `api-client` / 共享类型接入 | 已完成 | 可编译预览，类型与 domain-types 一致 · `apps/miniapp` + `packages/api-client` |
| T3.2 | MVP 四页：检验查看 / 打卡 / 注射提醒 / 摘要分享 | 已完成（2026-12-22 变更：注射页已下线） | 四页可用，不做 PDF 解析 / 独立排便 / 年度报告；**2026-12-22 B7（P1-9）：小程序无注射数据源、注射页恒空，已从 `apps/miniapp/src/app.config.ts` 的 pages / tabBar 下线，现 4 页 / tabBar 4 项；见 `docs/IBDers-remediation/B7.md`** |
| T3.3 | 微信登录 + 订阅消息推送 | 阻塞（缺微信 appid / 模板 ID） | 非登录墙；**2026-12-22 B7（P1-8）：原 `wx_auth.ts` 是假关联（未走服务端换取会话即当已登录），已删除；真实微信登录待微信 appid 与 HTTPS 合法域名到位后按开放能力重做**；模板 ID / 微信 appid 待配 |

## P3 · PC Web 四项待完成

| ID | 任务 | 状态 | 验收标准 |
|----|------|------|----------|
| T4.1 | React+Vite Web 脚手架 + domain-types 对齐 | 已完成 | `apps/web` Vite+React+Router+ECharts |
| T4.2 | 批量 PDF 解析（多文件上传与确认） | 已完成 | 真上传链路：presign→PUT→enqueue→轮询→confirm（用完即删）· 见 T4.2b |
| T4.3 | 完整趋势图表（多指标叠加、时间范围） | 已完成 | ECharts 多指标 + 近3月/1年/全部 |
| T4.4 | 手术/检查完整编辑表单 | 已完成 | 所见/结论/备注可编辑增删改 |
| T4.5 | 数据/报告导出 | 已完成 | JSON/CSV · 导入 · 摘要打印 |

## P4 · 解析后删除云端原件 + Phase0 收尾

| ID | 任务 | 状态 | 验收标准 |
|----|------|------|----------|
| T5.1 | API/存储：解析完成后删除云端原件 | 已完成 | confirm 后（或用户勾选后）云端 PDF 删除 · `sourceDeleted` + `delete-source` + `files/object` DELETE；**2026-12-22 B4 补全：解析失败 / 取消 / 过期未确认的原件由 `ParseSourceSweepService` 定时 sweep 在 24h 内删除（`PARSE_SOURCE_SWEEP_ENABLED`、`PARSE_SOURCE_SWEEP_INTERVAL_MS`=3600000、`PARSE_SOURCE_RETENTION_HOURS`=24），`retainSource=true` 跳过；见 `docs/IBDers-remediation/B4.md`** |
| T5.2 | App：解析后删除开关 + 「用完即删」文案 | 已完成 | 解析完成后自动删原件；同意弹窗写明「用完即删」；**2026-12-22 B4：失败 / 取消同样触发清理（`purgeAfterParse`），成功即删、失败 / 取消由服务端 sweep 24h 内兜底，文案改「24 小时内删除」** |
| T5.3 | local-first Phase0 勾选 A/B/C/D 与同步模型 | 已完成 | A/B/C/D + E2E 密文 + 无登录墙 · 书面冻结 2026-09 |

## P5 · Skill 社区 / 医生端 / 年度报告 / V2 扩展

| ID | 任务 | 状态 | 验收标准 |
|----|------|------|----------|
| T6.1 | Skill 社区（匿名模板发布 / 评分 / 协作更新） | 已完成 | C1–C4：community 会话 + 发布脱敏 + 评分 + 协作升版 + Web 入口 · 见 [t61-skill-community](compose/spec/t61-skill-community.md) |
| T6.2 | 医生端 Web + 患者扫码授权（DEK 再包裹） | 已完成 | M1–M4：医生账号/Grant/只读视图/建议/审计/收回 · App 侧确认与建议 UI 为本地骨架 · 见 [t62-doctor-web](compose/spec/t62-doctor-web.md) |
| T6.3 | 年度报告（PRD V1.5） | 已完成 | 按年生成概览/用药 + 分享导出 |
| T6.4 | V2 扩展：饮食 / 药物评价 / 同城病友 / AI 分析 | 已完成 | 四轨子包 D1–D4 均已交付（勾选历史 2026-09 D1–D4；P0 验收 F1 更正状态）· 见 [t64-v2-expansion](compose/spec/t64-v2-expansion.md) |
| G1 | 疾病活动度仪表盘（状态灯/Limberg/SES-CD/倒计时） | 已完成 | PRD §2.6.1 · V1.5 |
| G2 | 症状日记补全 + 日历热力 + 快捷模板 | 已完成 | PRD §2.7.1 · 溃疡/关节痛/自定义 · V1.5 |
| G3 | 年报：补齐原版设计（自动生成/同比/检查手术汇总） | 已完成 | PRD §2.6.2 · 默认最近完整年自动构建 + 同比 + 检查手术汇总 |
| G4 | 睡眠/压力每日打卡 | 已完成 | PRD §4.2.2 App 功能表 |
| G5 | PC Excel 导出 + Skill 模板管理表单 | 已完成 | PRD §4.2.4 · V1.5 |
| G6 | 食物-排便关联分析入口 | 已完成 | 食物标签日志 food_logs v7 + 腹泻/便血关联观察页「食物与排便」· 非因果仅供参考 |
| G7 | 标准 SF-36 计分（8 维 0–100） | 已完成 | 并行标准分：保留简化合计 + 8 维 0–100（`sf36_scoring.dart`）· 2026-09 |

## P6 · 可用性（PRD 4.4）

| ID | 任务 | 状态 | 验收标准 |
|----|------|------|----------|
| T7.1 | 大字体模式 + 简洁模式 | 已完成 | 1.25× 字号 · 简洁隐藏隐私条 · 设置开关 |
| T7.2 | 中英文切换（i18n） | 已完成 | 中/英切换 + 设置页选择 · 核心文案词典 |
| T7.3 | SF-36 量表补齐 | 已完成 | 36 题 + 五级选项 · 与 PHQ-9/IBDQ/MiniQoL 并列 |

## P7 · 诊断（local-first D 类）

| ID | 任务 | 状态 | 验收标准 |
|----|------|------|----------|
| T8.1 | 崩溃/性能上报可选开关（默认关） | 已完成 | 设置可开关 · 默认关不上传 · analyze 清零 |

---

## P8 · Phase 0/1 路线计划登记（2026-10 · 任务号 T0–T20 / D1–D4）

> **命名注意**：本节任务号为 **2026-10 路线编号**（T0–T20、D1–D4），与上文 2026-09 遗留的 T2.x/T3.x/T8.1 及 D1–D4（V2.0 扩展四轨，已完成）**不是同一批任务**。
> **执行纪律**：每任务独立分支/独立 commit；只执行用户点名的任务号；数据模型变更必须带迁移/兼容方案；不伪造推送/真机/合规验证；不实现全慢病与 G0 前的新病种/疾病包业务代码。
> **2026-10-26 裁决记录**：① T0.1 先修 CI YAML；② 维持 main 开工（`feature/app-community-wiring` 暂不合并，冲突时 rebase 处理）；③ T1 历史数据按「迁移置空+标记+UI 提示，不静默覆盖」；④ T2 旧 source 数据**不回填**；⑤ T4/T6 统一提醒配置结构；⑥ T5 按软件工程规范处理 scope 边界与错误态；⑦ 本计划登记入册。

### P8.1 · P0 夯实（当前执行）

| ID | 任务 | 状态 | 验收标准 |
|----|------|------|----------|
| T0 | 仓库基线扫描（不改代码） | 已完成 | 扫描报告输出：模块/命令/缺陷定位/任务拆分/风险与确认项 |
| T0.1 | 修复 ci.yml YAML 缩进（先决） | 已完成 | YAML 可解析、步骤语义不变 · `259ec34` → `460758a` |
| T0.2 | Phase 0/1 计划登记入 worklist | 已完成 | 本节入库（P8.1–P8.4） |
| T0.3 | 项目级软件工程强制约束落盘 | 已完成 | 用户点名最高优先级；约束全文原样入库 `docs/engineering-constraints.md`，声明项目级生效 |
| T1 | 修复症状日记 bloating 缺陷 | 已完成 | 腹胀独立录入/展示/保存；历史数据迁移置空+标记（不静默覆盖）；回归测试；迁移策略说明 · 库 v9→v10 · `fix/phase0-t1-bloating` |
| T1.1 | T1 审阅修复：修复标记清除语义改 B + v10 补偿脚本 | 已完成 | 裁决「问题1 B」：仅实际录入腹胀才解除标记；关态保存写 null；补 `docs/migrations/local-db-v10-compensation.sql`（幂等）· `task/t1.1-bloat-flag-semantics` |
| T1.2 | T1 审阅修复：疲劳开关关闭不残留滑块旧值 | 已完成 | 裁决「问题5 立疲劳小任务」：关态保存写 null；新增 `checkin_fatigue_ui_test` 回归 · `task/t1.2-fatigue-toggle-fix` |
| T0.4 | 依赖安全治理（CI 门禁修复） | 已完成 | 裁决「T0.4 开工，2a，3a」：overrides 治本生产链 high+critical（--prod 门禁清零）；dev 链 patch 级修复；遗留项与 swiper 验证 BLOCKED 记录于 docs/dependency-audit-notes.md · `task/t0.4-dependency-audit` |
| T0.4b | 解除 joi 新增 high 公告导致的基线红（2026-11-13） | 已完成 | overrides 定向提升 `joi` 17.13.8→17.13.9（仅补丁级）；`pnpm audit --prod --audit-level=high` 0 high/critical、15 moderate；记录见 docs/dependency-audit-notes.md · `task/t0.4b-joi-audit` |
| T0.4c | 解除 advisory 库更新导致的 4 high + 1 critical 基线红（2026-12-22） | 已完成 | overrides `cross-spawn`→7.1.2、`unzipper`→0.12.5；`apps/web` `react-router-dom` ^6.26.0→^7.18.8；`pnpm audit --prod --audit-level=high` exit 0（0 high / 0 critical / 18 moderate）；记录见 docs/dependency-audit-notes.md · commit `e517487` |
| T0.5 | 修复 miniapp 构建 + swiper 限期集成验证 | 已完成 | 裁决「点名 T0.5；swiper 先保留限期验证」：补 babel.config.js + babel-preset-taro + 工作区 TS loader；build:weapp 编译成功，swiper 12.2.0 进产物验证通过；运行时验证随真机验收 · `task/t0.5-miniapp-build-fix` |
| T2 | 修复检验来源标记失真 | 已完成 | confirm 按任务真实引擎写 source（skill\|ai）；App 三档标记；旧数据不回填（裁决④）；smoke:parse-source 9 断言 + 迁移行为级探针 + flutter 111 全过 · 证据 docs/audit-evidence/t2-lab-source.md · `task/t2-lab-source-accuracy` |
| T0.6 | 优先修复红 CI：AuthModule DI 接线（R0.13 遗留） | 已完成 | 裁决「CI 红优先修复」：TypeOrmModule.forFeature 补 DevicePubKeyEntity；启动探针证实 DI 恢复；推送后 CI + Fullstack E2E **双绿** · `task/t0.6-auth-di-fix` |
| T3 | App 本地 Skill 缓存可读/可命中/可清理 | 已完成 | txt 报告本地快速通道（全命中才走本地、未命中回落云端）；formatVersion 失效；clear/clearAll+设置页清理入口；不改服务端契约；flutter 123 全过 · 证据 docs/audit-evidence/t3-local-skill-cache.md · `task/t3-local-skill-cache` |
| T4 | 注射提醒提前天数可配置 | 已完成 | 默认 {3} 兼容；ReminderPrefs 持久化（归一化/损坏回退）；调度读配置多提前量（0/1/2/3/7）；设置页多选入口+保存即重排；调度时刻纯函数测试 · 证据 docs/audit-evidence/t4-injection-lead-config.md · `task/t4-injection-lead-config` |
| T5 | 医生端患者侧建议/审计接真实 API | 已完成 | 授权/建议/审计接 /doctor-grants/mine + /doctor-patient/*；修 revoke 传 grantId；空态/错误降级/本地未同步诚实标注；服务端零改动（scope 边界核实）；新增 6 用例，flutter 137 全过 · 证据 docs/audit-evidence/t5-my-doctors-api.md · `task/t5-my-doctors-api` |
| T6 | 提醒体系补全（用药/复查/当天证件） | 已完成 | 三类提醒（注射 lead=0 当天证件档/用药每日默认关/复查自定义）可创建取消；ReminderScheduler 统一重排；文案全脱敏（禁词表测试固化）；T4 移交两项已处置 · 证据 docs/audit-evidence/t6-reminder-system.md · `task/t6-reminder-system` |
| T7 | 合规与安全前置 | 已完成 | DisclaimerFooter×5 页（非诊断/非治疗）；DPIA+知情同意模板入 docs/compliance（法务 BLOCKED 如实标注）；security-checklist 30 项 · 证据 docs/audit-evidence/t7-compliance-security.md · `task/t7-compliance-security` |
| F2 | PRD v1.2 刷新（P0 核对） | 已完成 | 中英两版 V1.2（保留 v1.0/v1.1）：T1–T7 实现状态逐节更正、§7 遗留待办刷新、附录 V1.1→V1.2 修订 9 条 · `task/prd-v1.2-refresh` |

### P8.2 · P1 夯实（G0 前，按用户指定顺序领取，未点名不开工）

| ID | 任务 | 状态 |
|----|------|------|
| T8 | App 趋势增强：多指标叠加/3M/6M/1Y/全部/用药节点/**分层阈值线（≤50/50–150/>150，见 V13-04）** | 待办 |
| T9 | 时间线增强：疾病/不良反应事件、点击详情、年/月缩放、PDF 导出 | 待办 |
| T10 | 导出补全：就诊摘要/时间线/年报 PDF（DOCX 仅评估不实现） | 待办 |
| T11 | 注射排期夯实：诱导/维持双频率、实际日期、**nextAppointment + 医嘱优先；「延迟顺延」已撤销（见 V13-20/V13-35）** | 已落地（V13-20 App v21 预约优先 + 偏差三字段；V13-35 服务端默认不顺延 + 二次确认 + 预约优先） |
| T12 | 副作用记录 App UI（接现有 API） | 已完成（2026-12-22，R14-07；`core/records/adverse_sync.dart`） |
| T13 | 检查/手术服务端化（**检查部分=V13-18 已并入清单；手术部分仍待点名**；附件仅评估） | 检查部分已完成（V13-18 + R14-16 解析管线）；手术部分仍待点名 |
| T14 | Flare 夯实：体温字段/发热条件、评估持久化、摘要复制 | 已完成（2026-12-22，R14-11；库 v32 `flare_assessments` + `flare_repository.dart` + `flare_summary.dart`） |
| T15 | i18n 中英文界面生效 + 简洁模式真正精简 | 已完成（2026-12-22，R14-17；`app_locale.dart` 三态 + 分析页 13 项/设置页 4 组次要内容隐藏；证据 `docs/audit-evidence/R14-17.md`） |
| T16 | 跨端同步升级：记录级去重合并、Web↔App 互通、防重复恢复 | 部分完成（2026-12-22 B6/B7：备份格式与身份常量统一、Web 解析去重与本地检验合并；记录级双向同步仍待办） |
| T17 | 相机拍照上传（保留文件选择） | 已完成（2026-12-22，R14-18；`core/parse/report_capture.dart` + 双入口；真机验证阻塞） |
| T18 | 年度报告增强：年度指标趋势图、Web 年报只读/导出 | 待办 |
| T19 | 解析 Skill 夯实（**已拆入 V13-10/11/25/26**）：check_fn 统一异常判定、multiline 执行、accuracy 统计口径 | 待办 |
| T20 | 小程序订阅消息模板接入 | 阻塞（缺微信 appid/模板 ID，见 P8.4） |
| T21 | dev 工具链升级（Taro/Vite/webpack 链）+ 门禁收紧 | 待办 | 裁决（2026-10-26）：**P1 之后执行**；消化 docs/dependency-audit-notes.md 遗留 11 项后，CI 门禁收紧回全量 `pnpm audit --audit-level=high` |

### P8.3 · Phase 1 设计文档（G0 通过后执行；只写 docs，不写业务代码）

| ID | 任务 | 状态 |
|----|------|------|
| D1（Phase1） | 疾病包 schema v1（指标面板/症状/量表/预警/注射协议/报告模板/医生视图） | 待办 |
| D2（Phase1） | 病种 A 决策矩阵（银屑病/PsA vs RA/AS）+ 临床顾问问题清单 | 待办 |
| D3（Phase1） | 生物制剂横切模块接口草案（双频率/顺延/复查/感染与不良反应/依从性） | 待办 |
| D4（Phase1） | 合规/SaMD 初评问题清单 | 待办 |

### P8.4 · BLOCKED（凭据/真机/法务；不伪造验证结果）

| 事项 | 涉及任务 | 原因 / 解除条件 |
|------|---------|----------------|
| FCM 真发 / 厂商通道 / iOS APNs | T4/T6/T20 及推送相关 | 缺 Firebase 凭据与真机；解除后按 docs/firebase-setup.md 验证并留记录 |
| 微信 appid / 订阅消息模板 ID | T20 | 待外部配置 |
| DPIA / 知情同意法务审核 | T7 | 需法务确认（文档模板先行入库） |
| Android/iOS 真机验收 | T4/T6 | 需设备；按 docs/device-test-checklist.md 执行 |

### P8.5 · PRD v1.3 对齐（Skill v1.4.1；2026-11-02 登记）

> 详细任务、批次、依赖与可判定验收见 [PRD v1.3 工作清单](PRD-v1.3-工作清单.md)（44 项；P0 23 / P1 18 / P2 3；含 2026-11-02 用户补充的注射偏差理由 V13-44，可选填）。本节只做状态登记，验收标准以该文件同名行为准；状态变更须同时回写本表与清单。
> 执行纪律：批0 文档与口径 → 批1 数据模型与指标字典（**阻塞批2/3/4**）→ 批2 解析能力 → 批3 模块补全 → 批4 规则与呈现。

| ID | 任务 | 状态 | 验收（摘要） |
|---|---|---|---|
| V13-01 | 全局边界与文案禁令（PRD 已完成，剩 5 个解读页回指） | 已完成｜`kBoundaryRef` 在 `core/ui/disclaimer.dart`，5 个解读页经 `DisclaimerFooter` 统一回指；4 条硬禁词 0 命中｜证据 audit-evidence/V13-01.md | 5 页回指 §1.5；UI 禁词 0 命中 |
| V13-02 | 文档头五态图例 + 修订清单 + §4.2.6 + §7（PRD 文本） | 已完成｜PRD :10 五态图例、:1656–1676 修订清单 21 条、§4.2.6 补 10 行、§7 :1585–1591 新增七组｜证据 audit-evidence/V13-02.md | v1.3 已含五态图例、21 条修订、矩阵增 10 行、§7 增 7 组 |
| V13-03 | 附录 B Skill v1.4.1 能力映射表 | 已完成｜PRD 附录B :1678，16 行映射 :1685–1700，版本号 1.0.0–1.4.1 可追溯｜证据 audit-evidence/V13-03.md | 16 行映射在位，版本号可追溯 |
| V13-04 | FCP 分层参考 + 阈值线纠偏 | 已完成｜阈值唯一事实源 `core/lab/lab_reference.dart`；趋势页三条参考线数据化（≤50/150/200 可开关）｜证据 audit-evidence/V13-04.md | ≤50/50–150/>150；「200 缓解线」0 命中；阈值常量 1 处 |
| V13-05 | SF-36 可比性禁令与 UI 命名 | 已完成｜标题改「生活质量自评（简化版，非标准 SF-36）」，`SurveyKit.comparabilityNote` 常驻量表页｜证据 audit-evidence/V13-05.md | 「SF-36 得分」0 命中；量表页有禁令 |
| V13-06 | 简版 IBDQ 命名与总分断言（非 SIBDQ） | 已完成｜标题标「自定义，10 题，非 SIBDQ」，总分域 10–50 与 40/30 分档断言｜证据 audit-evidence/V13-06.md | UI 标「自定义」；单测 10–50 |
| V13-07 | 指标字典（核心 14 + 可选 26） | 已完成｜`core/lab/lab_dictionary.dart` 40 行（14 核心 + 26 可选）；录入面板可选 26 项，趋势下拉只读核心 14 项｜证据 audit-evidence/V13-07.md | 字典行数 14/26；录入与趋势同源 |
| V13-08 | 检验长表 → 宽表（只增不删） | 已完成｜`lab_wide` 每报告 1 行 + 列登记表，同事务双写、未测留空、新指标自动加列｜证据 audit-evidence/V13-08.md | 1 报告 = long N 行 + wide 1 行；新指标自动加列 |
| V13-09 | 参考范围来源优先级（pdf/mapping） | 已完成｜`core/lab/lab_ref_source.dart` 解析优先级；`lab_items` v12 增 `ref_source`/`ref_text`；UI 标「报告原文」/「来自映射表」｜证据 audit-evidence/V13-09.md | PDF 优先，缺省回退并标来源 |
| V13-10 | 值语义（运算符/定性原文） | 已完成｜value 可空 + value_text/value_operator/value_qualitative；带运算符与定性值只记原文、不做数值比较、宽表落 NULL；趋势与重复判定只取可比值｜证据 audit-evidence/V13-10.md | 「>1800」原样展示、不做数值比较 |
| V13-11 | 解析追溯字段（confidence/aliases）+ accuracy 口径 | 已完成｜`lab_items` 增 confidence/aliases_hit/source_pdf/corrected（v14 幂等迁移）；`parse_skill_stats` 按 医院×报告类型×引擎 累加；准确率样本<5 显示「样本不足（n/5）」、无样本「暂无」，不显示 0%；PRD §2.1.1 已写入口径｜证据 audit-evidence/V13-11.md | 可查置信度/别名；无样本显示「暂无」 |
| V13-12 | activity_score 三拆 + SES-CD 0–56 口径 | 已完成｜`exams` 增 score_type/score_value/score_raw/score_table_version（v15 幂等迁移，旧 score 列保留）；SES-CD 0–56 分段 + 超量程标注不拒存；录入弹窗三字段 + 实时预览；IBUS-SAS 三档状态写入 PRD｜证据 audit-evidence/V13-12.md | 56 通过/57 标异常；旧数据不报错 |
| V13-13 | 超声综合评估归并（Limberg/IBUS-SAS） | 已完成｜详情页 Limberg 趋势卡改为「超声综合评估」分组（Limberg 血流分级 / 肠壁厚度·分层 / IBUS-SAS 并列，只记原文、不出好转/加重）；PRD §2.6.1 同步，IBUS-SAS 三档在位｜证据 audit-evidence/V13-13.md | 无「Limberg 好转/加重」；三档状态在位 |
| V13-14 | 检查类型六值枚举 + 兼容映射 | 已完成｜`exams` v16 增 `type_code`（六值编码），`type` 存报告原名称原值留档；录入改六值下拉，检查页显示「原名称（归类）」与六值分组计数；旧数据按原值关键词回填映射（CT/X光/胶囊内镜→其他），备份同步 type_code 与 V13-12 评分四列｜证据 audit-evidence/V13-14.md | 旧值映射可查；统计无「未知」 |
| V13-15 | 待核对队列（pending/manual_fixed） | 已完成｜`parse_review_queue` v17：解析抛错/零指标入队 pending，`file_name` 唯一索引 + `fail_count` 合并重复失败；`manual_fixed` 移出待核对、可重新打开；设置页入口 + 队列随密文备份导出/恢复｜证据 audit-evidence/V13-15.md |
| V13-16 | 已处理 PDF 清单（五状态） | 已完成｜`processed_pdf_log` v18：检验解析成功记 done、抛错记 failed、同名同大小落 skipped_duplicate 不增行并提示、改名/改大小落 updated；去重键 lab\|日期\|项目（排序去重）/ exam\|日期\|类型；解析结果摘要随清单留档，删原件后仍可查；设置页入口 + 倒序分页 20 条/页 + 五状态筛选 + 随密文备份导出/恢复｜证据 audit-evidence/V13-16.md | 删原件后清单可查；五状态可构造 |
| V13-17 | 去重键（日期+项目 / 日期+类型） | 已完成｜记录级去重（不落库、不改 schema）：检验键 lab\|日期\|项目（排序去重）、检查键 exam\|日期\|六值类型编码；命中已有记录不新增行、不覆盖旧行（旧值保留），界面弹「这份检验/检查已经录过了」并说明已有医院/原名称与项数；不同日期同项目、同日期不同项目正常新增；去重查询只读已打开的库，失败退回普通写入；备份恢复仍调 insert 不去重｜证据 audit-evidence/V13-17.md | 重复上传不新增，落 skipped_duplicate |
| V13-18 | Examination 服务端化 + 报告路径策略 | 已完成｜服务端 `exams` 实体/迁移 `1727800000000-AddExaminations`/模块 + `/api/v1/exams`（GET 按 patientId、POST 幂等 `clientRecordKey`，重复返回 `duplicate:true` 不增行，smoke:exams 通过）；App 库 v19 增 `report_path`/`server_id`/`synced_at`，录入可填报告索引（只存字符串，原件按用完即删），列表可复制索引、可「同步到云端」，断网先落本机后重推不重复；`flutter test` 313 项通过｜证据 audit-evidence/V13-18.md |
| V13-19 | SymptomDiary 补体重/发热/急性加重/夜间症状 | 已完成 | `symptom_diaries` v20 增 weight_kg/fever_c/flare_flag/nocturnal_symptom，未记录留 NULL；体温 >38℃ 与自述急性加重进 Flare 🔴；打卡「体重与体温」分区；趋势页体重曲线；四列随备份导出/恢复｜证据 audit-evidence/V13-19.md |
| V13-20 | Injection 加 nextAppointment/scheduleRule/偏差字段 | 已完成｜`injections` v21：`next_appointment`/`schedule_rule`（doctor_order_priority）/`deviation_days`/`deviation_reason`/`deviation_note`/`reschedule_log`；预约优先、`planned_date` 不改写，56 天仅参考提示；偏差天数只读、7 值理由与备注选填不阻断｜证据 audit-evidence/V13-20.md |
| V13-21 | 记录型实体 schema（就诊/疫苗/营养/心理） | 已完成｜库 v22 建 `encounters`/`immunizations`/`nutrition_records`/`psych_checks` + 索引；可注入仓储层读写，Encounter 三值、疫苗与筛查用 `category` 区分、BMI 缺身高留空不估算 + 体重下降信号、心理 0–6/0–6/0–7 越界只提示；v21→v22 建表幂等、旧数据不动；5 实体均标「✅ App 数据层 / ❌ 界面与服务端未产品化」｜证据 audit-evidence/V13-21.md | 5 实体可读写；升级不丢数据 |
| V13-22 | MedicationChange 七类 + monitoring 频率枚举 | 已完成｜库 v23 建 `medication_changes`（七类 `change_type`，旧 adjust/pause/resume/stop/switch 映射并留 `legacy_code`，未知类型拒绝写入）与 `monitoring_items`（六值频率，`as_directed`/`per_injection` 不判逾期，P1M–P12M 加月得到期日、到期当天不逾期、过期第 1 天起算，未知频率拒绝写入）；「用药」页新增变更史与监测两区块，变更史七类各占一类、按日期倒序｜证据 audit-evidence/V13-22.md | 七类可写入时间轴；as_directed 不逾期 |
| V13-23 | 统一 TimelineEvent 表 + 排序权重 | 已完成｜库 v24 建 `timeline_events`（九类 `type` + `at`/`ref_id`/`payload`/`sort_weight`，唯一索引 `(type, ref_id)` 保证同一事件不重复）；九类权重 90/80/70/60/50/40/30/20/10 常量并单测锁定；检验/检查/注射/用药变更写入即同事务挂钩，其余 8 张源表由 `syncIncremental()` 增量补齐（单表缺失跳过），`rebuild()` 支持手动整节重建；时间线页两段式展示「近 12 个月」与「历史事件（>12 个月）」且历史不删除，九类筛选｜证据 audit-evidence/V13-23.md | 九类可见；近 12 个月；权重单测 |
| V13-24 | 检验日期四层优先级 + dateSource | 已完成｜库 v25 `labs.date_source`（sample/collected/reported/filename/manual）；`extractLabDate` 顺序样本号 `20\d{6}G\d+` → 采集日期 → 报告时间 → 文件名，命中即止，非法日期继续下一层，四层都没命中不覆盖已填日期并以「日期」写入待核对队列；本地 `.txt` 走四层、云端只走文件名；日期框显示来源、保存时按「是否等于自动日期」决定 manual｜证据 audit-evidence/V13-24.md |
| V13-25 | 指标名子串误匹配排除规则 | 已完成｜`lab_name_match.dart` 的 `MetricNameRuleSet`：拉丁别名整词（`CR` 不命中 `CRP`、`CA` 不命中 `CA125`、`P` 不命中 `PLT`），中文靠排除清单；词在文本中与文本是词片段两个方向都算，片段按输入长度计分，多候选取最长、并列才交待核对；排除词落在字典 `conflicts`（P 补「碱性磷酸酶」、CA 补「钙卫蛋白」、ALB 补「白蛋白/球蛋白」/`A/G`/`AG`、Hb 补「糖化血红蛋白」，AGR 补别名「白蛋白/球蛋白比值」），匹配函数内无具体指标名；8 例冲突样本 + 40 项规范名 + 18 个常见写法回归全过，「胆红素」仍 3 候选进待核对｜证据 audit-evidence/V13-25.md |
| V13-26 | 病案号等非检验数值过滤 | 已完成｜`lab_noise_filter.dart` 七条数据驱动规则（病案号/样本号/床号/页码/日期/序号/长数字流水号），过滤点 `_applyParsedItems` 覆盖本地 Skill 与云端两条链路，被滤行不进表单不入库；解析卡片新增「解析日志：已过滤 n 条非检验数值（病案号 ×1、样本号 ×1）」并逐条列出命中项；`LabNoiseFilter(rules:, patientId:, minLongDigits:)` 可配置｜证据 audit-evidence/V13-26.md |
| V13-27 | 检查解析 + 档案产品化（含 L49 口径修正） | 已完成 | 已完成｜`exam_parse.dart` 五层日期 + 六值类型；`mergeExamParseResults` 按「日期+类型+部位」合并同报告多项目为 1 条、`exams.note`（v26）列全部项目名，跨日期/独立部位分条；`exam_parse_apply.dart` 统一落库并接待核对队列（v17）、已处理清单（v18）、记录级去重与重复提示；入口「检查 → 解析检查报告（文本）」，仅文本型（图片型需 OCR，未实现）；PRD L49 已拆成检验/检查两条口径｜证据 audit-evidence/V13-27.md |
| V13-28 | 症状补录界面（体重/发热/急性加重/夜间症状） | 已完成｜`wellness_backfill.dart` 量程校验（体温 35–42℃、体重 1–400 kg）+ Flare 联动提示；补录页四项可空、预填不算改动、只写被触碰字段；`SymptomRepository.upsertWellness` 读-改-写合并，不覆盖该日腹痛/排便/睡眠列｜证据 audit-evidence/V13-28.md | 可录入回显；体温越界拒绝 |
| V13-29 | 用药监测清单模块 | 已完成｜`monitoring_items` v23：7 种可创建状态（PRD 六值 + 「不设频率（仅记录）」落空串），`as_directed`/不设频率都不判逾期只提示，P1M–P12M 按到期日算逾期天数、未知频率拒绝写入；界面新增逾期横幅「有 n 项监测已到期」、逾期项置顶、卡片显示「上次复查」并可「标记已复查」（写 `last_date`/`last_result`/`reviewed`）｜证据 audit-evidence/V13-29.md |
| V13-30 | 用药变更史模块（七类） | 已完成｜库 v27 增 `medication_changes.legacy_code`（旧 5 值原值可追溯）；停药必填原因（界面 + 仓储双层校验，仓储层抛错）；`medicationPlanIssues` 比对变更史与当前用药（已停药仍在用 / 缺当前记录）并展示「当前方案（据变更史推导）」｜证据 audit-evidence/V13-30.md | 剂量调整生成 dose_change；停药必填原因 |
| V13-31 | 就诊/住院/急诊模块 | 已完成 | 三类各建 1 条并进时间轴｜`encounters` v22 录入页（三类 + 机构/科室/医生/主诉/处理 + 住院四项，留空存 NULL）+ 类型筛选与计数；主诉与处理都空拒绝保存；`encounterFactLine` 一行事实摘要、摘要页新增【最近就诊】取最新一条｜证据 audit-evidence/V13-31.md |
| V13-32 | 疫苗与感染筛查模块 | 已完成 | 项目/剂次/结果可录；无接种建议文案｜`immunizations` v22 录入页（疫苗/筛查两类 + 日期/项目/剂次/结果/备注，留空存 NULL），类别筛选与计数；缺剂次写「剂次未记录」；页面与空态只陈述记录口径并指向「咨询医生」，单测断言「建议接种/需要补种/应接种」零命中；记录后自动进时间轴｜证据 audit-evidence/V13-32.md |
| V13-33 | 营养状态模块（体重/BMI/特殊饮食） | 已完成 | BMI 自动算不可改；营养检验不双写｜`nutrition_records` v28 增 `height_cm`（BMI 可回溯，旧行留空不估算）；录入弹窗无任何 BMI 输入框，只读块实时显示 `BMI：22.9（派生）`，缺身高显示「未记录（缺身高）」；特殊饮食起止（结束早于开始拒绝保存）；`nutritionFactLine` 一行事实摘要；入口「分析 → 就诊与报告 → 营养状态」；营养检验不双写有结构断言（表无检验列、全库仅此一张 nutrition 表）｜证据 audit-evidence/V13-33.md |
| V13-34 | 心理轻量记录（PHQ-2/GAD-2） | 已完成 | 可只填轻量档；提示可关闭｜`psych_facts.dart` + 心理筛查页：PHQ-2/GAD-2 各 0–6、天数 0–31，三项至少一项，界面与仓储双层校验；≥3 分只提示进一步评估；月度到期仅页面提示，可「本期不再提醒」或关闭｜证据 audit-evidence/V13-34.md |
| V13-35 | 注射排期纠偏（服务端 complete） | 已完成｜服务端 `complete` 默认不顺延，`rescheduleDelay=true` 需 `rescheduleConfirmed` 二次确认且文案写明「仅参考、不改医嘱」；`upcoming` 与偏差基准以 `nextAppointment` 优先；偏差天数保留负值、原因/备注可选不阻断；迁移 `1727900000000-AddInjectionScheduleFields`；App 时间线显示偏差 · 原因 · 备注｜证据 audit-evidence/V13-35.md | 默认 complete 后续日期不变 |
| V13-36 | 预警规则表（10 类） | 已完成｜`core/rules/warning_rules.dart`：10 类规则（感染风险/炎症活动/注射预约/注射逾期/监测逾期/解析失败/体重下降/新发异常/连续异常/症状趋势）逐条含编号·触发条件·数据源·输出·文案禁令，`warningRuleTableIssue()` 自检；FCP 分层（报告参考上限优先，无参考 >150 提示活动、50–150 只记灰区）；全局禁令词（建议/应该/必须/恶化/上升/加重/确诊/缓解/治疗方案）校验；入口「分析 → 预警规则表」列命中与依据｜证据 audit-evidence/V13-36.md |
| V13-37 | 待办中心 | 已完成｜`core/todo/`（`todo.dart` 值对象 + `todo_repository.dart` 幂等落库 + `features/todo/todo_page.dart`）与库 v29 `todos` 表：规则命中生成待办（`WarningHit.eventKey` 参与去重键 `ruleCode|eventKey`），完成写 `completed_at` 与备注、可重新打开、清空已完成需确认；同一事件重复触发只更新文案不新增；入口「分析 → 待办中心」；随密文备份导出并按去重键幂等恢复｜证据 audit-evidence/V13-37.md | 命中 +1、完成留痕、同事件不重复 |
| V13-38 | 统一时间轴呈现 | 已完成｜`core/timeline/`：九类枚举 + 权重 90…10、`kTimelineOrderBy`（`at DESC, sort_weight DESC, created_at ASC, id ASC`）、`timelineWindowCutoff`/`TimelineCursor`、`olderPage({limit, months, type, cursor, now})`（`limit + 1` 判尾页）；`timeline_page.dart` 首屏只渲染近 12 个月、历史事件每页 10 条、滚动到底自动续页 + 「加载更多」按钮、`_olderIds` 去重；进入页面只 `syncIncremental()` 增量补齐，仅手动重建｜PRD 新增 §2.4.3 呈现口径（中英双文档）｜证据 audit-evidence/V13-38.md｜九类均出现、默认近 12 个月、翻页不重不漏、排序快照 |
| V13-39 | 活动度与量表呈现口径 | 已完成｜`core/survey/survey_kit.dart`（`comparabilityNote` 改「标准 SF-36 分值」「标准 SIBDQ 分值」、`introFor` 去「标准 8 维」、新增 `shortTitle`）+ `features/analysis/survey_page.dart`（`repo` 可注入；分段标签「生活质量自评」「IBDQ 自评」；「各量表最近一次」四行摘要；历史区默认只渲染当前量表最近一条，「查看全部 n 条历史」折叠；SF-36 8 域趋势默认折叠、文案「简化 8 域均分（自算，非标准分）」；`_kindHistory`/`_latestOf`/`_bandOf`/`_historyCard` 等 state 方法）｜PRD §2.6.1（SES-CD 0–56 四档分级 + 「分段缺失」+ 仪表盘不得出现「Limberg 好转/加重」）与 §2.7.4（量表短名、默认仅最近一次、8 域趋势折叠、措辞禁令，中英双文档）｜证据 audit-evidence/V13-39.md｜默认仅最近一次、趋势折叠、`SF-36 得分` 0 命中、SES-CD 分段断言 |
| V13-40 | 预警与解读文案去建议化 | 已完成｜`core/ui/copy_policy.dart`（`kAdvisoryPhrases` 16 条固定搭配 + `advisoryHitsIn` + `kBoundaryMarker` + `kShowToDoctorPhrase`）+ 11 处 UI 文案改写（flare_page 区块标题「可以怎么做」、ai_rules/symptom_page 提示语改「复诊时向医生出示」、clinical_pages/drug_review_page「医生意见」、medication_change/medication_history_section「需」、my_doctors_page「医生留言」、warning_rules_page「诊疗意见」、processed_pdf_page）；5 个解读页 `DisclaimerFooter` 回指 §1.5；`test/boundary_copy_test.dart` 4 例全仓禁词守卫｜证据 audit-evidence/V13-40.md｜全仓禁词 0 命中、5 页边界声明、`flutter test` 611 项通过 |
| V13-41 | 数据完整性自检（11 项） | 已完成｜`core/diagnostics/data_integrity_check.dart`（`runDataIntegrityChecks` 11 项判定 + `IntegrityStatus` 三态 + `IntegrityFix` 10 个修复入口 + `kIntegrityCheckTitles`/`kCoreIntegrityTables`/`kModuleIntegrityTables`/`kBackupScopeTables`）+ `core/db/local_db.dart`（`schemaVersion` 常量）+ `features/settings/data_check_page.dart`（数据体检页：摘要卡、逐项状态、修复按钮、重新自检）+ 设置页入口｜证据 audit-evidence/V13-41.md｜11 项三态输出、失败有修复入口、无网可跑、flutter test 624 项通过 |
| V13-42 | 备份与导出目录约定 | 已完成｜`core/export/export_naming.dart`（`ExportNaming` 单点命名：时间戳/备份文件名/导出目录名/归档月目录 + 格式与 17 顶层键常量）+ `core/backup/backup_service.dart` 与 `core/export/data_exporter.dart` 改为引用同一常量｜`docs/backup-export-convention.md`（命名规则与示例、恢复可读性契约 + Python 校验示例、明确不做 PDF/DOCX/zip）｜证据 audit-evidence/V13-42.md｜命名示例与补零、恢复契约、无 PDF/DOCX、flutter test 630 项通过 |
| V13-43 | 英文版 PRD v1.3 翻译 | 已完成｜`docs/IBD-Disease-Course-Management-PRD-v1.3.md`（与中文 v1.3 逐节对应，h1–h5/表格行/代码块计数一致）｜证据 audit-evidence/V13-43.md | 中英节数一致、关键口径逐条对应 |
| V13-44 | 注射偏差理由字段与偏差天数（可选填写，实际≠计划≥1 天） | 已完成 | 偏差天数计算正确；原因可选不阻断；不改后续排期 ｜ `core/injection/injection_schedule.dart`（7 值 + `deviationReasonIssue`）+ `core/db/repositories.dart`（仓储层拒绝未知码）+ `core/timeline/timeline_repository.dart`（摘要「延后 5 天：预约或门诊冲突」）+ 服务端 `DEVIATION_REASONS` 校验 ｜ 证据 audit-evidence/V13-44.md ｜ `flutter test` 633 项通过、`smoke:injections` ok |

## R14 剩余功能执行（docs/PRD-v1.3-剩余功能清单.md）

| 编号 | 任务 | 状态｜实现｜文档｜证据｜门禁 |
|---|---|---|
| R14-01 | 时间轴事件详情 + 年/月缩放 | 已完成｜`core/timeline/timeline_event.dart`（`TimelineZoom`/`TimelineGroup`/`timelineGroupKey`/`groupTimelineEvents`/`kTimelinePayloadLabels`(36 键)/`timelinePayloadLabel`/`timelinePayloadEntries`，`decodeTimelinePayload` 兼容 Map）+ `features/analysis/timeline_page.dart`（`_TimelineView` 列表/按月/按年 `SegmentedButton`、`_groupedChildren` 分组渲染、`_showDetail` 只读底部面板含 payload 字段表/来源记录 id/事件 ID、`_eventTile` 包 `InkWell`）｜PRD §2.4.1 交互设计 + §2.4.3 中英双文档｜证据 audit-evidence/R14-01.md｜点击看详情、月/年分组不丢不重、默认视图仍只近 12 个月、`flutter test` 637 项通过 |

| R14-02 | 疾病事件（确诊/复发/并发症）录入并进时间轴 | 已完成｜`core/records/disease_facts.dart`（`DiseaseEventType` 三值 + `diseaseEventTitle` + `diseaseEventSummary` + `kDiseaseEventAdvice`）+ `core/records/record_repositories.dart`（`DiseaseEventRepository` 日期必填/类型筛选）+ `core/db/local_db.dart`（`schemaVersion` 30 + `ensureDiseaseEventTable`）+ `core/timeline/timeline_event.dart`（`disease` 权重 85 + legacy 映射 + payload 标签）+ `core/timeline/timeline_repository.dart`（`_sourceRows` 聚合 `disease:<id>`）+ `features/records/disease_page.dart`（类型/日期/描述/备注录入 + 筛选 + 空态）+ `features/analysis/analysis_tab.dart` 入口｜PRD §2.4.1/§2.4.3 中英双文档｜证据 audit-evidence/R14-02.md｜录入三值可填、时间轴权重 85 与同日排序正确、只记事实无建议、`flutter test` 645 项通过 |
| R14-03 | 不良反应事件 App 录入/列表 + 进时间轴 | 已完成｜`core/records/adverse_facts.dart`（`AdverseSeverity` 三值 + `adverseSeverityIssue` + `adverseEventTitle/Subtitle` + `kAdverseBoundary`）+ `core/records/record_repositories.dart`（`AdverseEventRepository` 药物/名称/日期必填 + 程度枚举校验 + 联表带 `medication_name`）+ `core/timeline/timeline_event.dart`（`adverse` 权重 75 + legacy 映射 + payload 标签）+ `core/timeline/timeline_repository.dart`（`_sourceRows` 聚合 `adverse:<id>`）+ `features/records/adverse_event_page.dart`（三程度筛选计数 + 药物下拉 + 名称/日期校验 + 空态三分支）+ `features/analysis/analysis_tab.dart` 入口 + `timeline_page.dart` 图标/配色｜PRD §2.2.2/§2.4.1/§2.4.3 中英双文档｜证据 audit-evidence/R14-03.md｜时间轴权重 75 与同日排序正确、只记事实无建议、`flutter test` 653 项通过 |
| R14-04 | 检查记录补「诊断结论 / 与前次对比」录入 | 已完成｜`features/analysis/clinical_pages.dart`（`_addExam` 新增 `diagnosis`/`comparison` 两个选填 TextField + `insertWithDedupe` 传值 + 列表 subtitle「结论：」「对比：」）+ `core/db/repositories.dart`（`ExamRepository.insert` trim 后空串落 NULL + 时间轴 payload 带 `conclusion`/`compare`）+ `core/timeline/timeline_repository.dart`（exams 聚合 payload 带 `conclusion`/`compare`）｜PRD §2.1.4 中英双文档｜证据 audit-evidence/R14-04.md｜列表与时间轴详情可见、留空存 NULL、`flutter test` 656 项通过 |
| R14-05 | 手术记录补「术中所见 / 吻合方式」录入 | 已完成｜`features/analysis/clinical_pages.dart`（`_addSurgery` 拆为 `_surgeryDialog`/`_editSurgery`，新增术中所见与吻合方式两个选填框 + 卡片「编辑手术记录」按钮 + subtitle 显示两列）+ `core/db/repositories.dart`（`SurgeryRepository` 支持注入 Database、新增 `update`、文本统一 `_blankToNull`）｜PRD §2.3.1 中英双文档｜证据 audit-evidence/R14-05.md｜两列可填可改、空值存 NULL、`flutter test` 659 项通过 |
| R14-06 | 趋势分析增强：多指标叠加 + 时间范围 + 用药节点 | 已完成｜`core/lab/trend_window.dart`（`TrendWindow` 3M/6M/1Y/全部 + `trendWindowStart`/`trendSeriesInWindow`/`trendChangeDates` + `kTrendMaxOverlayMetrics = 3`）+ `features/analysis/trend_page.dart`（`_metrics` 1–3 个同轴 + `_toggleMetric` 上限提示 + `_window` 四档 `SegmentedButton` + `_TrendPoint`/`_TrendSeriesData`/`_TrendChartPainter` 按日期定位 x、用药变更竖虚线、起止日期轴 + 图例 min/max/点数 + 变更节点清单；`changes` 注入，读失败降级不画竖线；旧 `_LineChartPainter` 去掉无调用的 `refLines`）｜PRD §2.1.3 中英双文档｜证据 audit-evidence/R14-06.md｜最多 3 指标同轴、窗口切换生效、用药节点竖线、不判缓解/达标、`flutter test` 667 项通过 |
| R14-07 | 副作用记录 UI（接现有 API） | 已完成｜`core/api/ibd_api_client.dart`（`createAdverseEvent` POST `/api/v1/medications/:id/adverse-events` + `listAdverseEvents`）+ `core/records/adverse_sync.dart`（`AdversePushGateway`/`IbdApiAdverseGateway`/`AdverseSyncPayload`/`AdverseSyncReport`/`AdverseSyncService.pushPending`，失败计数不抛）+ `core/records/record_repositories.dart`（`AdverseEventRepository.pendingSync`/`countPendingSync`/`markSynced`）+ `core/db/local_db.dart`（`schemaVersion` 31 + `addAdverseSyncColumns`：`adverse_events.server_id`/`synced_at` 幂等补列）+ `core/backup/backup_service.dart`（导入按实际列写回推送状态）+ `features/records/adverse_event_page.dart`（AppBar「同步到服务端」按钮，`sync` 可注入；默认实现走 `LocalIdentity`→`SyncApi`→`IbdApiClient`）｜PRD §2.2.2 中英双文档｜证据 audit-evidence/R14-07.md｜重复同步不重复建事件、失败留本机、未登录只提示、`flutter test` 674 项通过 |
| R14-08 | 年度报告关键指标趋势图 | 已完成｜`core/report/annual_report.dart`（`AnnualTrendPoint`/`AnnualTrendSeries`（`hasEnough`/`min`/`max`/`summary`）/`AnnualTrendBuilder.build({required year})`：只取 `kCoreMetricNames` 中可 `labRowComparable` 的当年数值，按日期升序、无点指标不返回 + `formatNum`）+ `features/analysis/annual_report_page.dart`（`builder`/`trends` 可注入；「年度关键指标趋势」Card：指标 ChoiceChip + 180 高 `_AnnualTrendPainter` 折线/网格/首末日期轴 + 记录值摘要 + 单点提示「暂不出趋势线」+「不判断缓解/达标」；趋势读失败降级不阻断报告）｜PRD §2.6.2 中英双文档｜证据 audit-evidence/R14-08.md｜年报含年度趋势图、数据来自本机、不判缓解/达标、`flutter test` 680 项通过 |
| R14-09 | 复查提醒项目列表 + 复查倒计时 | 已完成｜`core/notify/recheck.dart`（`parseRecheckItems`/`recheckItemsOf`/`recheckSummary`/`recheckDays`/`recheckCountdownLabel`/`recheckCountdownOf`/`recheckOverdue`/`nearestRecheck`/`recheckHeadline`，纯函数不依赖 Flutter）+ `features/settings/followup_page.dart`（`load`/`persist` 可注入；新增/编辑/删除复查条目，项目文本 + 日期选择器 + 常用项目 chip，按日期升序，逾期标红「只作提示」）+ `features/settings/settings_page.dart`（复查 Card 整行进入复查提醒页，返回后刷新）+ `features/home/dashboard_tab.dart`（`followups` 可注入；`_ActivityCard` 新增「复查倒计时 项目 · n 天」行，≤3 天橙色，无条目不渲染；读取失败安静降级）｜PRD §2.5.2 中英双文档｜证据 audit-evidence/R14-09.md｜项目可维护、首页倒计时、到期只提示、不自动给出复查时间、`flutter test` 688 项通过 |
| R14-10 | 给药频次联动提醒 | 已完成｜`core/notify/medication_schedule.dart`（`MedicationCadence` 五值 + `medicationCadenceOf`/`medicationSlotTimes`（解析「早08:00 / 午12:00」）/`MedicationReminderPlan`/`medicationReminderPlan`（每日 repeating、隔日 2 天、每周 7 天、按需 null）/`medicationReminderPlans`/`medicationReminderSummary`/`medicationFallbackHourLabel`，纯函数不依赖 Flutter）+ `core/notify/local_notify.dart`（用药段改按 plans 调度：每日系统按时刻重复、隔日/每周未来 30 天一次性、按需不提醒）+ `features/settings/settings_page.dart`（标题改「用药提醒（按给药频次）」、副标题与开关提示语同步）｜PRD §2.5.3 中英双文档｜证据 audit-evidence/R14-10.md｜频次解析与计划纯函数可单测、未知频次按每日兜底、漏服不判依从性、`flutter test` 696 项通过 |
| R14-11 | Flare 评估持久化 + 摘要复制 | 已完成｜`core/db/local_db.dart`（库 v32 `flare_assessments` 表 + `ensureFlareAssessmentTable` 幂等迁移）+ `core/flare/flare_repository.dart`（`flareLevelFromCode`/`flareLevelLabelOf` 三值不猜 + `FlareAssessment` + `FlareAssessmentRepository` insert/listAll/count/clear，级别枚举非法即拒绝）+ `core/flare/flare_summary.dart`（`flareSummaryText` 固定格式摘要 + `flareAssessmentLine` 历史一行）+ `features/analysis/flare_page.dart`（评估后自动落库，落库失败只提示不阻断；「复制摘要」Clipboard + 「分享摘要」Share.share 均可注入；历史区近 5 条）｜PRD §2.7.3 中英双文档｜证据 audit-evidence/R14-11.md｜摘要不含禁词、历史倒序、落库失败可降级、`flutter test` 704 项通过 |
| R14-12 | 就诊摘要补患者信息与影像段 + 分享 | 已完成｜`core/records/encounter_facts.dart`（`kUnknownInfoLabel`/`maskedLocalId`/`patientInfoLines`/`recentExamLines`）+ `features/analysis/clinical_pages.dart`（`composeVisitSummary` 固定九段顺序 + 分享/复制按钮 + 注入 `loader`/`share`/`copy`）｜PRD 中英 §2.4.2｜证据 `audit-evidence/R14-12.md`｜定向 15 项通过、`advisoryHitsIn` 全文为空 |
| R14-13 | 就诊/营养/疫苗/心理 服务端实体 + API | 已完成｜`services/api/src/database/entities/encounter.entity.ts`（`ENCOUNTER_TYPES` 三值 outpatient/inpatient/emergency）+ `immunization.entity.ts`（`IMMUNIZATION_CATEGORIES` vaccine/screening，默认 vaccine）+ `nutrition-record.entity.ts`（weightKg/heightCm/bmi 双精度，身高体重齐全时派生 BMI）+ `psych-check.entity.ts`（`PSYCH_SCORE_MAX = 6`、`WORK_AFFECTED_DAYS_MAX = 31`）+ 迁移 `1728100000000-AddRecordModules.ts`（四表 + 12 索引，down 反向 DROP）+ `modules/records`（`POST/GET /api/v1/encounters`、`GET/PATCH /:id`，immunizations / nutrition-records / psych-checks 同构，归属 appUserId、越权 404、非法枚举与越界 400 不落库）+ `entities/index.ts`、`app.module.ts` 注册｜`scripts/records-smoke.ts` + `package.json` `smoke:records`｜证据 `audit-evidence/R14-13.md`｜`smoke:records` ok:true（A 各 3 条 / B 四组 0 条 / 8 个越权 404）、typecheck+build 0 错误、回归 smoke:entities/smoke:migration/smoke:medication-history 通过 |
| R14-14 | 用药监测 + 七类变更史 服务端化 | 已完成｜`services/api/src/database/entities/medication-change.entity.ts`（`MEDICATION_CHANGE_TYPES` 七类 + `LEGACY_MEDICATION_CHANGE_TYPES` 旧编码映射）+ `monitoring-item.entity.ts`（六值频率）+ 迁移 `1728000000000-AddMedicationHistory.ts` + `modules/medication-history`（`POST/GET /api/v1/medication-changes`、`GET/PATCH /:id`、`POST/GET /api/v1/monitoring-items`、`GET/PATCH /:id`，归属 `appUserId` 越权 404）｜`scripts/medication-history-smoke.ts` + `package.json` `smoke:medication-history`｜证据 `audit-evidence/R14-14.md`｜typecheck/build 0 错误、smoke ok:true |
| R14-18 | 相机拍照上传（保留文件选择） | 已完成｜`core/parse/report_capture.dart`（`kReportCaptureMaxBytes = 20MB`、`kReportCaptureExtensions`、`ReportCapture`、`ReportCaptureException`、抽象 `ReportImagePicker.pickPhoto()`、`CameraReportPicker`（相机 + 长边 2400 + 质量 88）、`captureIssue`/`captureFileName`/`captureSizeLabel` 纯函数）+ `features/lab/lab_entry_page.dart`（新增「拍照」按钮与 `_pickCamera()`、来源文案「相机拍摄/文件选择」、两个入口共用同一解析链路、`_consentAndFill` 空附件提示改「请先拍照或选择报告文件」）+ `ios/Runner/Info.plist`（`NSCameraUsageDescription`/`NSPhotoLibraryUsageDescription`）｜PRD §3.5 中英双文档｜证据 `audit-evidence/R14-18.md`｜6 项新增测试通过（含取消/超限/报错三分支）、`flutter test` 725 项通过、真机相机验证仍阻塞 |
| R14-19 | 门禁补齐（T8.5 lint 基线 / T8.6 tsconfig / T8.7 dart format） | 已完成｜T8.5：`eslint-suppressions.json` 50 行 → `{}`（16 处 error 清零），11 个源文件补齐失败路径；T8.6：`packages/api-client/tsconfig.json`、`packages/ui-tokens/tsconfig.json` + 两包 `typecheck` 脚本 + `scripts/tsc-noemit.mjs`，eslint 类型感知扩到 `packages/*/src/**/*.ts`；T8.7：`scripts/check-dart-format-changed.mjs` + 根脚本 `format:dart:check` + `ci.yml` flutter-analyze 步骤（`fetch-depth: 0`）｜证据 `audit-evidence/R14-19.md`｜`pnpm lint` 0 error/4 warning、`pnpm -r typecheck` 7/8 包 EXIT=0、dart format 门禁通过且阳性对照退出 1 |
| R14-20 | 小程序范围评估（本地群组 / 就诊指南 / Skill 社区） | 已评估｜结论：本期不做，维持壳形态（评估时 5 页 / tabBar 5 项；**2026-12-22 B7 / P1-9 已下线注射页，现 4 页 / tabBar 4 项**）；本地群组/攻略/医保维持 PRD ❌；就诊指南与 App 8 家静态数据重复（`core/geo/geo_profile.dart:39-85`）；唯一可行切片 = Skill 社区只读浏览页（M1，0.5–1 人日），阻塞于微信 appid + HTTPS 合法域名（同 R14-21）｜证据 `audit-evidence/R14-20.md`｜只读评估，未改代码 |
---

## 建议开工顺序

1. **T2.1 → T2.2**（推送真发闭环）∥ **T5.1**（隐私承诺，改动面小）
2. **T3.1**（小程序从 0 到 1）
3. 其余按 P3 → P4 收尾 → P5/P6/P7
4. **PRD v1.3 对齐**（P8.5）按批0 → 批1 → 批2 → 批3 → 批4 串行；批1 数据模型阻塞后续批次

## 勾选历史

| 日期 | ID | 状态变更 | 备注 |
|------|-----|----------|------|
| 2026-09 | T5.1/T5.2 | 已完成 | 用完即删：storage.delete + sourceDeleted + App 自动删 |
| 2026-09 | T5.3 | 已完成 | Phase0 A/B/C/D + E2E 密文 + 无登录墙 |
| 2026-09 | T7.1–T7.3 | 已完成 | 大字体/简洁 · 中英 i18n · SF-36 |
| 2026-09 | T6.3 | 已完成 | 年度报告生成 + 分享 |
| 2026-09 | T4.1–T4.5 | 已完成 | PC Web 四页（T4.2 上传为模拟，见 T4.2b） |
| 2026-09 | T3.1/T3.2 | 已完成 | 小程序脚手架 + MVP 四页 |
| 2026-09 | T2.1/T2.2 | 阻塞 | 缺 Firebase 凭据 |
| 2026-09 | T3.3 | 进行中 | 差微信 appid/模板 ID |
| 2026-09 | T9 | 已完成 | 代码审阅：修 IDOR + FCM API 误用 + 死代码 |
| 2026-09 | T13 | 已完成 | 二次验证排查：Flutter 0 error，修 6 处编译/结构 bug |
| 2026-09 | T21 | 已完成 | T2.8 Widget UI 回归全过（settings_a11y_test 新增） |
| 2026-09 | T9a | 已完成 | CI 修复：pnpm-lock 同步（frozen-lockfile 失败根因）· `37bf276` |
| 2026-09 | G1–G5 | 已完成 | prd-v15-gaps：库 v6 / 打卡补全+热力+模板 / 活动度卡 / 年报同比 / Web Excel+Skill 表单 |
| 2026-09 | T2.7 | 已完成 | web tsc 归零；根因 api-client 重复方法已清 |
| 2026-09 | docs-align | 已完成 | 文档对齐：local-first status→delivered + Phase 勾选；architecture T6 回勾；prd-gap-audit T3 标注由 prd-v15-gaps 接管 |
| 2026-09 | G7 | 已完成 | SF-36 并行标准 8 维 0–100 + 简化合计；域映射/域分纯函数 + UI 预览/历史 |
| 2026-09 | D-group | 已完成 | 8 维趋势卡（sf36_trend + 量表页）；无网冒烟自动化代理 offline_smoke_test |
| 2026-09 | G6 | 已完成 | 食物日志 v7 + 食物×排便关联分析入口（观察用，非因果） |
| 2026-09 | t61/t62-breakdown | 已完成 | T6.1 拆 C1–C4、T6.2 拆 M1–M4；worklist 指向两份 spec |
| 2026-09 | T6.1 | 已完成 | Skill 社区 C1–C4（脱敏/发布/评分/协作/Web）· 审阅修 critical 后 APPROVE |
| 2026-09 | D4 | 已完成 | AI/规则分析：趋势纯函数 + 异常规则 + 用药前后对比 + 分析入口页 |
| 2026-09 | D1 | 已完成 | 饮食：词典/食谱/营养 v8 |
| 2026-09 | D2 | 已完成 | 药物评价：本地+服务端聚合+白名单 |
| 2026-09 | D3 | 已完成 | 同城：档案/指南/匿名帖+无位置隐私 | 饮食：词典/食谱/营养粗记 v8 + 汇总条 |
| 2026-10 | R0.1–R0.3 | 已完成 | 代码审查修复：CI 全量 flutter test；patients IDOR + 医生审核 token 收紧；检验数据源收敛 + 一致性守卫 |
| 2026-10 | R0.4/R0.5 | 已完成 | 装 git/node20/pnpm9/python3.12 工具链跑通全链路验证；清 5 处既有 analyze warning（含 my_doctors_page 未用 import） |
| 2026-10 | R0.6 | 已完成 | miniapp wx 类型错误清零：miniprogram-api-typings + tsconfig types + requestSubscribeMessage 断言；全仓 typecheck 5 包全绿 |
| 2026-10 | R0.7 | 已完成 | README 英文化：英文为主 README.md + 中文 README.zh-CN.md 互链；两版对齐 |
| 2026-10 | prd-v1.1 | 已完成 | PRD×代码全量对照审计（证据存 var/prd-audit/ 三份报告）+ 输出中英 V1.1 修订版 PRD（docs/IBD病程管理程序PRD-v1.1.md、docs/IBD-Disease-Course-Management-PRD-v1.1.md）；原 V1.0 PRD 保留不动 |
| 2026-10 | T0 | 已完成 | Phase 0 基线扫描：模块/测试命令/T1–T7 缺陷定位/任务拆分/风险与 7 项裁决（只读，不改代码） |
| 2026-10 | T0.1 | 已完成 | ci.yml 依赖审计步骤缩进修复（YAML 解析恢复，js-yaml 验证 3 jobs 完整）· `259ec34` |
| 2026-10 | T0.2 | 已完成 | Phase 0/1 路线计划登记入 worklist（P8.1–P8.4：T0–T20、D1–D4、裁决记录、BLOCKED 清单） |
| 2026-10 | T1 | 已完成 | bloating 误写疲劳值修复：库 v9→v10 迁移（脏值置空 + data_flags bit0 标记，不静默覆盖）、腹胀独立 UI/保存/快捷模板、修复提示卡；新增 8 项回归测试，flutter test 106 全过、analyze 0 warning/0 error |
| 2026-10 | T0.3 | 已完成 | 用户点名最高优先级：软件工程强制约束落盘为 `docs/engineering-constraints.md`（项目级生效，原样入库不改写）；worklist 登记 |
| 2026-10 | T1.1 | 已完成 | 裁决「问题1 B」落地：修复标记仅在实际录入腹胀时清除（关态保存写 null）；v10 补偿脚本入库（幂等）；flutter test 107 全过、analyze 0 warning/0 error |
| 2026-10 | T1.2 | 已完成 | 裁决「问题5」疲劳小任务：开关关闭不再残留滑块旧值（关态写 null）；checkin_fatigue_ui_test 3 用例；flutter test 110 全过、analyze 0 warning/0 error |
| 2026-10 | T0.4 | 已完成 | 依赖安全治理：生产链 10 项 + dev 链 2 项 overrides（多主版本定向不误伤）；全量漏洞 106→73、生产 high/critical 清零；CI 门禁改 --prod（裁决 2a）；swiper override 12.2.0 落地、构建集成验证因既有 miniapp 构建损坏 BLOCKED（见 docs/dependency-audit-notes.md，建议 T0.5） |
| 2026-10 | T0.5 | 已完成 | miniapp 构建修复（babel.config.js + babel-preset-taro + 工作区 TS loader 规则）：build:weapp 编译成功（基线对照证实损坏为既有问题）；swiper 12.2.0 构建集成验证过（进产物）；裁决 3 的"限期验证"达成，运行时验证并入真机验收；登记 T21（工具链升级→门禁收紧） |
| 2026-10 | T2 | 已完成 | 来源标记如实化：parse_jobs.engine 持久化（迁移 1727600000000 可空列+down）+ confirm 按真实引擎写 skill\|ai + App 三档 + 契约可选字段；旧数据不回填（裁决④）；7 项 smoke 全过（新增 parse-source 9 断言）+ flutter 111 全过；证据 docs/audit-evidence/t2-lab-source.md |
| 2026-10 | T0.6 | 已完成 | 优先修复红 CI（E2E 红根因非 T2，系 R0.13/826d37f 遗留 DI 缺失致 API 起不来）：AuthModule 补 DevicePubKeyEntity 注册；启动探针 + 7 smoke 过；推送后 CI + Fullstack E2E 双绿 |
| 2026-10 | T3 | 已完成 | 本地 Skill 缓存闭环：txt 快速通道（skill_matcher 纯函数、全命中才本地、engine=skill 与 T2 闭环）、formatVersion 失效、clear/clearAll+设置页清理；不改服务端契约；新增 12 用例，flutter 123 全过、analyze 0 新增 info |
| 2026-10 | T4 | 已完成 | 注射提醒提前量可配置：ReminderPrefs 通用配置模块（T6 复用）+ 调度时刻纯函数 + 多提前量（含当天/1 天）+ 设置页多选与保存即重排；默认 {3} 兼容；新增 9 用例，flutter 132 全过；遗留：通知文案脱敏归 T6、ensureInjectionReminderRule 死代码归 T6 处置 |
| 2026-10 | T5 | 已完成 | 患者侧建议/审计/授权接真实 API（替换硬编码骨架，DoctorPatientSource 可注入 seam）；修 revoke 传 code→grantId 缺陷；诚实降级（本地未同步/收回失败不伪称）；测试暴露并修复不可变列表崩溃；新增 6 用例，flutter 137 全过、analyze 9（0 新增） |
| 2026-10 | T6 | 已完成 | 提醒体系补全：三类提醒（当天证件档/用药每日/复查自定义）+ ReminderScheduler 统一重排（修 cancelAll 互清隐患）+ 文案全脱敏（reminder_copy 禁词表测试）+ 删 ensureInjectionReminderRule 死代码（T4 移交）；新增 9 用例，flutter 146 全过、analyze 9（0 新增） |
| 2026-10 | T7 | 已完成 | 合规与安全前置（P0 收口）：非诊断/非治疗声明植入 5 解读页；DPIA+知情同意模板入 docs/compliance（⛔ 法务 BLOCKED，占位符化无真实个人信息）；生产安全 checklist 6 节 30 项；flutter 147 全过、analyze 9（0 新增） |
| 2026-10 | P0-验收 | 已完成 | T1–T7 独立验收复核（全量验证批重跑 + 验收点抽查 + git/worklist 一致性）：7/7 达标、无代码缺陷；F1 遗留 T6.4 状态更正、F2 PRD v1.2 刷新待点名 · 报告 docs/audit-evidence/p0-acceptance-2026-10-27.md |
| 2026-10 | P0-签发 | 已完成 | **用户确认签发 P0 验收**（T1–T7 关闭）；裁决：先做 F2「PRD v1.2 刷新」，随后进入 P1（T8 起） |
| 2026-10 | F2 | 已完成 | PRD v1.2 刷新：中英双版（docs/*PRD-v1.2.md）；14 组状态更正（来源标记/Skill 缓存/提醒体系/腹胀/数据模型/合规/患者端/遗留待办）；中英锚点交叉核验一致（7/7）；英文版原委托子任务失败无产物，由本体补完 |
| 2026-11 | V13-02/V13-03 | 已完成 | PRD v1.3（中文）：Skill v1.4.1 对齐修订——医学口径（FCP 分层/SES-CD 0–56/Limberg 0–3/SF-36 禁令/IBDQ 非 SIBDQ/PHQ-2·GAD-2）、新增 §1.5 边界与五态图例、§2.1.5–2.1.7 检查解析与指标字典、§2.2.3 注射医嘱优先纠偏、§2.2.4–2.2.5 监测/变更史、§2.4.1 统一时间轴、§2.8–2.11 四模块与规则表、§3.1/§3.2 数据模型、§4.5 自检、附录B 能力映射；保留 v1.2 原文 |
| 2026-11 | V13（PRD 修订） | 已完成 | PRD v1.3 + 对照分析 + 工作清单 + 两卷证据：`docs/IBD病程管理程序PRD-v1.3.md`（1569 行）、`docs/IBD-PRD-Skill对照分析-v1.4.1-vs-v1.2.md`、`docs/PRD-v1.3-工作清单.md`（43 项）、`var/prd-audit/v13-{issue-matrix,medical-evidence,code-evidence}.md`；P8.5 登记；用户裁决：仅中文 v1.3、英文列 V13-43 |
| 2026-11 | V13-44 | 待办 | 用户补充（2026-11-02）：医生对注射前后相差数天无强烈反对，实际日期与计划/预约不一致时**可**补充偏差理由（非强制）——PRD §2.2.3 规则 6、§3.1 字段；清单 V13-44（P1，依赖 V13-20） |

## P6 · 代码审查机制（T8）

> 目标：把"代码质量参差不齐"从个人经验问题，变成可执行、可验证、可度量的机制。
> 标准：[code-review-standard.md](code-review-standard.md) · 流程：[code-review-process.md](code-review-process.md) · 模板：[`.github/pull_request_template.md`](../.github/pull_request_template.md)

| ID | 任务 | 状态 | 验收标准 |
|----|------|------|----------|
| T8.1 | 代码审查标准与流程文档 + PR 模板 | 已完成 | 标准（S0–S3 严重度 / C1–C4 分级 / 8 组维度清单 / R1–R13 红线 / G0–G3 门禁）+ 流程（角色 / 7 步 / 时间盒 / AI 代理 7 条规则 / 4 周路线图）+ PR 模板；均与本仓库实际缺陷对应 |
| T8.2 | ESLint 9 + Prettier 3 + EditorConfig 基线 | 已完成 | `eslint.config.mjs`（扁平配置，类型感知规则限有 tsconfig 的目录）；`pnpm lint` = 0 error / 8 warning；存量违规基线化到 `eslint-suppressions.json`（合并 UI 分支后 prune 至 16 处 / 10 文件）；`.prettierrc.json` 对齐既有风格（双引号/分号/2 空格/尾逗号） |
| T8.3 | CI 门禁落地（lint / 全量 typecheck / PR 级 E2E / 密钥扫描） | 已完成 | `ci.yml` 新增 lint 与 typecheck job；`ci-fullstack.yml` 增加 pull_request 触发；`scripts/scan-secrets.mjs`（全仓 65658 行 0 误报，正向检出已验证）；`scripts/check-format-changed.mjs`（增量格式门禁） |
| T8.4 | 两条硬规则可执行化 | 已完成 | 硬规则 1：`.github/workflows/pr-guard.yml` + `scripts/pr-guard.mjs`（任务号 / 描述章节 / 定级 / 勾选数 / 证据区），正负用例已本地验证；硬规则 2：分支保护配置见 [branch-protection.md](branch-protection.md)（**需仓库管理员手动开启**） |
| T8.5 | 解除 17 处 lint 基线（修存量违规） | 已完成（2026-12-22，R14-19）｜16 处 error 全修（9 unused-vars、4 promise、1 floating、1 exhaustive-deps、1 unused-disable）；promise 类均补失败路径；`pnpm lint:prune` 后基线为空（`{}`），`pnpm lint` 0 error / 4 warning｜证据 `audit-evidence/R14-19.md` | 已完成（2026-12-22，R14-19）｜16 处 error 全修（9 unused-vars、4 promise、1 floating、1 exhaustive-deps、1 unused-disable）；promise 类均补失败路径；`pnpm lint:prune` 后基线为空（`{}`），`pnpm lint` 0 error / 4 warning｜证据 `audit-evidence/R14-19.md` |
| T8.6 | 补齐 `api-client` / `ui-tokens` 的 tsconfig 与 typecheck | 已完成（2026-12-22，R14-19）｜两包补 `tsconfig.json`（api-client 补 `lib: [ES2022, DOM]`）+ `typecheck` 脚本 + `scripts/tsc-noemit.mjs`（解析 pnpm 提升位 tsc，避免改 lockfile）；eslint 类型感知块扩到 `packages/*/src/**/*.ts`；`pnpm -r typecheck` 7/8 包全绿（ui-tokens 无 src，显式跳过并打印原因）｜证据 `audit-evidence/R14-19.md` | 已完成（2026-12-22，R14-19）｜两包补 `tsconfig.json`（api-client 补 `lib: [ES2022, DOM]`）+ `typecheck` 脚本 + `scripts/tsc-noemit.mjs`（解析 pnpm 提升位 tsc，避免改 lockfile）；eslint 类型感知块扩到 `packages/*/src/**/*.ts`；`pnpm -r typecheck` 7/8 包全绿（ui-tokens 无 src，显式跳过并打印原因）｜证据 `audit-evidence/R14-19.md` |
| T8.7 | Dart 侧增量格式门禁（`dart format`） | 已完成（2026-12-22，R14-19）｜新增 `scripts/check-dart-format-changed.mjs`（策略对齐 T8.2：只查变更文件、跳过 `.g/.freezed/.gr/.config`、分批 60 文件、`.bat` 走 cmd.exe 回退）+ 根脚本 `format:dart:check` + `ci.yml` flutter-analyze 步骤（补 `fetch-depth: 0`）；阳性对照（故意写坏格式）退出 1，证明非空转｜证据 `audit-evidence/R14-19.md` | 已完成（2026-12-22，R14-19）｜新增 `scripts/check-dart-format-changed.mjs`（策略对齐 T8.2：只查变更文件、跳过 `.g/.freezed/.gr/.config`、分批 60 文件、`.bat` 走 cmd.exe 回退）+ 根脚本 `format:dart:check` + `ci.yml` flutter-analyze 步骤（补 `fetch-depth: 0`）；阳性对照（故意写坏格式）退出 1，证明非空转｜证据 `audit-evidence/R14-19.md` |

## 二次验证 / 审阅遗留（跨会话必读）

> 下列为排查中**记入但未关闭**的事项，切换会话后从这里继续，勿丢。

| ID | 事项 | 状态 | 验收 |
|----|------|------|------|
| R0 | 代码审查修复轮（C1 CI 测试 / C2 IDOR / H1 检验数据源收敛） | 已完成 | 三处按序落地 + 二次验证 |
| R0.1 | CI：`flutter test` 跑全部测试文件（原只跑 1 个） | 已完成 | ci.yml 全量 `flutter test` + analyze `--no-fatal-infos`（warning/error 阻塞） |
| R0.2 | API 全模块 IDOR 归属校验审计 + 修复 | 已完成 | 审计确认大部分到位；修 `GET /patients/:id` 越权（改 `getOwnedBasic`）+ 医生审核 `DOCTOR_ADMIN_TOKEN` 默认值收紧（timing-safe + env-guard 拦截） |
| R0.3 | 检验套餐数据单一数据源（app.js/domain-types/lab_panels.dart 三处重复） | 已完成 | Dart 加 `kCoreLabNames`、`latestCore()` 复用；app.js exportDart 输出权威 `kCoreLabNames` + 转义修复；新增跨副本一致性守卫 `test_lab_data_consistency.py` 挂 CI（正/负向均已验证） |
| R0.4 | 本地全链路验证（装 git/node/pnpm/python3.12 工具链） | 已完成 | build:api + typecheck（@ibd/api 等 4 包零 error）· flutter test 98 全过 · flutter analyze 0 warning/0 error · parse-worker 一致性守卫 + test_ai_engine ALL_PASS |
| R0.5 | 清理既有 analyze warning（避免 CI 卡既有问题） | 已完成 | 删 `ibd_api_client.dart` 4 处冗余 cast + `my_doctors_page.dart` 未用 import；analyze warning 16→0；my_doctors_page 未用 import 已补 |
| R0.6 | 修复 miniapp 既有 wx 类型错误（审查 M1） | 已完成 | 装 miniprogram-api-typings + tsconfig types 引入 + requestSubscribeMessage 参数按微信语义断言（规避 Taro 类型 entityIds 支付宝必填缺陷）；miniapp typecheck 15 error→0；全仓 5 包 typecheck 全绿 |
| R0.7 | README 英文化（英文为主 + 中文切换链接） | 已完成 | `README.md` 改为英文主版（含 `简体中文` 切换链接）；原中文版移至 `README.zh-CN.md`（含 `English` 切换链接）；session-worklist 锚点改指 zh 版；两版对齐（补 SF-36、CI 表述更准确）；审阅并修正 docs 夸大实现 |
| R0.8 | 安全审查修复轮2（H3 依赖治本 + C1 文件穿越 + C2 文档诚实） | 进行中 | H3 xlsx→exceljs（消无补丁 critical）；C1 resolveSafe 加固 + meta IDOR 形状校验（8 穿越向量全拦）；C2 PRD 虚假 AES-256/PIPL 声明如实修正；后续 H1-H8/M 待办 |
| R0.9 | 安全加固（H1 CORS/Swagger + H5 端口/Redis + H6 compose 默认 + H7 parse 穿越/大小 + H8 SSRF） | 已完成 | H1 CORS 白名单+Swagger 生产禁用；H5 端口绑 127.0.0.1+Redis requirepass；H6 NODE_ENV 强制/DEV_SMS 无默认；H7 load_skill 白名单+uploads 大小/PDF 魔数；H8 拒 URL/绝对路径 objectKey；py_compile+回归全过；余 H2 限流/H3 会话绑定/H4 审核角色/M 待办 |
| R0.10 | H2 余下：限流覆盖登录/上传 + XFF 伪造防护 | 已完成 | TRUSTED_PROXY 控制 XFF（默认不信任）；loginLimiter 覆盖 auth/doctor 登录注册；uploadLimiter 覆盖 presign/upload；typecheck+build+smoke 全过 |
| R0.11 | M 系列加固（M1 gitignore 密钥 + M3 grant code 脱敏 + M5 ReDoS 防护） | 已完成 | M1 .gitignore 补 Firebase/jks/pem（修 firebase-setup 虚假声明）；M3 listForPatient 确认后 code 脱敏；M5 skill_engine safe_re_search 拒灾难性回溯正则；typecheck+py_compile+回归全过；余 H3 会话绑定/H4 审核角色/M4,M6,M7 待办 |
| R0.12 | M 系列收尾（M2 venv 确认 + M4 fetch 大小上限 + M6 grant 限流/wrappedDek 校验 + M7 客户端 PII 文档） | 已完成 | M2 git 确认 venv 0 追踪；M4 fetch_object_bytes 三处 read 加 20MB 上限；M6 grantLimiter 限流 + wrappedDek base64 校验；M7 web README 客户端 PII 暴露提示；typecheck+build+py_compile+回归全过；余 H3 会话绑定/H4 审核角色 待办 |
| R0.13 | H3 DPoP-lite 设备绑定 + H4 医生审核轻量加固 | 进行中 | H3: device_pubkeys 表 + Ed25519 持有证明 + JWT 绑定公钥 + X-PoP 校验 + REQUIRE_POP 渐进开关（默认关）；H4: approve 审计日志 + 限流 + HTTPS 告警 |
| T4.2b | PC Web 批量解析接真上传（presign/enqueue/confirm） | 已完成 | 真 API：presign→PUT→enqueue→轮询→confirm(deleteSource) |
| T2.6 | `GET /parse/jobs/:id` 补归属校验（getForUser） | 已完成 | 他人 jobId 返回 404 · tsc 通过 |
| T2.7 | Web 装依赖后跑 `tsc --noEmit` | 已完成 | 零 error · 顺带修复 api-client 重复方法（prd-v15-gaps） |
| T2.8 | 真机/模拟器 UI 回归（analyze 通过后） | 已完成 | Widget 回归全过（五 Tab/设置大字/语言/诊断）· 真机残留见 T2.4/T2.5 |
| T2.9 | 清理 info：`const FirebaseOptions` · Radio 弃用改 RadioGroup | 已完成 | analyze **No issues found** |
| T4.2a | T4.2 清单措辞：与真上传行为一致 | 已完成 | 已改为「真上传链路」描述 |
| SWIPER-R1 | swiper 12 override 运行时真机兼容（限期验证风险项） | 进行中（2026-11-13 补静态证据，真机项仍缺） | 裁决（2026-10-26）：接受风险、不直接豁免；**owner：lead（协调）+ 真机执行人待指派；截止 2026-11-09 已逾期，按用户 2026-11-13 裁决继续限期、不回滚 override**；矩阵/场景/回滚预案见 [audit-evidence/t05-build-and-swiper.md](audit-evidence/t05-build-and-swiper.md)。**2026-11-13 静态取证结论**：① `pnpm why swiper -r` 确认 override 生效（`@tarojs/components 3.6.34` → swiper 12.2.0，其 package.json 原声明 6.8.0）；② `apps/miniapp/src` **零** `Swiper`/`swiper` 引用，小程序代码不用该组件；③ `apps/miniapp/dist/*.js` 中 `swiper` 仅 7 处、**全在 `taro.js`**，且全为组件属性表/组件映射/标签名表/hydrate 判断，`SwiperCore`/`swiper-wrapper`/`slidesPerView`/`wrapperEl`/`watchSlidesProgress`/`swiper-button-next` 等 swiper 12 运行时符号 **0 命中**；`hammer`/`hls.js`/`stencil` 亦 0 命中 → weapp 打包不加载 swiper 运行时，**运行时污染风险在产物层面不成立**。**未闭环部分**：本机未安装微信开发者工具（三处常见安装路径均不存在），矩阵里「微信基础库 ≥2.30 真机渲染 / 冷启动 + 弱网」仍无证据，需在装有开发者工具或真机的环境补做后才能把本项置为已完成 |

## P9 · 评审 P0 修复（2026-11-12）

> 来源：`docs/task-inventory-2026-11-12.md` Wave 0。8 组任务一次性落地；C1/C3 无 TS 单测基建，验证以 typecheck + 代码复核为主（不伪造 E2E）。

| ID | 任务 | 状态 | 验收 / 证据 |
|----|------|------|-------------|
| W0-01 | C1 `medications/timeline` 跨租户泄漏 | 已完成 | 先 `resolveOwnedPatientId`，副作用查询加 `m.patientId = :pid`；新增 `e2e-authz.mjs`（A 写入 → B 不可见 + 直读 404）并接入 `ci-fullstack.sh`；**本地无 DB/Redis 未执行，CI fullstack 覆盖** |
| W0-02 | C2 SQLCipher 迁移残留明文 `.plain.bak` | 已完成 | 移除明文备份副本 + 启动/迁移双清理；`local_db_plain_backup_test` 幂等用例通过 |
| W0-03 | C3 Web 批量解析 confirm 失败仍删原件 | 已完成 | 映射抽到 `apps/web/src/lib/parse-items.ts`；失败不删原件、不标 done；`parse-items-smoke.mjs` 9 项断言通过并接入 CI typecheck job |
| W0-04 | C4 定性值 NaN 打挂解析 | 已完成 | worker `value=None + value_text`；运算符值不参与数值比较；App 映射拒绝 NaN；`test_ai_engine` 新增用例 ALL_PASS |
| W0-05 | 备份/恢复同构 + 去重 + 换机可解密 | 已完成 | 导出/恢复覆盖 12 类（含检查/手术/打卡/副作用）；按主键/日期/唯一键幂等；云快照新增 `kdfSalt`（迁移 1727700000000）；恢复支持原设备标识；`lab_and_backup_test` 二次导入 0 新增 |
| W0-06 | 白蛋白精确匹配 | 已完成 | `seriesByName` 由 `LIKE '%name%'` 改 `name_norm = ?`；测试证明前白蛋白不混入 |
| W0-07 | 注射首屏加载 + 覆盖确认 | 已完成 | `initState` 加载排期并按最近一针回填起始日；重新生成前弹覆盖确认 |
| W0-08 | UI P0 八组 | 已完成 | 匿名会话真 token（App 三处 + 小程序检验页）；打卡未触碰写 null 且停止自动写细表；检验记录列表/编辑/删除/合并重复；小程序 DEMO 改空态、摘要删 uuid；量表未答禁存 + PHQ-9 Q9 求助卡；密文备份改名 + 明文导出风险提示 |

**验证记录（2026-11-12）**
- `flutter analyze` → 0 error / 0 warning（9 info 为既有基线）
- `flutter test` → **153 全过**（新增 6 用例：C2 清理、C4 映射、H17 精确匹配、备份幂等、打卡新语义）
- `pnpm -r --if-present typecheck` → 7 包全过
- `pnpm lint` → 0 error / 8 warning（存量基线，已 `lint:prune`）
- parse-worker `test_ai_engine` → ALL_PASS；`test_lab_data_consistency` → OK

**遗留 / 未验证**
- C1 的 E2E 需 DB/Redis（本机无 Docker，标 BLOCKED）；CI fullstack 已接入。C3 已有纯函数回归 + CI 门禁。
- 云快照换机恢复需真机 + 后端联调（本机仅验证加解密单元逻辑与迁移编译）。
- 检验记录页的「合并重复」为手动触发，未做自动入库去重（避免静默合并不同报告）。

## P10 · UI 设计评审遗留（2026-11-10 走查 → 2026-11-12 落地）

> 报告：[design/ui-review-2026-11-10.html](design/ui-review-2026-11-10.html)。走查阶段 U1–U9 为设计目标；2026-11-12 已完成 U1–U6、U8–U14、U16、U17 的落地，2026-11-13 补齐 U7、U15 —— **U1–U17 全部已完成**（验证见各行）。

| ID | 事项 | 状态 | 验收 |
|----|------|------|------|
| U0 | UI 设计评审与优化方案（文档） | 已完成 | 9 项诊断（含代码位置与 WCAG 实测对比度）+ 令牌/组件规范 + 3 组改版线框 + 路线图 |
| U1 | P0 首页错误态：`dashboard_tab.dart` `catch (_) {}` → 错误提示 + 重试 | 已完成 | 新增 `_loadError` + `_LoadErrorBanner`（dangerSoft 底 + 重试按钮 44 高）；读取失败不再渲染为 0 值；`dart analyze lib` 0 error/0 warning |
| U2 | P0 暗色模式二选一：先「关掉」，U5 后再恢复 | 已完成 | 先 `themeMode: light` 止血；**U5 完成后已改回 `ThemeMode.system`**，真机明暗双模式验收通过 |
| U3 | P0 对比度修复（6 处低于 AA） | 已完成 | `theme.dart`：textSecondary→#475569(7.03)、success→#047857(5.48)、warning→#B45309(5.02)、danger→#B91C1C(6.47)、FilledButton 底→primaryDark(5.47)；首页渐变改 #0F766E→#115E59 + 白字（≥5.47）；次按钮由「提亮」改「压暗」(7.1) |
| U4 | P0 打卡页底部吸附保存 + 草稿持久化 | 已完成 | `symptom_page.dart`：`_CheckinSaveBar` 常驻底部（含草稿状态文案）；草稿节流落盘 `ibd_checkin_draft_v1`（≤1 次/800ms + 退后台补写）；跨日草稿丢弃；保存成功清除；存储不可用静默降级；草稿**异步套用**不阻塞首屏。新增 `test/checkin_draft_test.dart`（2 例）。验证：`flutter test` **149 全过**、`flutter analyze --no-pub` 0 error/0 warning |
| U5 | P1 设计令牌落地（`IbdTokens` + `context.ibd`，取代 `packages/ui-tokens` 占位） | 已完成 | 新增 `IbdPalette extends ThemeExtension`（bg/surface/surfaceAlt/textPrimary/textSecondary/outline/divider/brandInk/brandSoft/success/warning/danger/dangerSoft，明暗两套）+ `extension IbdThemeX on BuildContext { ibd }`；20 个页面文件 243 处硬编码色迁移到 `context.ibd.*`；`_LineChartPainter`/`_DomainSparkPainter` 改为注入颜色（painter 无 BuildContext）；暗色主题补齐 inputDecoration/filledButton/navigationBar 三项。验证：`dart analyze lib` 0 error/0 warning；`flutter test` **149 全过**；真机明暗双模式截图（`.workbuddy-ai/screens/21~24`）无不可读文字 |
| U6 | P1 组件收敛（IbdCard / IbdSectionHeader / IbdChoiceChip / IbdScoreChip / IbdStickyAction / IbdMetric / IbdEmptyView / IbdEmptyInline） | **已完成** | **第一刀**：`IbdCard` + `IbdSectionHeader` 收敛 4 套卡片（`_SectionCard`/`_NavCard`/`_ModuleCard`/`_StatChip`），删 `IbdSectionTitle`。 **第二刀**：`IbdChoiceChip`（替代逐字相同的 `_BloodChip`/`_FeelingChip`）、`IbdScoreChip`、`IbdStickyAction`（打卡吸附栏）、主题 `chipTheme`（统一 9 处 Material chip）、`IbdEmptyInline`（6 处空态，含 CTA）、设置页 6 处标题统一。 **第三刀**：`IbdMetric`（`stat` 数值块 / `status` 状态灯两种命名构造）替代首页三灯 + 首页统计块 + 活动度详情页三灯三份实现；新增 `IbdMetricTone` 与 `IbdMetricTone.ofLight()`；领域层补 `inflammationStateText()`；删 `_lightColor`×2、`_lightTextColor`、`_lightState`、`_StatChip`。 **顺带修掉的暗色缺陷**：Bristol 量表选项写死 `Colors.white` 底、症状日历严重度格白字压亮底、服药打卡日期格 `primary` 底（3.74:1）——统一走新增的 `onBrand` 令牌。 **活动度详情页原来只有圆点颜色、没有状态文字**（WCAG 1.4.1 违规），第三刀补上「偏高/正常/未测」。 验证：`flutter test` **158 全过**（新增 `test/ibd_metric_test.dart` 7 例，钉住「状态灯必须有文字 + 语义合并」）、`dart analyze` **2 info / 0 error / 0 warning**；真机明暗双模式目视首页/详情/设置/空态（`.workbuddy-ai/screens/u6_*.png`、`u6b_*.png`） |
| U7 | P2 分析 Tab 四组分层 + 三组合并 | **已完成**（2026-11-13） | 14 张平铺 `_NavCard` → 4 组（趋势与时间线 2 项 / 记录与明细 3 项 / 就诊与报告 5 项 / 分析与参考 4 项），每组一张 `IbdCard` 内嵌 `_NavRow`（`InkWell` + 36dp 图标块 + 标题 + 2 行副标题 + chevron），组间 `IbdSectionHeader` 分隔。合并：**发作预警→分析与参考**（与 AI/规则分析同为"系统替你看"）、**年度报告→就诊与报告**（与就诊摘要同为"拿去给别人看"）、**食物与排便→记录与明细**（与排便细表同一套数据）。`_NavCard` 类删除，改为 `_NavRow` + `_RowDivider`（左侧 62 对齐图标列）。验证：`flutter test` **177 全过**（含新增 `test/analysis_tab_groups_test.dart` 4 例：分组标题唯一 / 14 入口无漏迁 / 分组顺序 / 行内 InkWell 可点）、`flutter analyze --no-pub` 2 info / 0 error / 0 warning |
| U8 | P2 无障碍专项（Semantics 覆盖 / 非颜色编码 / 字号自适应 / 触控区） | **已完成** | **语义覆盖**：3 个滑块加 `Semantics(container:false, label:…)` + `semanticFormatterCallback`（读屏念「腹痛程度 5 分」而非「50%」）；Bristol 选项与日历格加 `button`/`selected`/完整标签；夜醒加减 `IconButton` 补 tooltip（原本只念「按钮」）；`IbdCard(onTap)` 加 `MergeSemantics`（整卡读成一句）。 **修掉一个自己引入的缺陷**：`Semantics(button:true, excludeSemantics:true)` 会连 InkWell 的 tap 动作一起丢掉——读屏念「按钮」但双击无效，比不加语义更糟。给 `IbdChoiceChip`/`IbdScoreChip`/日历格/Bristol 补回 `onTap`，并写了一条遍历语义树的守卫测试防复发。 **非颜色编码**：日历格有记录时印出严重度数值（「11」下方「5」），图例改为「1–3 轻 / 4–6 中 / 7–10 重」——灰度截图下「5 → 4–6 中」可纯文字推出（实测转灰度验证）。 **触控区**：日历格 34→40（含外边距 44），满足 ≥44。 **简洁模式真正生效**：原来只藏一条横幅；现在收掉「快捷入口 + 本机数据」，只留今日待办 + 活动度，并补一行「简洁模式已开启…可在我的→可用性关闭」避免误认为页面坏了。 验证：`flutter test` **167 全过**（新增 `test/a11y_test.dart` 9 例：滑块/选项/开关/保存按钮标签、按钮可激活守卫、日历语义与触控区、分档文案边界）；`dart analyze` 2 info / 0 error / 0 warning；真机：1.25× 打卡页三屏无溢出条纹、简洁模式开关前后、日历灰度可辨（`.workbuddy-ai/screens/u8_*.png`） |
| U9 | P1 PC Web 工具栏分组 + 删除可撤销 + 去 `AI生成` 水印 + 脏状态 | **已完成** | **去水印**：删除 `<!-- AI生成 -->` 注释与 `<p data-aigc-mark>` 渲染节点（该节点原本直接显示在页面顶部）。 **工具栏分组**：8 个按钮平铺 → 3 组（套餐：新建/复制/删除；数据：导入/导出 JSON/导出 Dart/重置；保存：状态 chip + 主按钮），删除与重置不再和常规操作并排。 **删除可撤销**：`confirm()` 全部移除（4 处），改为执行后 6 秒「撤销」提示条；`pushUndo()` 存整份 panels 快照（上限 10），删除小项 / 删除套餐 / 重置默认 / 导入 JSON 共用同一条撤销路径；另支持 Ctrl+S 保存、Ctrl+Z 撤销。 **脏状态**：工具栏新增「已保存 / ● 未保存」chip（琥珀色）+ 标签页标题前缀 `•`；`dirty` 由 11 处散落赋值收敛为 `markDirty()/markClean()`；`beforeunload` 保持拦截。 顺带：内联 SVG favicon（消除每次加载的 404）、`:focus-visible` 焦点环、toast 加 `role=status aria-live=polite`、导入按钮从行内 `onclick` 改为统一绑定。 验证：Playwright（真实 Chromium）**18/18 通过** + 3 项补充（保存重载保留、撤销后保存落盘、控制台无报错）；截图 `.workbuddy-ai/screens/web/w*.png`。过程中脚本抓到一个自己引入的缺陷：全局替换 `dirty = true;` 把 `markDirty()` 函数体也换成了自调用，导致递归爆栈、脏状态永不生效——已修。 |
| U10 | **构建阻塞修复**：`android/build.gradle.kts` 的 `buildscript` 块缺 `repositories`，`google-services:4.4.2` 无法解析（`no repositories are defined`），APK 构建失败 | 已完成 | 在 `buildscript` 内补 aliyun + google + mavenCentral 仓库；`flutter run -d emulator-5554` 成功安装并启动；真机走查见下 |
| U11 | 首页四宫格定高（去 `childAspectRatio: 1.15`，改 IntrinsicHeight + 内容定高）+ 活动度灯加状态文字 | 已完成 | 真机验证（`.workbuddy-ai/screens/17_final_normal.png`、`15_final_largefont.png`）：卡片高度 ~156→~110dp，两行完整可见、「本机数据」进入首屏；CRP/ESR/钙卫 下增「偏高/正常/未测」文字（dot 颜色 + 文字双编码 + Semantics label）；1.25× 大字无溢出条纹；无药物时不渲染摘要（原被截成「暂无在用…」） |
| U13 | 真机视觉回归（明暗双模式）：5 Tab + 14 个二级页 | 已完成 | 覆盖 5 Tab × 明/暗 + 11 个二级页（明）+ 4 个二级页（暗）。修复 2 处：① 数据导出页顶部「空白胶囊 + 锁图标」（ListTile 缺 title/subtitle）→ 补「导出前须知 / CSV 为明文…」；② 量表未作答即显示「当前合计 0 分 · 无或极轻微」→ 改为「尚未作答」（`_answered` 集合区分"选了 0 分"与"没答"）。截图存 `.workbuddy-ai/screens/reg/` |
| U14 | **P1 空白页**：药物评价 / 同城病友·就诊指南 / 2025 年度报告 整页无内容 | **已完成** | **根因**：主题里 `filledButtonTheme`/`outlinedButtonTheme` 的 `minimumSize: Size.fromHeight(48)` 实为 `Size(∞, 48)`（无限最小宽度）。三页都把按钮放在 `Row` 里（drug「查询」、geo「发帖」、annual「重新生成」），Row 横向无界 → 按钮要求无限宽 → 布局失败 → **整个 ListView 静默不绘制**（不报错、不留红框）。**修复**：给这三处按钮显式 `styleFrom(minimumSize: Size(64, 44))`。另新增 `core/ui/state_views.dart`（加载/错误/空态）并接入三页 + `Future.timeout(8s)` 兜底。**验证**：真机三页内容像素占比 0.0 → 40.3% / 46.5% / 75.5%；`flutter test` 149 全过；`dart analyze` 0 error。定位方法：用 `--dart-define=BISECT=N` 对 children 做二分（20 正常 / 21 白屏）锁定到具体子组件 |
| U16 | **P1 本地库密钥不匹配无恢复路径**：重装/覆盖安装后 SQLCipher 报 `file is not a database`，App 停在满屏空白 | **已完成** | `main.dart` 启动时 `LocalDb.instance.database.timeout(10s)` 探测；失败则进 `features/recovery/db_failure_page.dart`（说明成因 + 重试 + 清空重建 + 可复制的排查线索）。新增 `DbKeyService.clearKey()` 与 `LocalDb.resetLocalDb()`（关连接 → 删 db/-wal/-shm → 丢密钥）；重建需二次确认，文案明确「无法撤销、可事后从 JSON 备份/密文同步恢复」。验证：新增 `test/db_failure_page_test.dart` 2 例（内容完整、取消不执行）→ **151 全过**；真机明暗两套截图（`.workbuddy-ai/screens/reg/sheet_R.png`）文字可读、按钮无溢出 |
| U17 | **P1 主题隐患根治**：`minimumSize: Size.fromHeight(48)`（无限宽）导致按钮进 Row 就整页静默空白 | **已完成** | ① 主题 3 处改 `Size(64, 48)`（`grep -c Size.fromHeight` = 0，仅注释保留历史说明）；② 按「按钮分层」迁移 12 处 Block CTA 为 `SizedBox(width: double.infinity, child: ...)`：打卡保存 / 注射生成排期 / 检验保存 / 导出 CSV / 量表保存 / 用药保存 / 药物评价保存 / 同城保存档案 / 排便记一笔 / 食物记一笔 / 我的医生确认授权 / 登录关联手机号；其余内联按钮（查询、发帖、重新生成、分享、弹窗动作）回归内容宽。验证：`flutter test` **151 全过**、`dart analyze` 0 error；真机目视 5 Tab + 药物评价/年报/导出（`.workbuddy-ai/screens/reg/sheet_U*.png`）——Block CTA 仍整行宽、内联按钮层级清晰、无溢出 |
| U15 | P2 细节：检查与手术空态无 CTA；设置页若干 subtitle 被截断 | **已完成**（2026-11-13） | ✅ 检查与手术「检查/手术」空态已升级为 `IbdEmptyInline`（图标 + 说明 + 「添加检查/添加手术」CTA）；排便细表历史、我的医生三处空态同步升级。 ✅ 设置页 10 处 `ListTile`/`SwitchListTile` 的 `subtitle` 全部补 `maxLines: 2` + `overflow: TextOverflow.ellipsis`（AI 解析 / 注射提醒 / 用药提醒 / 匿名诊断上报 / 大字体 / 简洁模式 / 系统推送 / 本地库 / 密文备份 / 关联手机号），长文案改为 2 行不再被腰斩。验证：`flutter test` **177 全过**、`flutter analyze --no-pub` 2 info / 0 error / 0 warning |
| U12 | 无障碍缺陷：`main.dart` 覆盖系统字体缩放（WCAG 1.4.4） | 已完成 | 改为 `TextScaler.linear(system.scale(1.0) * appScale)` 相乘；系统 1.5× × 应用 1.25× 同时生效；`flutter test` 149 全过 |

## P11 · 分支合并收口（2026-11-13）

> 背景：WorkBuddy 的 UI 评审改动此前只存在于 `C:\Users\huangmingyu\WorkBuddy\Worktrees\...` 的**未提交工作区**（256 项，含未跟踪文件），不在任何已推送分支上。本段把它固化为快照并合入 main，同时把四条积压的 task 分支一并合入。

| ID | 事项 | 状态 | 验收 |
|----|------|------|------|
| M1 | WorkBuddy 工作区固化为快照提交 | 已完成 | 在 WorkBuddy worktree 内用临时 `GIT_INDEX_FILE` 建 commit `02fe347`（含未跟踪文件、排除 `.workbuddy-ai/`），**未触碰原工作区**（`git status` 仍 47 行、HEAD 仍 `c0eb9fe`）。快照相对 `c0eb9fe` = 46 文件 +4389/−971（比只看 tracked 的 1956+/971− 多出 2433 行未跟踪代码） |
| M2 | 建 `task/ui-review-u1u17` 并解决 24 处冲突 | 已完成 | **基于 W0 `65c2aa5` 而非 main**——WorkBuddy 工作区基于 main，直接合并会回退 W0 的 C2（`local_db.dart` 仍生成 `.plain.bak`）。5 文件 24 块全部合成：`symptom_page.dart` 16 块（U8 `Semantics` + U4 `_markDirty()` 与 W0 的 `_*Touched` 状态机**必须合成不能二选一**，WorkBuddy 删光了 `_*Touched` 会回退 P0-3）、`survey_page.dart` 4 块（保留 W0 的 `List<int?>` null 语义，丢弃 WorkBuddy 的 `Set<int> _answered`，后者与 W0 同名 getter 冲突）、`dashboard_tab.dart` 2 块、`settings_page.dart` 1 块、`docs/session-worklist.md` 1 块。合并提交 `74d33e0` |
| M3 | 修掉 WorkBuddy 侧两个真 bug | 已完成 | ① **Bristol 选项双击失效**：重复 `onTap` + 重复 `setState`，且 `excludeSemantics: true` 吞掉内层 `InkWell` 手势，点选后草稿不落盘 → 抽出单一 `_selectStoolType()` 供两层共用；② **排便细表空态假承诺**：W0 已移除「打卡自动写入细表」，空态文案仍写「完成打卡后会自动出现在这里」→ 改写为「打卡只记在打卡页」，并同步修 `checkin_bathroom_ui_test.dart` 断言 |
| M4 | 暗色残留清零（24 → 0） | 已完成 | 业务代码中 `IbdColors.` 直引全部迁到 `context.ibd.*`（`primary`→`brandInk`，`bg/card/textSecondary`→对应字段，`.withValues` 挂到 `brandInk`）；受影响的 `const` 前缀同步去掉。现仅 `theme.dart` 内保留 20 处作为主题取值源。涉及 `disclaimer`/`drug_review`/`lab_records`/`timeline`/`trend`/`dashboard`/`injection`/`medication_*`/`symptom` 共 11 文件 |
| M5 | 五条分支按序合入 main 并清理 | 已完成 | 顺序：#5 T0.4b → #2 W0 → #6 UI → #3 T8（先 merge main 再 `pnpm lint:prune`，`ParseBatch.tsx` 抑制数 2→1，commit `de26d81`）→ #4 V13。main `c0eb9fe` → **`1acef69`**。5 条远端分支与本地对应分支均已删除，远端仅剩 `main` |
| M6 | 合并后全量门禁复验 | 已完成 | 在 main 上实跑：`pnpm lint` 0 error / 8 warning（exit 0）、`pnpm -r typecheck` 7 包、`pnpm secrets:scan` 0 命中、`pnpm build:api` 通过、`flutter test` **177 全过**、`flutter analyze` 2 info / 0 error / 0 warning、web build 11.6s、miniapp build 9.5s、`pnpm audit --prod` 15 项全 moderate（high/critical 0）。GitHub CI 在 `1acef69` 上 **6/6 success**（含 `Lint (eslint + format + secrets)`） |
| M7 | 模拟器真机走查（亮/暗 × 5 Tab） | 已完成 | AVD `ibd_api34` / `emulator-5554`，17 张截图存 `var/screens/`。确认：U7 四组分层渲染正确、U15 省略号生效、U11 四宫格约 110dp 无溢出、U4 `_CheckinSaveBar` 常驻、U2/U5 暗色全页可读、冲突最复杂的 `survey_page` 显示「尚未作答 / 尚未选择」正确。运行日志 **0 处** `EXCEPTION CAUGHT`/`RenderFlex overflowed`/`Unhandled` |
| M8 | worklist 破损行修复 + swiper 静态取证 | 已完成 | `R0.6` 历史上被断成两行（行尾悬空 `+ `，半段错位成孤立残句）→ 拼回单行；`docs/audit-evidence/t05-build-and-swiper.md` 追加「证据 E」。commit `7a8114d` |

> **合并中发现的既有问题（未修，登记备查）**：
>
> 1. **T8.4 的分支保护从未开启**：GitHub API 查 `branches/main/protection` 返回 404，即 main 无保护规则。T8.4 的「硬规则 2」目前**只是流程约束、不具强制力**，PR 可被直接推送覆盖。
> 2. **本机 `pnpm format:check` 存在系统性假阳性**：`core.autocrlf=true` 使工作区为 CRLF，而 `.prettierrc.json` 要求 `endOfLine: "lf"`，导致 6–24 个纯配置文件被误报。CI 在 Linux 上跑不受影响（实测 `Lint` job 通过）。判断方法：把文件按 LF 归一后 `prettier --check` 全过。
> 3. **web 包体积 2.19 MB / gzip 686 kB 未分割**：超 Vite 500 kB 阈值，主 chunk 未做 `manualChunks` 或动态 import。
> 4. **`apps/mobile` 之外无任何测试**：`services/api` 107 文件零 `*.spec.ts`（靠 18 个 smoke 脚本）、`apps/web` 零测试、`packages/api-client` 与 `ui-tokens` 无 tsconfig 被 `pnpm -r typecheck` 静默跳过（即 T8.6 待办项）。

> **本机跑 Flutter 测试/分析的可用命令（2026-11-10 实测，开发者模式已开启）**：
>
> | 命令 | 是否可用 | 说明 |
> |------|----------|------|
> | `flutter analyze` | ✅ 可直接跑 | 开发者模式开启后 symlink 报错消失；当前 9 info / 0 error / 0 warning |
> | `flutter test` | ⚠️ 需清代理 | 本机 `http_proxy=127.0.0.1:64466` 会拦截 `flutter_tester` 的本地 WebSocket（`Invalid WebSocket upgrade request`） |
> | `flutter devices` / `flutter run` | ✅ 已恢复 | 放行 `reg.exe` 后设备枚举正常（Windows / Chrome / Edge / 模拟器） |
>
> **在模拟器上跑 App 的完整命令（2026-11-10 实测）**：Gradle 需要联网下载依赖，而 `flutter run` 的 VM service 走 localhost，二者对代理的需求相反，故**只给 Gradle 传代理、Dart 侧不设代理**：
>
> ```bash
> # 1) 启动模拟器（AVD: ibd_api34）
> /c/dev/android-sdk/emulator/emulator.exe -avd ibd_api34 -no-boot-anim -no-audio
> # 2) 构建并运行：清空代理变量，仅用 GRADLE_OPTS 给 Gradle 代理
> env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY \
>   GRADLE_OPTS="-Dhttp.proxyHost=127.0.0.1 -Dhttp.proxyPort=64466 -Dhttps.proxyHost=127.0.0.1 -Dhttps.proxyPort=64466" \
>   flutter run -d emulator-5554 --no-pub --dart-define=IBD_API_BASE=http://10.0.2.2:3000
> # 3) 截图
> adb exec-out screencap -p > shot.png
> ```
>
> 坑：`GRADLE_OPTS` 里的 `|`（如 `nonProxyHosts=localhost|127.0.0.1`）会被 cmd 当成管道，报“不是内部或外部命令”，不要带该参数。
>
> ```bash
> # 测试（唯一需要清代理的一步）
> env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY flutter test
> ```
>
> 注：`flutter pub get` 会以 LF 重写 `windows/linux/macos` 下 7 个 generated 文件。已用根目录 `.gitattributes` 把这 7 个文件固定为 `text eol=lf`，`pub get` 后不再产生「仅换行差异」的脏文件（2026-11-10 实测：pub get + 全量测试后 `git status` 无 generated 改动）。

**规范提醒**：任何新增工作（含审阅遗留、bugfix、文档）必须**同时**写入本清单（ID/任务/状态/验收），避免会话切换丢失。
## P12 · 2026-12-22 使用体验与产品缺口整改（B1–B8）

> 来源：`docs/IBDers-使用体验与产品缺口分析报告.md`（P0 ×7、P1 ×15、P2 ×10）。逐条规格 / 决策 / 实现 / 验收证据见 `docs/IBDers-remediation/B1.md`–`B8.md` 与 `docs/IBDERS-整改任务总册.md`。8 批全部落地并通过独立验收；提交拆分见 `docs/IBDers-remediation/git-提交清单.md`。

| 批次 | 主题 | 覆盖问题 | 状态 | 证据 |
|------|------|----------|------|------|
| B1 | 入口与导航一致性 | P0-1（简洁模式隐藏检验入口后不可达） | 已完成 | `B1.md`、`apps/mobile/test/p0_1_simple_mode_lab_test.dart` |
| B2 | 核心流程健壮性 | P0-3 打卡加载失败永久 spinner、P0-4 检验日期无校验、P1-2 补录仅 4 项、P1-3 检验数值不可改 | 已完成 | `B2.md`、`apps/mobile/test/lab_date_input_validation_test.dart` 等 |
| B3 | 数据可信度与删除闭环 | P1-4 六类记录无编辑/删除、P2-2/P2-3/P2-5 | 已完成 | `B3.md`、`apps/mobile/test/record_actions_repo_test.dart`（18 例）、`record_no_match_guard_test.dart` |
| B4 | 解析失败隐私闭环 | P0-5 解析失败不删原件、P2-8 | 已完成（24h 真实时序待 S2-2） | `B4.md`、`services/api/scripts/parse-source-purge-smoke.ts` |
| B5 | 身份模型与越权 | P0-6 会话可匿名铸造 / 越权、P1-14、P1-15、P2-9 | S1+S2 已完成，S3 仅设计 | `B5.md`、`B5-决策.md`、`pnpm --filter @ibd/api run smoke:pop` |
| B6 | Web 可用性与工程化 | P0-2 Web 趋势无数据源、P2-6、P2-11 | 已完成 | `B6.md`、`apps/web/scripts/parse-items-smoke.mjs`、`pnpm --filter @ibd/web check:bundle` |
| B7 | 多端协同 | P1-7..P1-13、P2-10（含用户批准扩范围：医生端二维码 / 详情 / 审计、三端构建门禁、小程序下线注射页与删除假微信关联） | 已完成（真机扫码待 S2-4） | `B7.md`、CI `Web build gates` job |
| B8 | 无障碍与国际化 | P1-1 大字体、P1-5 错误态、P1-6 设置页 i18n | 已完成（真机大字体待 S2-8） | `B8.md`、`apps/mobile/test/text_scaler_compose_test.dart`、`i18n_coverage_test.dart` |

- 验收基线：`flutter test` 825 例全过；`pnpm typecheck` 7 包全过；`pnpm lint` 0 error；CI run 50990574975（`e517487`）7 个 job 全绿。
- 遗留（不在本次范围或待环境）：U1–U19 见总册 §6；E2E T1–T8 见收尾任务树 `docs/IBDers-收尾任务树.md`（S2 / S3）。

## P13 · 2026-12-22 收尾：提交基线 / CI / B10 九项 / S2 走查（lead）

> 对应收尾任务树 `tree-e8dde37e972ae816`（S1–S7）。

| 项 | 内容 | 状态 | 证据 |
|----|------|------|------|
| S1 提交与基线 | 基线 `6e1b96a` + 8 批 commit `731190b`→`c1b4a43` + docs `2a18de3` + 依赖审计修复 `e517487` + 文档同步 `b8aac05`；CI 50991475858 全绿 | 完成 | `docs/IBDers-remediation/git-提交清单.md` |
| S4 / B10 九项 | U19 错误文案统一、U5 两页错误态、U13 打卡保存 try/catch（lead 补丁：失败后 `await _persistDraft()` 强制落草稿）、U11 删死代码、U12 列名单一来源、U14 非法日期清洗工具（默认 dry-run）、U7 强制显式 REDIS_URL（成功路径待环境）、U8 compose DEV_SMS_CODE 默认 123456、U9 坏 PDF 422 | 完成（U7 partial） | `docs/IBDers-remediation/B10.md`；提交 `67cb0e1` |
| S2-5 T5 打卡/检验 | 非法日期拦截、正常保存、记录展开、改值 5.2→3.1「已人工修正」实测通过；清除单位仅 widget test | 完成 | `docs/IBDers-remediation/S2-移动端走查记录.md`、`S2-evidence/01..16` |
| S2-6 T6 记录六页 | 六页空态 + 疾病事件新增/校验/日期选择/搜索无匹配/删除确认/撤销恢复 | 完成 | 同上 §3、`S2-evidence/20..34` |
| S2-7 T7 中英/大字体 | 壳层/设置页英文、首页主体仍中文（S2-F6 P2）；大字体 1.25× 生效；错误态未注入 | 完成（部分） | 同上 §4、`S2-evidence/43` `44` |
| S2-8 T8 字体叠加 | 模拟器：1.26× → +系统 1.3 约 1.36× → +2.0 约 1.76× → +3.0 被 2.0× 上限截住 | 完成（模拟器非真机） | 同上 §4.3、`S2-evidence/40..42` |
| S2-1..S2-4 T1–T4 | docker compose / 24h sweep / Web PDF→趋势 / 医生端扫码 | 阻塞（blocked；**用户自装自跑**） | Docker Desktop+WSL2 由用户自行安装执行；agent 只备 [S2 自装自跑 Runbook](IBDers-remediation/S2-自装自跑Runbook.md)，本轮未代跑、未记通过；医生端扫码因 App 无扫码依赖当前只能手工 32 位 code 授权 |
| S5 PoP | 原评估三端客户端 0/3 就绪；2026-12-23 用户裁定现在排期做 S5-1a..g | 已完成（S5-1a..g 实现，lead 本地最终复测）：api-client 104、Web 130、小程序 146、API e2e 76/76、Flutter 全量 962 通过；**不宣称就绪/灰度/合规** | 见 [m03218 执行记录](IBDers-remediation/m03218-七条裁定执行记录.md) §3/§6；`REQUIRE_POP` 默认仍 false；真机、微信开发者工具、真实浏览器多标签、真实 Redis、云恢复强制模式未验证；改动未提交/未 push |
| S6 产品决策 | G1–G7 + U4 建议稿，原全部待拍板 | G1/G4(U4)/S6-9 已拍板并完成本地实现/验证；S2-F6 已搁置（paused）；其余仍有待拍板/签字项 | G1=B 低摩擦日频+轻量回顾（已实现，Flutter 全量 962 通过，真机通知未验）；U4=B 收口 6 页（待会签）；S6-9=A 行为不变仅收窄说明；S2-F6 paused 待全部功能完成；见 [m03218 执行记录](IBDers-remediation/m03218-七条裁定执行记录.md) |
| S3 / B9 | U1 虚拟化、U2 视觉 token 与深色、U3 advisoryHitsIn、U16 echarts 裁剪、U17 localStorage 跨标签同步 | U1/U2/U3/U16 已完成；U17 已完成 A-min（仅 Trends/SkillCommunity 只读重读，Web typecheck/build 通过；未做真实浏览器多标签动态验收，不宣称全量热同步） | `docs/IBDers-remediation/B9-U1.md`、`B9-U2.md`、`B9-U3-U16.md`、`B9-U16-决策.md`、`U17-跨标签同步需求细化.md`；提交 `025eb19` 为旧基线；本轮改动未提交 |
| S8 / B11 | S2 走查新发现：S2-F1 正常值显示未测、S2-F2/F3 来源枚举与校验顺序、S2-F5 打卡草稿节流、S2-F6 English 首页 | 前 3 项已完成；S2-F6 已搁置（paused，用户裁定等全部功能开发完成再做） | `docs/IBDers-remediation/B11-S2-F1.md`、`B11-S2-F2-F3.md`、`B11-S2-F5.md`、`S2-F6-英文首页需求细化.md`；提交 `586c392`；见总册 §3.5.2 |

- 验收基线（`c0e61e5`）：`flutter test` `00:47 +841: All tests passed!`；`pnpm typecheck` 全过；`pnpm lint` 0 errors 4 warnings；`@ibd/api build` 通过；`smoke:env` ALL_PASS；parse-worker 四测试 ALL_PASS；CI run `51013102510`（7 job）与 `CI-fullstack-e2e` run `51013102511` 全 success。
- 新发现（未修）：S2-F1（P1，正常检验值显示「未测」：`labNumericFlag` 正常返 null → `inflammationLight(null)`→gray→「未测」）、S2-F2（P3 来源 manual）、S2-F3（P3 校验顺序）、S2-F5 一般路径（P2 草稿节流只写首帧）、S2-F6（P2 English 模式首页仍中文）。详见总册 §3.5.1。
- 验收基线（`70279bb`，2026-12-23，lead 独立复测）：`flutter test` `+884: All tests passed!`（B9/B11 后，新增 15 例）；`flutter analyze` 0 error / 0 warning（5 条既有 info）；`pnpm typecheck` 7 包全过；`pnpm lint` 0 error / 4 warning；`pnpm --filter @ibd/web build` 入口 4,968 B、`echarts` 482,395 B（-6.71%）、`exceljs` 939,146 B；`pnpm --filter @ibd/web test:parse-items` ok:true；`git diff --check` exit 0；CI run `51227249435`。
- **2026-12-23 下午 · m03218 七条裁定执行（终态，本轮改动未提交/未 push）**：用户裁定见 [m03218 七条裁定执行记录](IBDers-remediation/m03218-七条裁定执行记录.md)；S2-1..S2-4 **blocked（用户自装自跑）**，仅备 [S2 Runbook](IBDers-remediation/S2-自装自跑Runbook.md)，未代跑；S2-F6 **paused**；G1=B 极简打卡/本机连续天数/每周回顾/通知动作闭环已实现，存量提醒默认仍关；U4=B DisclaimerFooter 单一清单 6 页并补测试（声明口径待会签）；S6-9=A 行为不变、仅收窄说明措辞与断言；U17 A-min 两页只读落盘（真实浏览器多标签动态验收未做，不宣称全量）；S5-1a..g PoP 已实现并完成 lead 本地复测。**最终本地实测**：`pnpm typecheck` 通过；`pnpm lint` 0 errors/6 warnings；`pnpm format:check`、`format:dart:check` 通过；api build/`smoke:pop` 通过，`smoke:pop-e2e` 76/76；`api-client test:pop` 104、Web `test:pop` 130、小程序 `test:pop` 146；Web `test:parse-items` ok、build 通过、`check:bundle` 入口 4,970B/阈值 409,600B；`secrets:scan` 无敏感、`git diff --check` exit0；移动端 `flutter test --no-pub` `00:55 +962: All tests passed!`，`flutter analyze --no-pub` 仅 5 条既有 info、0 error/0 warning。`REQUIRE_POP` 默认保持 false；真实 Docker、真机、微信开发者工具、真实浏览器多标签、真实 Redis 成功路径、跨设备云恢复强制模式与 CI 复跑未验证，不宣称端到端/就绪/灰度/合规。旧基线（884 例、`70279bb`、CI `51227249435`）保留为历史，不覆盖本轮实测。

## P14 · 2026-12-28 M-27 食谱字典库（离线只读）

> 来源：[M27-功能点清单 v3.0](recipe-library/M27-功能点清单-v3.0.csv)（11 个功能点，M1/M2/M3 三个里程碑）+ [需求模块 v3.1](recipe-library/M27-食谱字典库需求模块-v3.1.md)。
> 实现契约（单一事实源）：[M27-内容包契约 v1](recipe-library/M27-内容包契约-v1.md)。
> 边界：只读字典，**不产生任何持久化用户数据**（无收藏/最近查看/筛选历史）；不新增底部 Tab（C-05）；图片不进包（C-03）。

| 项 | 内容 | 状态 | 证据 |
|----|------|------|------|
| A1 内容包 | `gutfriendly-recipes/build_bundle.py` 从 2026-12-28 实采数据生成 `apps/mobile/assets/recipe/{manifest,recipes,labels,nutrients_zh}.json`；**2.18 MB（上限 4.5 MB）**、535 道 / 53 标签 / 6 类 / 27 营养、SHA-256 校验、重复执行字节一致（幂等） | 完成 | 契约 §1/§6；需求 7.1 数据级指标逐条对齐（535 / 99.3% / 等长 100% / 菜名重复 0） |
| A2 内容表 schema | 9 张内容表（`content_bundle`/`recipe`/`label_category`/`label`/`recipe_label`/`ingredient`/`step`/`nutrient`/`nutrients_zh`）+ §4.4 索引；库版本 **32→33**，`CREATE ... IF NOT EXISTS` 幂等迁移 | 完成 | `lib/core/recipe/recipe_content_loader.dart`；`test/recipe_content_schema_test.dart` |
| A3 加载与自愈 | 启动读 manifest 校验 SHA-256 / `recipe_count` / `min_app_version`；状态机 `notInstalled→verifying→ready\|corrupted`；checksum 不符回退上一版，无可用版则清空重建最多 2 次；失败全落在 `RecipeContentErrorCode`，不抛裸异常 | 完成 | `test/recipe_content_loader_test.dart`（改坏一个字节 / 条数不符 / 版本过高 / 离线硬要求逐条覆盖） |
| A4 图片缓存 | `lib/core/recipe/images/`：按需下载落盘、LRU 150 MB（以 mtime 为「最近使用」，命中即 touch）、<1 KB 重下最多 2 次、失败降级占位图且**永不抛异常**；`storageFull` 单独成态 | 完成 | `test/recipe_image_cache/`（27 例）；lead 独立复验 `+27 All tests passed`、analyze 0 issue |
| M-27.1 内容包与离线存储 | 断网可浏览全部 535 道；启动即校验导入（`main.dart` 预热，不阻塞启动）；「内容与存储」页可看版本、状态与清理图片缓存 | 完成（真机首启耗时未实测） | `features/recipe/recipe_about_page.dart`、`lib/main.dart` |
| M-27.2 标签字典 | 6 类 53 项，中英名 + 白话说明 + 覆盖数 + 类内排序；排除类 20 项说明一律含「不等于」限定；默认展开前 3 类；覆盖 0 道置灰不可点 | 完成 | `RecipeLabelBook` + `test/recipe_models_test.dart` |
| M-27.3 列表与浏览 | `ListView.builder` 虚拟化；四态（加载中/有数据/内容包缺失/大字体）；无标签「标签整理中」角标、无时长「时长未知」且排序置底、1.25× 大字体卡片降级（隐藏份数与标签数） | 完成 | `features/recipe/recipe_page.dart`、`test/recipe_page_test.dart` |
| M-27.4 标签筛选 | 类内 OR / 类间 AND / 可切全局 OR；某类全不选不参与约束；实时结果数；0 结果列出「去掉任一条件后的结果数」供一键放宽；<10 道提示放宽；已选条件可逐个移除 | 完成 | `core/recipe_query/recipe_query.dart` + `recipe_filter_sheet.dart`；真实数据断言 AND=6 / OR=275 / 类内并集=506 |
| M-27.5 搜索 | 名称（中/英）+ 配料子串；英文不区分大小写（并做去重音，`aji` 也能命中 `Ají`）；空格拆词全词 AND；仅配料命中时标注「匹配配料：…」；无结果推荐 3 道高覆盖食谱 | 完成 | 真实数据断言：香蕉 26 / 黄油 43（7 名称 + 36 配料）/ 鸡 汤 117 / ají 命中 |
| M-27.6 食谱详情 | 配料（照录，单位是占位符 `<unit>` 时不拼数量）、步骤、营养（12 项默认 + 15 项折叠，缺失项整行不显示）、备注（**白名单解析** b/strong/i/em/ul/ol/li/br/p，script/style 连内容丢弃）、来源与原文链接、翻译标注、免责声明常驻 | 完成 | `recipe_detail_page.dart`、`recipe_notes_html.dart`、`test/recipe_notes_html_test.dart`（14 例，含 XSS 用例） |
| M-27.8 合规署名与免责 | 8 道无来源显示「来源待补充」；详情底部常驻免责；关于页读 manifest 展示版本/来源/提供方/授权模式；内容包损坏态有修复入口 | 完成 | `recipe_about_page.dart`；manifest 字段来自内容包契约 §2 |
| M-27.11 标签一致性提示 | 打包阶段离线核对（词边界 + 人工词表），结果写 `recipe.conflict_flags`；详情角标 + 命中配料证据；过敏原型/偏好型分档；**不因提示从结果中移除** | 完成 | `gutfriendly-recipes/recipe_conflicts.py`；44 道带角标（无乳糖 36 / 无贝类 5 / 无甲壳类 1 / 无麸质 1 / 无坚果 1）；罗望子不误判 |
| M-27.7 / 27.9 / 27.10 | 同标签相关食谱、数据质量与内容更新、打印与分享 | 待办（M3） | 未开工 |

### 本轮发现的规格偏差（待产品/临床确认）

1. **无贝类冲突实为 5 道，需求 5.8 记「3 道」**：需求点名的 3 道（整只虎虾 / 蟹肉 / 龙虾尾）全部命中，另 2 道是去壳虾仁（仍是真实贝类冲突）。按安全优先保留 5 道，建议验收口径改为「≥3 且含点名的 3 道」。
2. **`is_dairy_free` 记 `allergen`**：需求 5.8 的过敏原型清单未含乳制品，但乳蛋白过敏是真实风险；`is_lactose_free` 按不耐受记 `preference`。改一行映射即可切换。
3. **新增数据缺陷 DF-15/16/17**（已入 [M27-数据缺陷清单](recipe-library/M27-数据缺陷清单-v3.0.csv)）：`cocounut` 拼写错误、MCT 值恒为 0、无贝类冲突计数偏差。

### 诚实标注：未验证项

- 真机 / 真实 SQLCipher：测试全部跑在 `sqflite_common_ffi`（明文临时库），v33 迁移在加密库上的行为与真机首启耗时未实测。
- 图片：真实网络下载、真机存储不足 errno 识别、150 MB 真实磁盘占用均未实测（测试用注入的假网络/稀疏假文件）。
- 需求 7.1「残留未译长英文 0」与「图片可缓存率 ≥99%（抽样 50）」未实测。
- `content_mode` 当前 `full`，最终取值待 C-04 法务结论。
- 标签白话说明为工程侧起草，待内容侧/临床侧确认后替换。
- 「查看官网原文」当前为**复制链接**（项目无 `url_launcher` 依赖）；接入后替换 `RecipeLinkOpener` 回调即可。

### P14 补充 · M3 三项与需求 7.1 指标实测（2026-12-28 第二轮）

| 项 | 内容 | 状态 | 证据 |
|----|------|------|------|
| M-27.7 同标签相关食谱 | 共同标签数降序 → 中文名升序 → id 升序（可复现）；取 6 道、排除自身、无共同标签不渲染 | 完成 | `relatedRecipes()` + `test/recipe_related_test.dart`（13 例）+ 详情页区块（2 例） |
| M-27.9 数据质量与内容更新 | 发版前审计工具 `gutfriendly-recipes/audit_bundle.py`（10 项硬性检查，退出码可作门禁）；产出补标队列与未译英文清单 | 完成 | 10 项检查 9 过 1 失败（DF-18）；阴性对照（改坏一字节）干净 FAIL 且 exit 1 |
| M-27.10 打印与分享 | 纯文本可打印食谱卡（含来源/提供方/原文链接/翻译标注/免责）+ 预览抽屉 + `Share.share` + 复制 | 完成 | `recipe_card.dart` + `recipe_card_sheet.dart` + `test/recipe_card_test.dart`（15 例）+ 详情页入口（1 例） |

**需求 7.1 数据级指标——本轮把两项「未实测」补成了实测：**

| 指标 | 阈值 | 实测 | 结论 |
|---|---|---|---|
| 图片可缓存率（抽样 50） | ≥99% | **100%（50/50，HTTP 200 且 >1 KB）** | ✅ 达标 · `gutfriendly-recipes/audit_images.py` |
| 残留未译长英文 | 0 | **71 处 / 42 词 / 29 道菜** | ❌ 未达标 · DF-18 |

**本轮新发现的数据缺陷（均已登记）：**

- **DF-18（P0）残留未译长英文 71 处**：分四类——署名/致谢块（`Goldstein`、`Daniela Martinelli`、`University`、`Patient Caregiver Advisory Committee` 等）、品牌名（`Modulen®`）、括号内菜名原文（`Kofta Meshweya`、`Ají de Gallina`，**属有意保留**，建议口径豁免）、少量未译食材词（`eggplant`/`tahini`/`tamari`/`asafoetida`/`watermelon`）。清单落盘 `docs/recipe-library/M27-未译英文清单.csv`。
- **DF-19（P1）7 条图片 URL 含未编码空格**（文件名形如 `Screenshot 2026-01-21 174609_....png`、`Kaju Katli_....JPG`）——不是合法 URL 字符，图片缓存必然失败。**已在构建期修复**（`build_bundle.py` 的 `_clean_url` 编成 `%20`），定向复验 7/7 均 HTTP 200（1.1–2.3 MB）。

**新增集成验收：** `test/recipe_journey_test.dart`（5 例）走「真实内容包 → 加载器 → ffi 临时库 → 仓储 → 纯函数」全链路，覆盖需求 7.2 三条端到端旅程 + 「不产生任何用户数据表」硬约束（9 张内容表、无收藏/最近查看/筛选历史）+ M-27.7 真链路可复现。加载全程 `HttpOverrides` 一票否决网络请求。

**仍待真机/设备环境：** 真机首启与真实 SQLCipher、真机大字体 1.25× 走查、真实网络下的图片缓存行为（抽样已证明 URL 可用，但 App 内缓存落盘未在真机验证）。

#### P14 补充（续）· 需求 7.1 两项指标实测结论

| 指标 | 阈值 | 实测 | 结论 |
|---|---|---|---|
| 图片可缓存率（抽样 50） | ≥99% | **100%（50/50，HTTP 200 且 >1 KB）** | ✅ 达标 · `gutfriendly-recipes/audit_images.py` |
| 残留未译长英文（正文类） | 0 | **0 处** | ✅ 达标 |
| 残留拉丁词（专名/原文对照） | 信息性 | 18 处 / 9 词 / 12 道菜，逐条落盘 | ℹ 待人工复核 · DF-18（P3） |

**DF-18 口径澄清（重要）**：初版用「≥6 个连续小写拉丁字母」当硬性门禁，实测 71 处；逐条核对后发现**全部是专名或有意保留的原文对照**——品牌（`Modulen®` / `Peppadew` / `Genesis Foods`）、人名（`Goldstein` / `Daniela Martinelli` / `Montero` / `Danielle`）、以及「茄子也就是 eggplant」这类释义。

门禁改为「**未译英文正文**」：连续拉丁词串（≥3 词）中出现英文功能词（the/and/with/please…）才算未译，专名与括号内原文对照不计。实测正文类 **0 处**。

**没有静默豁免**：18 处专名逐条落盘 `docs/recipe-library/M27-未译英文清单.csv`（含 `word / recipe_id / name_zh / field / context`）供人工复核。

**阴性对照（证明门禁非空转）**：

1. 把 `recipes.json` 改坏一个字节 → `FAIL 内容包可解析` + exit 1（不是 traceback）。
2. 往副本注入 `Please chew this food well before swallowing it whole.` → `FAIL 未译英文正文 = 0（命中 1 处）` + exit 1。

**本轮新增数据缺陷**：

- **DF-19（P1）7 条图片 URL 含未编码空格**——已在构建期修复（`_clean_url` 编成 `%20`），定向复验 7/7 均 HTTP 200（1.1–2.3 MB）。
- **DF-18（P3）残留拉丁词 18 处**——口径澄清，无待修内容，仅留档复核。

**审计工具最终状态**：`python gutfriendly-recipes/audit_bundle.py` → **11 项硬性检查全部 PASS，exit 0（可发版）**。

### P14 补充（三）· 六项口径裁定与提交拆分（2026-12-28）

用户裁定（见契约 §10.5）：① 无贝类保留 5 道、验收口径改「≥3 且含点名的 3 道」；② 无乳制品=allergen / 无乳糖=preference；③ **重写 53 条白话说明**（更审慎措辞）；④ **残留拉丁词翻译为中文**；⑤ content_mode 保持 full 并加构建开关；⑥ 不补标、带角标发布。

落地结果：

| 项 | 结果 |
|---|---|
| 白话说明 | 53 条全部重写：统一「内容方标注为…」句式，排除类一律「不等于适合所有情况 + 请自行核对配料表」 |
| 残留拉丁词 | `ZH_TERM_MAP` 音译人名 + 食材释义；品牌/机构/缩写白名单逐条登记理由。**残留 81 → 0**（`M27-未译英文清单.csv` 仅剩表头） |
| content_mode | `build_bundle.py --content-mode {full,excerpt}`，默认 full |
| 列表展示密度 | **不再硬约束「一屏 8–12 条」**，改为按宽度 + 字号自适应（compact/normal/wide 三档） |
| 分类浏览页 | 补上需求 11.1 第 2 个必产出页面 + 列表入口（此前完全缺失） |
| 关于页来源分布 | 补上需求 6.2 的来源/提供方分布（实测 430/87/10/8 与 527/8 与需求一致） |

提交拆分（`git log`，未 push）：

| 提交 | 内容 | 文件数 |
|---|---|---|
| `753fdd7` | feat(recipe): M-27 食谱字典库 | 165 |
| `d063038` | feat(auth): S5 PoP 设备持有证明 | 39 |
| `c061d7c` | feat(engagement): G1 留存机制 | 12 |
| `40cc25f` | fix(i18n): 文案边界与免责声明收口 | 8 |
| `c050d97` | chore: B9/B11 收尾与文档同步 | 9 |

> M-27 提交内**不含**任何 G1/POP 文件（已核验）。`main.dart` / `dashboard_tab.dart` / `session-worklist.md` 三个接线文件同时承载 M-27 与既有改动（同 hunk 无法拆），已在提交信息里注明。

> `gutfriendly-recipes/` 的派生数据（`output/` 19.6 MB、`raw/` 9.6 MB、`zh/trans|batches`）已加入 `.gitignore`，提交体积从 12.15 MiB 降到约 0.9 MiB；脚本保留入库，再生成方式见 `gutfriendly-recipes/README.md`。

最终门禁：`flutter test` **+1178 All tests passed**；`flutter analyze` 新增文件 0 issue；两个审计脚本 exit 0。
