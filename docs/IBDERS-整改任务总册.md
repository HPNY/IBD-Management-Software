# IBDers 整改任务总册

 > 版本：v1.2（2026-12-23）｜编制：spec-b6｜归属：G0（task-25）/ S7 收尾（lead）｜v1.1 lead 复核修订：关闭 U6/U15、同步 B5 与 G0 收口；v1.2 lead 追加：B9（U1/U2/U3/U16）与 B11（S2-F1/F2/F3/F5）完成并回填 §3.5.2 与 §5.2、§5.4，附录复核命令期望值按现状校准，§6.2/§6.4 口径同步至 884 例；v1.3（2026-12-23 m03218 裁定执行）追加 U17 A-min、S2 blocked「用户自装自跑」+ Runbook、S2-F6 paused、G1=B/U4=B/S6-9=A 拍板、S5-1a..g PoP 实现与验证，详见文末「v1.3 本轮执行结果」
> 覆盖范围：`docs/IBDers-使用体验与产品缺口分析报告.md` §5 问题清单全量（33 条）+ §6.4 工程侧四条前置修复
> 数据来源：B1–B8 八个批次规格与其 §5 实施记录 / §6 验收记录，逐条抄录，未估算、未补数
> 证据口径：**自动化** / **静态核对** / **待真机或待 docker** 三类，全文严格区分，静态核对不冒充自动化

---

## 0. 口径与对账

### 0.1 本册是什么

本册不重复各批规格，只做三件事：

1. **对账**：报告 §5 的每一条问题，落到「哪个批次 / 什么状态 / 哪条验收证据」。
2. **索引**：把散在 8 个 B*.md 里的验收结果集中成一张可复跑的证据表。
3. **排雷**：核对跨批共用文件，指出真实冲突、已处置冲突与「归属不可判定」的灰区。

### 0.2 三条证据分级（全文统一）

| 级别 | 定义 | 判定标准 | 本册标记 |
|---|---|---|---|
| 自动化 | 一条命令跑完，退出码与输出可直接判定 | 有明确命令 + 期望输出；他人可复跑 | `自动化` |
| 静态核对 | 读代码 / 读产物 / grep 计数，人工判定 | 结论依赖读代码，无运行时行为验证 | `静态核对` |
| 待真机或待 docker | 本机不具备执行条件，明确未执行 | 必须写清缺什么、补跑方法 | `待真机` / `待 docker` |

**纪律**：任何一条结论只挂一个级别。同一验收项若两种证据并存（例如「自动化证据 + 静态核对替代」），拆成两行列。

### 0.3 条数对账：报告实际 33 条，不是 32 条

派单口径写的是「32 条（P0 7 / P1 15 / P2 10）」。逐行实测报告 §5 后，实际是 **33 条**：

| 分段 | 报告行号 | 实测条数 | 派单口径 | 差异 |
|---|---|---|---|---|
| P0 | `:165` / `:168` / `:171` / `:174` / `:177` / `:180` / `:183` | 7 | 7 | 0 |
| P1 | `:190`–`:204`（表格 15 行） | 15 | 15 | 0 |
| P2 | `:208`–`:218`（`- ` 列表） | **11** | 10 | **+1** |
| 合计 | | **33** | 32 | +1 |

复核命令：

```powershell
$l = Get-Content 'docs/IBDers-使用体验与产品缺口分析报告.md'
($l[207..218] | Where-Object { $_ -match '^- ' }).Count   # => 11
($l[189..203] | Where-Object { $_ -match '^\| P1-' }).Count # => 15
```

**本册以实测 33 条为准，逐条映射，一条不落。** 多出的 1 条是 P2 的第 11 条（`:218` DisclaimerFooter 挂载点与 `kInterpretationPages` 声明数不一致）。

另需注意：报告 P2 原本**没有编号**，各批规格用了互不相同的临时编号（P2-2 / P2-5 / P2-6 / P2-8 / P2-9 / P2-10 / P2-11…）。
`docs/IBDers-remediation/B3-决策.md` §0（`:9`-`:27`）已定案为 **P2-A … P2-K** 共 11 条，本册一律使用该规范 ID，并在每行标注报告行号。
特例：B6 的「P2-11」不是报告 P2 列表里的条目，而是 **P1-13（`:202`）+ §6.4.4（`:245`）**，即三端零构建门禁（B6-决策 第 1 条已确认）。

### 0.4 未覆盖口径

「未覆盖」不等于「不是问题」，分三类，详见 §5：

- **未分配（登记未修）**：报告点了名，没有任何批次承接 → P2-D / P2-E / P2-J / P2-K。
- **产品级缺口**：需要产品决策而非工程修复 → P0-7。
- **部分覆盖**：批次做了主体，但明确留了尾巴 → P1-5（7/8 页）、P1-11、P1-12、P1-14（仅设计）。

---

## 1. 总览

### 1.1 批次总表

| 批次 | 主题 | 覆盖问题 | 规格行数 | 实现任务 | 验收任务 | 状态 |
|---|---|---|---|---|---|---|
| B1 | 入口与导航一致性 | P0-1 | 397 | task-9 ✅ | task-10 ✅ | 完成 |
| B2 | 核心流程健壮性（打卡 / 检验录入） | P0-3、P0-4、P1-2、P1-3 | 905 | task-11 ✅ | task-12 ✅ | 完成 |
| B3 | 数据可信度与删除闭环 | P1-4、P2-A、P2-B、P2-C | 880 | task-13 ✅ + task-26 ✅ | task-14 ✅ + task-28 ✅ | 完成 |
| B4 | 解析失败隐私闭环 | P0-5、P2-G | 701 | task-15 ✅ | task-16 ✅ | 完成 |
| B5 | 身份模型与越权修复 | P0-6、P1-14、P1-15、P2-H | 867 | task-17 ✅ | task-18 ✅ | 实现与验收均已收口（F1 已补 DER 归一化 + smoke 入 CI；F2 仅登记 U8） |
| B6 | Web 端可用性与工程化 | P0-2、P2-F、P1-13（与 B7 共担） | 793 | task-19 ✅ | task-20 ✅ | 完成 |
| B7 | 多端协同：小程序与医生端 | P1-7 … P1-13、P2-I | 790 | task-21 ✅ | task-22 ✅ | 完成 |
| B8 | 无障碍与国际化 | P1-1、P1-5、P1-6 | 510 | task-23 ✅ + task-27 ✅ | task-24 ✅ | 完成 |
| G0 | 治理与总册 | 全部 | 本文件 | task-25 ✅ | — | 本册 |
| B10（后续） | 收尾九项：U19、U5、U13、U11、U12、U14、U7、U8、U9 | §5.2 遗留 | — | b10-fix（S4-1..S4-9）✅ | lead 复测 + CI ✅ | 已提交 `67cb0e1`（2026-12-22）；U7 成功路径待 Redis≥5 环境补测；详见 §3.5.1 |
 | B9（后续） | 性能与视觉专项：U1、U2、U3、U16、U17 | §5.2 遗留 | `B9-U1.md` / `B9-U2.md` / `B9-U3-U16.md` / `B9-U16-决策.md` / `U17-跨标签同步需求细化.md` | b9-perf / b9-visual / b9-cleanup / spec-u17 ✅ | lead 复测 ✅ | U1/U2/U3/U16 完成；U17 继 blocked/需求细化后，2026-12-23 用户拍板做 A-min 并已实施（仅 Trends/SkillCommunity 两页只读重读，不宣称全量同步）；详见 §3.5.2 与「v1.3 本轮执行结果」 |
 | B11（后续） | S2 走查新发现：S2-F1 / S2-F2+F3 / S2-F5 / S2-F6 | §3.5.1 走查新发现 | `B11-S2-F1.md` / `B11-S2-F2-F3.md` / `B11-S2-F5.md` / `S2-F6-英文首页需求细化.md` | b11-lights / b11-small / b11-draft / spec-i18n ✅ | lead 复测 + 全量 884 例 ✅ | 已修 3 项；S2-F6 保持需求细化结论，用户 2026-12-23 裁定先搁置（paused），待全部功能开发完成再做；本轮未实施 |

任务板共 36 个任务（task-1..task-25 为 B1–B8 与 G0，task-29..task-36 为 B9/B11/S5/S6 需求细化），B1–B8 与 G0 的 25 个任务 **全部 completed**。

> 2026-12-22 后续：B10 九项已由子代理 b10-fix 交付、lead 复测并补丁后提交（`67cb0e1`）；S2 移动端模拟器走查（T5–T8）已完成，结论回填在 §3.5 与 §3.5.1。

> 2026-12-23 后续：B9（U1/U2/U3/U16）与 B11（S2-F1/F2/F3/F5）已交付并由 lead 整合复测（884 例全绿），已按 3 个 commit 提交并 push（`025eb19` / `586c392` / `70279bb`，CI run `51227249435` 全 7 job 绿）；U17 与 S2-F6 转需求细化后 blocked。
>
> 2026-12-23 下午 v1.3：用户已就 m03218 七条裁定拍板（G1=B 低摩擦日频+轻量回顾、U4=B 单一事实源收口 6 页、S6-9=A 维持简洁模式隐藏行为）；U17 做 A-min；S2-F6 paused；S2-1..S2-4 维持 blocked 并备注「用户自装自跑」、只备 Runbook；S5-1a..g 已实现并由 lead 完成本地最终复测；`REQUIRE_POP` 默认仍 false，不宣称三端就绪/灰度/合规。以下 §3.5.2/§5.2/§6 的旧基线描述保留，最新状态与证据见文末 v1.3 追加节。

### 1.2 覆盖矩阵

| 类别 | 总数 | 已覆盖 | 部分覆盖 | 未分配 | 产品级 |
|---|---|---|---|---|---|
| P0 | 7 | 6 | 0 | 0 | 1（P0-7） |
| P1 | 15 | 12 | 3（P1-5 / P1-11 / P1-12） | 0 | 0 |
| P2 | 11 | 7 | 0 | 4（P2-D/E/J/K） | 0 |
| 合计 | 33 | 25 | 3 | 4 | 1 |

### 1.3 风险分布（按各批 §0 自评）

| 风险等级 | 问题数 | 条目 |
|---|---|---|
| 高 | 3 | P0-5（删除不可逆）、P0-6（越权 + 身份模型）、P2-B 用药删除（中高） |
| 中 / 中高 | 14 | P0-1、P0-2、P0-3、P1-2、P1-3、P1-4、P1-7、P1-9、P1-10、P1-11、P1-12、P1-14、P2-G、P2-H |
| 低 / 低-中 | 11 | P0-4、P1-1、P1-5、P1-6、P1-8、P1-13、P2-A、P2-C、P2-F、P2-I、P1-15 |

**不可单独回滚的条目（2 条，实施时必须注意）**：

- **P0-6**：`parse` 归属校验可独立回滚；但 `REQUIRE_POP` 强制依赖客户端改造，**不能单独回滚**（B5 §0）。
- **P2-B 用药删除**：可回滚，但建议**单独 commit**，因为它依赖 `adverse_events → medications` 的 `ON DELETE CASCADE` 语义。

---

---

## 2. 问题 → 批次 → 状态 全映射

> 状态取值：`已覆盖`（有实现 + 有验收证据）/ `部分覆盖`（主体完成，有明确尾巴）/ `实现完成待验收` / `仅设计` / `未分配` / `产品级`。
> 「报告行」列直接指报告 §5 的行号，便于回查原文。

### 2.1 P0 —— 7 条（最高优先级）

| 编号 | 报告行 | 问题摘要 | 批次 | 状态 | 证据出处 |
|---|---|---|---|---|---|
| P0-1 | `:165` | 简洁模式把「录入检验 / 检验记录」一起塞进 `if (!simple)`，检验（活动度卡的数据来源）整体不可达 | B1 | 已覆盖 | B1.md §5.2 `:329`、§6 `:364` |
| P0-2 | `:168` | Web 趋势图只读本机 localStorage，而解析成功后只写服务端，主路径永远没数据 | B6 | 已覆盖 | B6.md §5.2 `:583`、§6 `:676` |
| P0-3 | `:171` | 打卡页 `_loadExisting()` 无异常边界，读失败时永久转圈、保存条消失 | B2 | 已覆盖 | B2.md §5.2 `:839`、§6 `:881` |
| P0-4 | `:174` | 检验日期自由文本零校验，与记录页的 `^\d{4}-\d{2}-\d{2}$` 两套标准 | B2 | 已覆盖 | B2.md §5.2 `:839`、§6 `:881` |
| P0-5 | `:177` | 解析失败 / 队列不可用 / 用户永不确认，三条路径都不删 PDF 原件 | B4 | 已覆盖（24h 时序待 docker） | B4.md §5.3 `:546`、§6 `:678` |
| P0-6 | `:180` | 匿名铸会话（appUserId 当凭据）+ `parse.list` 不校验归属 | B5 | 已修复并验收（S1/S2 落地；`REQUIRE_POP` 默认仍 `false`，属对外口径限制） | B5.md §5.2 `:680`、§6 `:774` |
| P0-7 | `:183` | 无留存机制（无 onboarding / 连续打卡 / 回顾，用药提醒默认关） | — | **产品级，不覆盖** | 报告 §4.3 `:137` |

**P0-6 的尾巴必须写明**：B5 已把 `parse` 模块改为 `resolveOwnedPatientId`（`parse.service.ts:82-88`、`:213-214`），但 `REQUIRE_POP` 默认值**仍是 `false`**（`auth.service.ts:217`），只新增了 `REQUIRE_POP_AUDIT` 观察模式（`:221`）。原因（B5 §5.3 D8）：小程序无 WebCrypto，三端未就绪，强行改默认会让生产全端 401。因此 §6.4 第 ③ 条**只完成了一半**。

### 2.2 P1 —— 15 条

| 编号 | 报告行 | 问题摘要 | 批次 | 状态 | 证据出处 |
|---|---|---|---|---|---|
| P1-1 | `:190` | 大字体开关用 `TextScaler.linear` **替换**而非相乘系统字号 | B8 | 已覆盖 | B8.md §5.5 `:400`、§6 `:440` |
| P1-2 | `:191` | 补录只能填 4 项，其余 21 字段无写入口 | B2 | 已覆盖 | B2.md §5.2 `:839`、§6 `:881` |
| P1-3 | `:192` | 检验数值录错后无法修改，只能删整份重录 | B2 | 已覆盖 | B2.md §5.2 `:839`、§6 `:881` |
| P1-4 | `:193` | 六类记录（疾病/不良反应/就诊/免疫/营养/心理）无编辑无删除 | B3 | 已覆盖 | B3.md §5.3 `:750`、§6 `:782`、§7 `:856` |
| P1-5 | `:194` | 错误态普遍缺失或落在首屏之下 | B8 | **部分覆盖（8 页已接入，另有 23 处内联未接入，见 U19）** | B8.md §5.5 `:400`、§6 `:440` |
| P1-6 | `:195` | 中英切换只换壳（B8 后 zh/en 各 142 key：壳层 40 + 设置页 102 + 首页 4；报告原写 48 偏高） | B8 | 已覆盖（业务页仍未接入 i18n，属范围口径） | B8.md §5.5 `:400`、§6 `:440` |
| P1-7 | `:196` | 三端数据完全不通（Web / 小程序 / App 三套本机身份） | B7 | 已覆盖（走 B 方案，统一账号未做） | B7.md §5.2 `:693`、§6 `:744` |
| P1-8 | `:197` | 小程序「关联微信」是假状态（无网络请求、模板 ID 占位） | B7 | 已覆盖（删除该模块） | B7.md §5.2 `:693`、§6 `:744` |
| P1-9 | `:198` | 小程序注射页永远空（`ibd_mini_injections` 全仓无写入点） | B7 | 已覆盖（删页面 + 入口改本机数据） | B7.md §5.2 `:693`、§6 `:744` |
| P1-10 | `:199` | 医生端「二维码」是纯文本 | B7 | 已覆盖（接 `qrcode` 依赖出真图） | B7.md §5.2 `:693`、§6 `:744` |
| P1-11 | `:200` | 医生端详情 = 原始 JSON（无分页/搜索） | B7 | **部分覆盖**（前端已结构化；服务端补字段超范围） | B7.md §5.2 `:693`、§6 `:744` |
| P1-12 | `:201` | 审计有服务端、无 UI | B7 | **部分覆盖**（前端已加入口；`GET /doctor-data/audits` 为前置依赖） | B7.md §5.2 `:693`、§6 `:744` |
| P1-13 | `:202` | 三端零构建门禁 + web 单 chunk 2.19 MB | B6 + B7 | 已覆盖（两批共担，单一实现） | B6.md §5.2 `:583`、B7.md §6.3 `:776` |
| P1-14 | `:203` | 生产无患者登录，换机即失联 | B5 | **仅设计，不实现** | B5.md §1.2 `:229`、§5.4 `:717` |
| P1-15 | `:204` | env-guard 非生产整体跳过，模板值 `change-me-*` 放行 | B5 | 已覆盖 | B5.md §5.2 `:680`、§6 `:774` |

**P1-5 的尾巴（lead 已核实）**：B8 自述「7/8 页」，磁盘实测 `ibdErrorMessage(` 已接入 `lab_records:64`、`symptom:248`、`trend:150`、`medication:56,111`、`settings/followup:57`、`todo:60`、`records/disease:59`，而 `records/encounter_page.dart:57` 与 `records/immunization_page.dart:58` **仍写 `_note = '读取就诊记录失败：$e'` / `'读取记录失败：$e'`** → 第 8 页就是这两页。同时 `features/` 下还有 21 处同类内联（见 U19），说明「8 页」只是 B8 的范围口径，不是全量覆盖。

**P1-13 的归属**：报告把它列为单条，实际由 B6 与 B7 共担。磁盘核对结论是「同一目标、单一实现」，不是两份配置：`apps/web/vite.config.ts` 只有一份 `manualChunks`（`:20`），`.github/workflows/ci.yml` 只有一个 `web-build` job（`:133`）。B6 负责 `check:bundle` 门禁与 web 拆包，B7 负责 doctor-web / miniapp 的 build 步骤。

### 2.3 P2 —— 11 条（规范 ID：P2-A … P2-K，源自 B3-决策.md §0）

| 规范 ID | 报告行 | 问题摘要 | 批次 | 状态 | 证据出处 |
|---|---|---|---|---|---|
| P2-A | `:208` | 检验保存按钮不吸附（在 ListView 末尾，要滚过 26 个 chip） | B3 | 已覆盖 | B3.md §1.4 `:567`、§6 `:782` |
| P2-B | `:209` | 量表 / 排便细表 / 用药记录无删除（用药只能停用） | B3 | 已覆盖（用药走守卫式删除） | B3.md §1.2 `:301`、§6 `:782` |
| P2-C | `:210` | 无搜索 / 无 Dismissible / 无长按菜单 / 无撤销 | B3 | 已覆盖（搜索 + 5 秒撤销） | B3.md §1.3 `:528`、§6 `:782` |
| P2-D | `:211` | 用药历史与复查列表用 `for` 展开进 `Column`，多年数据卡顿 | — | **未分配（性能债）** | 磁盘实测仍在，见 §5.2 |
| P2-E | `:212` | 组件与 token 不统一，深色模式部分失效 | — | **未分配（视觉债）** | 磁盘实测仍在，见 §5.2 |
| P2-F | `:213` | Web 无 ErrorBoundary + 导航硬编码 `/lab-panels.html` 404 | B6 | 已覆盖 | B6.md §5.2 `:583`、§6 `:676` |
| P2-G | `:214` | `parse-worker` pymupdf 缺失时静默返回空文本 | B4 | 已覆盖（改为显式 failed） | B4.md §5.3 `:546`、§6 `:678` |
| P2-H | `:215` | `parse-worker` 无鉴权 + Redis 无 TLS / 无 db | B5 | 已覆盖 | B5.md §5.2 `:680`、§6 `:774` |
| P2-I | `:216` | `api-client` 缺 sync/symptom/medication/injection/records/doctor 方法 | B7 | 已覆盖（+46 个方法） | B7.md §5.2 `:693`、§6 `:744` |
| P2-J | `:217` | `copy_policy.dart:43` 的 `advisoryHitsIn` 生产 0 调用 | — | **未分配（死代码）** | 磁盘实测仍在，见 §5.2 |
| P2-K | `:218` | `DisclaimerFooter` 挂 6 处 vs `kInterpretationPages` 声明 5 个 | — | **未分配（清单不一致）** | 磁盘实测仍在，见 §5.2 |

### 2.4 §6.4 工程侧四条前置修复的对账

报告 §6.4（`:240`-`:245`）把工程侧收敛成四条前置修复。逐条对账：

| # | 前置修复 | 承接 | 状态 | 缺口 |
|---|---|---|---|---|
| ① | 修 P0-1 / P0-3 / P0-4 | B1、B2 | ✅ 完成 | 无 |
| ② | 修 P0-5：`markFailed` / 队列不可用 / 超时都删原件 + 24h 未确认自动清理 | B4 | ✅ 代码完成 | 24h 真实时序**待 docker**（A11 未执行） |
| ③ | 修 P0-6：`parse.list` 改 `resolveOwnedPatientId`、`REQUIRE_POP` 默认 true、恢复流程不拿用户输入当身份 | B5 | ⚠️ 半完成 | 归属校验已改；**`REQUIRE_POP` 默认仍 false**；「恢复流程」属 P1-14，仅设计 |
| ④ | 补三端 build 门禁 + web 拆 chunk | B6 + B7 | ✅ 完成 | 无（入口 2,186.93 kB → 4,968 B） |

### 2.5 未覆盖汇总

| 编号 | 报告行 | 类型 | 为什么没做 | 下一步 |
|---|---|---|---|---|
| P0-7 | `:183` | 产品级缺口 | 需要产品决策（留存机制是什么、推送由谁做），不是工程修复 | 单独立项 |
| P2-D | `:211` | 性能债 | 报告定性为「多年数据才卡顿」，非缺陷 | 建议并入 P2-E 一起做列表虚拟化 |
| P2-E | `:212` | 视觉债 | 涉及全 App token 收口，影响面大 | 单独立项（视觉专项） |
| P2-J | `:217` | 死代码 | 无生产调用，删或接线都需产品口径 | 建议删除或在 P2-E 一并收口 |
| P2-K | `:218` | 清单不一致 | 6 vs 5 需产品确认「哪一页不该挂」 | 单独立项 |


---

## 3. 验收证据索引

### 3.1 全项目证据强度总评

| 维度 | 覆盖情况 |
|---|---|
| 单元 / Widget 测试 | ✅ 强。Flutter 全量 825 例全绿；B6 另用 node 脚本对真实产物 chunk 跑 18 条数据层断言 |
| 构建门禁 | ✅ 强（本次新增）。web / doctor-web / miniapp 三端 build 全部进 CI，入口 chunk 有 400 kB 硬阈值 |
| 静态核对 | ⚠️ 中。大量结论靠 grep 计数与读码，无法证明运行时行为 |
| 端到端 | ❌ 几乎全空。真实 PDF → 解析 → 趋势、医生端扫码闭环、三端数据互通，均未跑通 |
| 真机 / 移动端 UI | ❌ 空。无 Visual Studio 工具链、无真机；仅 B1 用过 Android 模拟器 `uiautomator dump` |
| docker 全栈 | ❌ 空。本机未装 docker，B4 的 24h 时序与 B5 的 compose 均未执行 |

**一句话**：这套整改的证据是「单测 + 构建 + 静态核对」三件套，**不是**「端到端验证」。对外汇报时必须这样表述。

### 3.2 逐批索引

| 批次 | 验收项 | 自动化 | 静态核对 | 待真机/docker | 结论 | 出处 |
|---|---|---|---|---|---|---|
| B1 | A1–A6（6 项） | A1、A2、A3 | A4 | A5、A6（模拟器已做，真机未做） | 全通过 | B1.md §5.2 `:329`、§6 `:364` |
| B2 | A1–A15 | A1–A10、A15 | A8、A9、A10 | A11–A14（有等价自动化替代） | 全通过，无返工 | B2.md §5.2 `:839`、§6 `:881` |
| B3 | A1–A12 | A1–A7 | A4–A7、A12 | A8–A11 | 全通过，无返工 | B3.md §5.3 `:750`、§6 `:782`、§7 `:856` |
| B4 | A1–A12 | A1–A5、A6、A8、A9、A12 | A3、A7、A10 | **A11（24h 时序）** | 通过，无返工 | B4.md §5.3 `:546`、§6 `:678` |
| B5 | A1–A11 | A1–A9 | A7、A10（替代）、A11 | **A10（docker compose）** | 通过，无返工 | B5.md §5.2 `:680`、§6 `:774` |
| B6 | A1–A10 | A1、A2、A3、A4、A5、A6、A8、A9 | A8 | **A7（端到端）** | 通过，无返工 | B6.md §5.2 `:583`、§6 `:676` |
| B7 | A1–A12 | A1、A3、A4、A5、A6、A7、A8、A9、A10 | A2、A12 | **A11（跨端闭环）** | 通过；A2 为 lead 已接受偏差 | B7.md §5.2 `:693`、§6 `:744` |
| B8 | A1–A10 | A1、A4、A5、A6 | A1、A3、A4、A7、A9 | **A6–A9 人工步骤** | 通过（P1-5 为 7/8 页） | B8.md §5.5 `:400`、§6 `:440` |

### 3.3 可复跑自动化命令清单（本册推荐作为回归基线）

按「一条命令 + 期望输出」给出，全部来自各批 §5/§6 的真实记录。

| # | 命令 | 期望输出 | 覆盖 |
|---|---|---|---|
| C1 | `cd apps/mobile; flutter test` | `+825: All tests passed!` | 全 App 回归基线（B2 §6、B3 §6、B8 §6 复跑均为此数） |
| C2 | `flutter test test/p0_1_simple_mode_lab_test.dart` | `+5: All tests passed!` | P0-1 |
| C3 | `flutter test test/error_state_test.dart` | `+13: All tests passed!` | P1-5 |
| C4 | `flutter test test/text_scaler_compose_test.dart` | `+4: All tests passed!` | P1-1 |
| C5 | `flutter test test/record_actions_repo_test.dart` | `+18: All tests passed!` | P1-4 / P2-B / P2-C |
| C6 | `flutter test test/parse_source_purge_test.dart` | `+5: All tests passed!` | P0-5（移动端清理） |
| C7 | `flutter test test/lab_entry_unified_test.dart` | `+25: All tests passed!` | P2-A（ensureVisible 不抛错） |
| C8 | `cd apps/mobile; flutter analyze` | `0 error / 0 warning / 9 info`（exit=1） | 静态质量基线 |
| C9 | `pnpm typecheck`（仓库根） | 7 个包全部 `Done`，exit 0 | 全仓类型 |
| C10 | `pnpm lint`（仓库根） | `✖ 4 problems (0 errors, 4 warnings)`，exit 0 | 全仓 lint |
| C11 | `pnpm --filter @ibd/web build` | `✓ 630 modules transformed`，入口约 4.9 kB | P1-13 拆包 |
| C12 | `pnpm --filter @ibd/web check:bundle` | `entry OK assets/index-XXXX.js 4968B`，exit 0 | P1-13 体积门禁（阈值 400 kB） |
| C13 | `pnpm --filter @ibd/doctor-web build` | `✓ built in 2.85s`，入口 184.72 kB | P1-13 门禁 |
| C14 | `pnpm --filter @ibd/miniapp build:weapp` | `Compiled successfully`，`dist/app.json` pages=4 / tabBar=4 | P1-13 门禁 |
| C15 | `cd services/parse-worker; .venv/Scripts/python.exe -m app.tests.test_pdf_engine` | `ALL_PASS`（含 `test_health_reports_pymupdf OK True`） | P2-G |
| C16 | `pnpm --filter @ibd/api smoke:parse-source-purge` | `PARSE_SOURCE_PURGE_SMOKE PASS` | P0-5（服务端 sweep） |
| C17 | `node services/api/scripts/parse-ownership-smoke.ts` | `{ "ok": true, "listCrossUser": "404", "enqueueCrossUser": "404", "ownJobs": 1, "foreignJobHidden": true }` | P0-6（越权） |
| C18 | `node services/api/scripts/pop-smoke.ts` | 12 项全 `true` | P0-6（PoP 签名） |
| C19 | `pnpm --filter @ibd/api env-guard-smoke` | 18 用例 + `ALL_PASS` | P1-15 |

**C1–C19 全部为「自动化」级别**：有命令、有期望输出、退出码可判定、他人可复跑。

### 3.4 静态核对清单（读码 / grep 计数，非运行时验证）

| # | 检查 | 命令 / 方法 | 实测结果 | 覆盖 |
|---|---|---|---|---|
| S1 | 简洁模式旧文案已删 | `rg "简洁模式会隐藏次要入口与卡片" apps/mobile` | 0 命中 | P0-1 |
| S2 | 大字体改为相乘 | `rg -n "TextScaler.linear" apps/mobile/lib/main.dart` | 0 命中；`core/ui/accessibility.dart:68` 为 `system.scale(fontSize * appScale)` | P1-1 |
| S3 | 内联 `$e` 收敛 | `rg -rn "'\$e'"` 于 features/{lab,symptom,analysis,medication,settings,todo,records} | 1 命中（`analysis/ai_rules_page.dart:115`，范围外） | P1-5 |
| S4 | 检验日期统一校验 | `rg -n "normalizeLabDate" apps/mobile/lib` | 4 处（`:213` 定义、`:604`、`:884`、`:886`） | P0-4 |
| S5 | 记录编辑白名单 | `rg -n "editableColumns" apps/mobile/lib` | 10 处；`adverse_events` 剔除 `medication_id`（`:530-537`） | P1-4 |
| S6 | 保存按钮吸附 | `rg -n "IbdStickyAction" apps/mobile/lib/features/lab/lab_entry_page.dart` | 1 处（`:1384`）；`ScrollController()` 0 命中 | P2-A |
| S7 | 撤销窗口 | `rg -n "kRecordUndoWindow" apps/mobile/lib/core/ui/record_actions.dart` | `:16` = `Duration(seconds: 5)` | P2-C |
| S8 | 未引入 Dismissible / 长按 | `rg -n "Dismissible|onLongPress" apps/mobile/lib/features/records` | 0 命中 | P2-C |
| S9 | 门禁非恒真 | 篡改真实 dist 入口为 500,000 B 后跑 C12 | exit 1 + `index-FAKEBIG.js 500000B exceeds 400kB` | P1-13 |
| S10 | 门禁能识别无 script | 删掉 dist/index.html 的 `<script>` 后跑 C12 | exit 1 + `entry script not found in dist/index.html` | P1-13 |
| S11 | 首屏不含重依赖 | `Select-String 'echarts|exceljs' apps/web/dist/index.html` | NONE；只 modulepreload `react-*.js` | P1-13 |
| S12 | Redis 不再暴露端口 | `rg -n "6379:6379" docker-compose.yml` | 0 命中 | P2-H |
| S13 | worker token 校验 | `rg -n "WORKER_TOKEN_HEADER" services/parse-worker/app/main.py` | 3 处（`:28`、`:43`、`:307`） | P2-H |
| S14 | 解析引擎不再静默 | `rg -n "pdf_engine_unavailable|PdfEngineUnavailable" services/parse-worker/app` | 3 处（`:18`、`:224`、`:324`） | P2-G |
| S15 | 跨用户越权已堵 | 改前 / 改后跑 C17 | 改前 exit 1（`list() with a foreign patientId must be 404, got `）；改后 exit 0 | P0-6 |
| S16 | 源码删除标记只在 deleteSource 内 | `rg -n "sourceDeleted: true" services/api/src/modules/parse/parse.service.ts` | 仅 `:300`、`:304`；`markFailed` 0 命中 | P0-5 |
| S17 | Web 空态双入口 | headless Chrome `--dump-dom` 渲染 `/` | 出现「暂无本机检验数据」+ `/parse` + `/export` + 「数据只存本机」 | P0-2 |
| S18 | 导航无 404 项 | 同上 | 6 个导航项，无 `lab-panels`、无「检验套餐模板」 | P2-F |
| S19 | ErrorBoundary 兜底 | 注入 `throw new Error("B6-A9-probe")` 后渲染 | 出现「页面加载失败 / B6-A9-probe / 重新加载 / 返回首页」，非白屏 | P2-F |
| S20 | 共用文件单一实现 | `rg -c "manualChunks" apps/web/vite.config.ts` / `rg -c "web-build" .github/workflows/ci.yml` | 各 1 处（`:20` / `:133`） | P1-13 跨批 |

**S17–S19 的级别说明**：这三项用本机 Chrome headless `--dump-dom` 跑真实渲染，属「脚本化渲染验证」，**不是纯静态读码**；但它不在 CI 里，也不覆盖交互，因此本册按「自动化（脚本化渲染）」单列，不与 C1–C19 混算。

### 3.5 待真机 / 待 docker 清单（明确未执行）

| # | 项 | 缺什么 | 补跑方法 | 出处 |
|---|---|---|---|---|
| T1 | B4 A11：解析原件 24h 自动清理时序 | docker | `docker compose up` 起全栈，把 `PARSE_SOURCE_RETAIN_HOURS` 压到秒级观察，或真实等待 24h | B4.md §5.3 A11 `:627` |
| T2 | B5 A10：`docker compose config/up` | docker（本机 `docker --version` 不存在） | 有 docker 的环境执行 `docker compose config` + `up` | B5.md §5.2 A10 |
| T3 | B7 A11：医生端扫码闭环 | 同时起 services/api + doctor-web + 患者端 | 三端联调手工走查 | B7.md §5.2 A11 |
| T4 | B6 A7：真实 PDF → 解析 → 趋势出现该点 | API + parse-worker + 真实 PDF | 起 API/worker，上传真实报告，刷新 `/` 看趋势 | B6.md §6.4 |
| T5 | B2 A11–A14：打卡错误态 / 非法日期 / 检验值编辑 / 补录 9 分区 | ✅ 已走查（2026-12-22 模拟器 AVD `ibd_api34`，APK=HEAD `b8aac05`）：非法日期拦截（SnackBar+行内同文案）/ 正常保存 / 记录展开 / 改值 5.2→3.1「已人工修正」均通过；清除单位勾选仅 widget test | 见 `docs/IBDers-remediation/S2-移动端走查记录.md` §2 | B2.md §5.2 |
| T6 | B3 A8–A11：六页同构视觉 / 撤销交互 / 长按 | ✅ 已走查：六页空态全部看过；疾病事件新增（必填日期校验→日期选择器→保存）→ 搜索无匹配 → 更多操作 → 删除确认 → 5 秒内撤销恢复 全流程通过；不良反应/就诊记录/疫苗与筛查/营养状态/心理筛查仅空态，未做新增/删除 | 见 S2 走查记录 §3、`S2-evidence/20..34` | B3.md §6.6 |
| T7 | B8 A6–A9：大字体叠加、错误态注入、中英切换 | ✅ 部分：中英切换实测（壳层/底 Tab/设置页全英文；**首页主体仍中文** → 新发现 S2-F6 P2）；大字体开关实测 ≈1.25×；错误态未在模拟器注入（仍仅 widget test） | 见 S2 走查记录 §4、`S2-evidence/43` `44` | B8.md §5.5 |
| T8 | B1 A5/A6：真机字体与大字体 1.25× 叠加 | ✅ 已走查（**模拟器**非真机）：标题「我的」bounds 基线 103×77 → 仅大字体 130×95（≈1.26×）→ +系统 font_scale 1.3 为 140×103（≈1.36×，Android 14 非线性缩放）→ +2.0 为 181×131（≈1.76×）→ +3.0 为 208×147（≈2.0×，被 `kMaxTextScale` 截住）；测后已还原 font_scale=1.0、关闭大字体 | 见 S2 走查记录 §4.3、`S2-evidence/40..42` | B1.md §5.2 |

#### 3.5.1 S2 走查与 B10 回填（2026-12-22，lead）

**S2 走查结论**（完整记录：`docs/IBDers-remediation/S2-移动端走查记录.md`；截图 `S2-evidence/`）：

- T5 ✅：打卡/补录/录入检验/检验记录/改值 全链路实测通过（清除单位勾选除外）。
- T6 ✅：六页空态 + 疾病事件全流程（新增校验、日期选择、搜索无匹配、更多操作、删除确认、撤销恢复）。观察：简洁模式（`analysis_tab.dart:212` `if (!simple) ...[`）会隐藏 疾病事件/不良反应/营养状态/心理筛查/就诊摘要 等记录入口，是否预期需产品确认。
- T7 ✅ 部分：English 模式仅壳层+设置+少量首页；首页主体仍中文（S2-F6 P2）；「Shots」译名口语化。错误态未注入。
- T8 ✅：大字体 1.25× 与系统字号叠加生效，2.0× 上限生效（模拟器实测）。
- T1–T4 ⛔ 仍 blocked（无 docker/WSL）。

**走查新发现（未在 B10 范围，尚未修复）**：

| ID | 级别 | 问题 | 根因 / 位置 |
|---|---|---|---|
| S2-F1 | P1 既有 | 正常检验值（参考范围内）在首页三灯与活动度详情显示「未测」：hs-CRP 5.2→3.1 后首页「CRP 偏高」变「CRP 未测」，详情「CRP 3.1 mg/L 未测 2026-12-20」 | `lab_value.dart:192-201` `labNumericFlag` 正常返 null；`activity_service.dart:13-26` `inflammationLight(null)`→gray→「未测」；调用 `dashboard_tab.dart:161-169`、`activity_detail_page.dart:95-102`；`activity_lights_test.dart:8` 固化了该口径 |
| S2-F2 | P3 | 检验记录卡副标题「来源 manual」直接暴露英文枚举 | `lab_records_page.dart` 卡片副标题 |
| S2-F3 | P3 | 空表 + 非法日期时只提示「请至少填写一项检验结果」 | `lab_entry_page.dart` `_save()` 校验顺序 |
| S2-F5 | P2 | 打卡草稿 800ms 节流只写首帧、无 trailing 写：先点「疲劳感明显」开关写 fatigue=0，随后拖滑块到 10 在 800ms 内的改动被丢弃；App 被杀会恢复旧值。**保存失败路径已由 lead 补丁修复**（catch 中 `await _persistDraft();`）；一般编辑路径仍遗留 | `symptom_page.dart:290-300` `_markDirty()` |
| S2-F6 | P2 | English 模式首页主体仍中文（隐私横幅、今日卡副标题、快捷入口、活动度卡等），中英混杂；「Shots」译名口语化 | i18n 仅壳层+设置（P1-6 范围） |

**B10（S4-1..S4-9）状态**：已提交 `67cb0e1`（27 改 + 6 新，含 `docs/IBDers-remediation/B10.md`）。U19/U5/U13/U11/U12/U14/U8/U9 完成；U7 代码完成、强制显式 `REDIS_URL`，成功路径因本机无 Redis≥5/Docker 未实测（partial）；U14 未在真实用户库执行（默认 dry-run，建议先备份再 apply）。

**lead 复测证据（2026-12-22）**：`flutter test` `00:47 +841: All tests passed!`（含 lead 补丁后）；`pnpm typecheck` 7 包全过；`pnpm lint` 0 errors 4 warnings（均既有文件）；`pnpm --filter @ibd/api build` 通过；`smoke:env` ALL_PASS；parse-worker `test_pdf_invalid` / `test_pdf_engine` / `test_ai_engine` / `test_lab_data_consistency` 全 ALL_PASS。CI run `51013102510`（7 job：Flutter analyze / Lint / Typecheck / Web build gates / API build & smoke / Web parse mapping / Parse worker unit）与 `CI-fullstack-e2e` run `51013102511`（Fullstack E2E）对 HEAD `c0e61e5` 全部 success。

#### 3.5.2 B9 性能与视觉专项 + B11 走查新发现（2026-12-22，lead 复测）

**B9（S3-1..S3-5）**：

| 项 | 内容 | 结果 | 证据 |
|---|---|---|---|
| U1 | 用药历史 / 复查列表虚拟化 | ✅ 完成 | `medication_history_section.dart` 变更史/当前方案/不一致/监测清单首批 20 条 +「显示更多」；`followup_page.dart` 改 `ListView.builder`；`apps/mobile/test/u1_virtualized_lists_test.dart` 5 例 |
| U2 | 视觉 token 收口与深色模式 | ✅ 完成 | `annual_report_page.dart` 7 处 `Colors.(grey\|orange)` + 同卡 3 处硬编码改 `context.ibd` + `shouldRepaint`；`medication_page.dart` 删自写 `_SectionHeader` 改用共享 `IbdSectionHeader`；`test/u2_visual_tokens_dark_test.dart` 5 例；lead 实测 `Colors.grey/orange` 命中 0 |
| U3 | `advisoryHitsIn` 接线或删除 | ✅ 删除 | 生产 `lib` 全域 0 命中；检查函数迁至 `apps/mobile/test/support/advisory_copy_guard.dart`，`test` 13 处命中（3 个测试文件 + 自检）；`boundary_copy_test.dart` / `flare_summary_test.dart` / `encounter_summary_test.dart` 原断言保留 + 4 自检 |
| U16 | echarts 裁剪 | ✅ 部分（书面接受现状） | `TrendChart.tsx` 移除 `echarts-for-react` 包装层，改 `echarts/core` 自管实例 + `ResizeObserver`；`echarts-*.js` 517,094 → 482,395 B（-6.71%）；`exceljs-*.js` 939,146 B 仍超 500 kB（路由懒加载，不在首屏）；入口 4,968 B，`check:bundle` 通过 |
| U17 | Web localStorage 跨标签同步 | ✅ A-min 已完成（用户裁定，不等同全量热同步） | 需求细化 392 行（`U17-跨标签同步需求细化.md`）；不做全量热同步（整表覆盖 / 导入整键替换 / `appendLab` 无锁读改写 / `ibd_web_uid` 首建竞态仍未解）。A-min：`Trends.tsx` 监听 `ibd_web_labs`、`SkillCommunity.tsx` 监听 `ibd_web_skills`，同源跨标签只读重读，不改编辑页/不写回；Web typecheck/build 通过，未做真实浏览器多标签动态验收，不宣称全量验收。见文末 v1.3 |

> **偏差登记（需负责人确认）**：U3 的处置取「删除」而非「接线」（§5.2 原建议为二选一）；U16 只做了按需裁剪，**未**把 `check:bundle` 的断言范围从「入口」扩到全部 chunk，门禁仍只卡入口 ≤ 400 kB。

**B11（S8-1..S8-4）**：

| 项 | 内容 | 结果 |
|---|---|---|
| S2-F1 | 正常检验值在首页三灯显示「未测」 | ✅ 已修：`activity_service.dart` 新增 `inflammationLightOfItem` + `latestLabItemWithDate`；`dashboard_tab.dart` 与 `activity_detail_page.dart` 值与日期同源；`activity_lights_test.dart`、`activity_widget_test.dart` 已同步更新 |
| S2-F2 / S2-F3 | 来源枚举外露 / 空表校验顺序 | ✅ 已修：`lab_records_page.dart` `_labSourceLabel`（manual/缺省→手工录入、skill/ai/pdf/parse→报告解析、import→备份导入、其它→其他来源）；`lab_entry_page.dart` `_save()` 改为先校验日期再校验 items；`test/b11_lab_source_and_validation_test.dart` 8 例 |
| S2-F5 | 打卡草稿节流只写首帧 | ✅ 已修：`_markDirty` 改 800ms 固定窗口（leading 写一次 + 窗口末 trailing 写最新快照），`_cancelDraftTrailTimer` 覆盖 `_clearDraft` / `dispose` / paused / detached / 保存失败 catch；`test/checkin_draft_trailing_test.dart` 5 例 |
| S2-F6 | English 模式首页仍中文 | ⏸️ paused（用户裁定，先搁置）：需求细化 73 KB 已交付（`S2-F6-英文首页需求细化.md`）；实点 key 145、非 i18n 中文字面量 2,964 条（去重 2,270 / 108 文件）；建议先标 `English (Beta)`，P0-首屏 ≈3–4 人日；等全部功能开发完成后再做，D1–D9 仍未实施 |

**lead 整合复测（B9 + B11 落地后，2026-12-22）**：

- `flutter test --no-pub`（apps/mobile）→ `00:42 +884: All tests passed!`（含 B9/B11 新增 15 例）。
- `flutter analyze lib test` → 5 条既有 info（`food_stool_page.dart:306:36`、`geo_community_page.dart:116:26`、`test/text_scale_test.dart:35/41/58`），**0 error / 0 warning**。
- `pnpm typecheck` → 7 包全 Done。
- `pnpm lint` → **0 error / 4 warning**（`apps/miniapp/src/lib/api.ts` ×2、`SkillCommunity.tsx:94:50` exhaustive-deps、`services/api/src/storage/files.controller.ts:98:3` require-await）。
- `pnpm --filter @ibd/web build` → 成功：入口 `index-CzVp8Z-j.js` 4,968 B、`echarts-xp7izlWq.js` 482,395 B、`exceljs-mWW0JA3S.js` 939,146 B、`react-CApgkxdD.js` 180,715 B；`check:bundle` → `entry OK assets/index-CzVp8Z-j.js 4968B`。
- `pnpm --filter @ibd/web test:parse-items` → `ok:true`、mapped「超敏C反应蛋白」、batchKept 1、checks 9。
- `git diff --check` → exit 0。

> **集成期修正（lead）**：`apps/web/src/components/TrendChart.tsx` 的 `import { init, use } from "echarts/core"` 被 `eslint react-hooks/rules-of-hooks` 误判为顶层 Hook 调用（`use` 是 ECharts 的组件注册函数，与 React 无关），改为 `import * as echarts from "echarts/core"` + `echarts.use([...])` + `echarts.init(el)` 后 lint 归零。该误判的根因是 eslint 按标识符名匹配 Hook，不改 eslint 配置、只改导入形态。


---

## 4. 跨批冲突与共用文件核对

### 4.1 核对方法（三层，逐层可复核）

1. **磁盘实测**：直接在最终工作区上 `rg` / `Select-String` 计数，不依赖任何批次自述。
2. **自述对照**：与各批 §5.1 改动清单、§6 验收记录比对，找「说了但没落」或「落了但没说」。
3. **git 归属尝试**：`git status --porcelain` + `git diff --stat`。**本仓库这一层基本失效**，原因见 §4.5。

结论先行：**没有发现「两份实现互相覆盖」的硬冲突。** 所有共用文件都是「同一目标、单一实现」或「不同行、互不干扰」。真实发生过的冲突是**编辑权冲突**（两批同时改一个文件），已全部处置。

### 4.2 共用文件矩阵（12 组）

| # | 共用文件 | 批次 | 各自改动（行号实测） | 核对结果 |
|---|---|---|---|---|
| 1 | `apps/mobile/lib/features/lab/lab_entry_page.dart` | B2 / B3 / B4 | B2 `normalizeLabDate` `:213,604,884,886`；B3 `IbdStickyAction` `:1384` + `padding … 112` `:1017`；B4 `purgeAfterParse` `:753` + import `:30` | **三批共存，无覆盖** |
| 2 | `apps/mobile/lib/core/db/repositories.dart` | B2 / B3 | B2 `updateItemValue` `:257`、`upsertPatch` `:865`、`_asStoredDouble` `:33-39`；B3 `deleteBlockers` `:395,433`、`import record_repositories` `:12` | 共存 |
| 3 | `.github/workflows/ci.yml` | B4 / B6 / B7 | B4 `parse-source-purge` `:63`（api-smoke job 内）；B6+B7 `web-build` job `:133`、`check:bundle` `:155` | **单一 web-build job**，无重复定义 |
| 4 | `apps/web/vite.config.ts` | B6 / B7 | `manualChunks` 一份（`:20-42`），三分支：react 栈 / echarts+zrender / exceljs | **单一定义** |
| 5 | `apps/mobile/lib/core/i18n/app_locale.dart` | B1 / B8 | B1 `simpleMode*` zh `:112,113,119` / en `:155,157,162`；B8 `settings.` `:5` | 共存 |
| 6 | `apps/mobile/lib/features/home/dashboard_tab.dart` | B1 / B8 | B1 检验双卡 `:331-374`；B8 改 i18n key `:337,346,356,364` | 共存（B8 在 B1 结构上换文案，键取自 B8 新建的 `strings/dashboard.dart`） |
| 7 | `apps/mobile/lib/features/records/encounter_page.dart`、`immunization_page.dart` | B3 / B8 | B3 `record_actions` import `:6`；B8 代修：encounter 删 3 行孤立 `+`、immunization `:421-424` 加注释 + `?? ImmunizationCategory.vaccine` | **已处置**（B8 §6.3 单列，lead 裁定保留） |
| 8 | `services/api/src/modules/parse/parse.service.ts` | B4 / B5 | B4 `isTerminalFailure` `:336,370`；B5 `resolveOwnedPatientId` `:84,214` | 共存 |
| 9 | `services/parse-worker/app/main.py` | B4 / B5 | B4 `pdf_engine_unavailable` `:18,224,324`；B5 `WORKER_TOKEN_HEADER` `:28,43,307`、`rediss` `:70,91` | 共存 |
| 10 | `docker-compose.yml`、根 `.env.example`、`services/api/.env.example` | B4 / B5 | B4 `PARSE_SOURCE_` `:75-77`；B5 `REDIS_PASSWORD` `:23,24,54,55,57,93`、删 `6379:6379` | 共存；`6379:6379` 实测 0 命中 |
| 11 | `apps/mobile/test/*.dart` | B1 / B2 / B3 / B4 / B8 | 各批新增测试文件 | 有**竞态**，见 §4.4 |
| 12 | `apps/web/package.json` | B6 / B7 | B6 加 `check:bundle`（`:13`）；B7 改的是 `apps/doctor-web/package.json` | 无冲突 |

**唯一需要提醒的**：第 1 组（`lab_entry_page.dart`）被三批先后触碰，是本次改动密度最高的文件。任何后续改动该文件的人，必须同时确认 `normalizeLabDate`、`IbdStickyAction`、`purgeAfterParse` 三处仍在。

### 4.3 已发生的真实冲突与处置

| # | 冲突 | 处置 | 裁定方 | 状态 |
|---|---|---|---|---|
| 1 | **B6 / B7 同时声明要改 `apps/web/vite.config.ts`、`ci.yml`、`apps/web/src/App.tsx`** | 实测只有一份 `manualChunks`、一个 `web-build` job；`App.tsx` 由 B6 改、B7 未改 | B7 §6.3 主动核对 | 已闭环 |
| 2 | **B3 越界改 `apps/mobile/lib/features/analysis/clinical_pages.dart`**（§1.2 改动 4 要求，但 §3-9 允许清单漏列） | 实施者申报，Lead 追认 | m00471 | 已追认 |
| 3 | **B5 越界改 `scripts/env-guard-smoke.ts`**（不在允许清单） | 实施者申报（D1），Lead 追认 | B5-决策 D1 | 已追认 |
| 4 | **B8 代修 B3 的半成品**：`encounter_page.dart` 3 行孤立 `+` 导致 `missing_method_parameters`；`immunization_page.dart:419` 可空赋值给非空字段 | B8 就地修掉（在其允许清单内），并在 §6.3 单列 | Lead 裁定「保留」 | 已闭环，回退需人工比对（无 HEAD 基线） |
| 5 | **B2 / B8 争 `symptom_page.dart`** | B2 主动避让：第 ⑤ 步（9 个 `_SectionCard` 换共享函数）**未做**，理由「symptom_page 正被 B8 并行编辑，会互相覆写」 | B2 §5.3 偏差 | 已避让，留作后续 |
| 6 | **B8 撞 B3 的半成品**：`disease_page.dart` mtime 11:49、`adverse_event_page.dart` mtime 11:52 产生 3 项测试失败 | B8 **未改**，只登记并建议「由 P1-4 实施者同步断言或先回滚」 | B8 §5.6 | **已闭环**（task-28 补负向测试后复跑全绿 825） |
| 7 | ~~B5 D4：`scripts/ci-fullstack.sh:29` 启动 worker 未设 `PARSE_WORKER_TOKEN`~~ | lead 复核：`scripts/ci-fullstack.sh:19-21` 已有 `export PARSE_WORKER_TOKEN="${PARSE_WORKER_TOKEN:-ci-parse-worker-token}"`（该脚本 `:29` 直启 worker，不经 compose） | B5 §6.2 | ✅ **已关闭**（U6 同源） |

### 4.4 没有冲突、但很容易踩的四个坑

1. **`git diff --stat` 在本仓库不能用于归属。** 工作区 380 条改动（untracked 262 / modified 115），且 `apps/mobile/lib/features/records/` **整目录 untracked**，HEAD 无基线。B3（`:772`）、B7（`:716`）、B8（§6.2）三批独立得出同一结论。**任何「谁改了哪几行」的追问，都不能用 git 回答。**
2. **行号会漂移。** B3 §5.2 记 `disease_page.dart` 的 `RecordNoMatchView` 在 `:242`，实测 `:244`；`RecordActionsMenu` 记 `:343` 实测 `:345`；`recordEditorTitle` 记 `:471` 实测 `:473`（均 +2）。**引用行号时必须写「以当前磁盘为准」。**
3. **测试文件会被兄弟 agent 竞态创建/删除。** B2 §5.2 A6 记录 `record_delete_restore_test.dart` 报「系统找不到指定的文件」，而该文件既不在磁盘也不在 `git ls-files`——是并行 agent 创建后又删掉。**全量 `flutter test` 偶发红，先单独复跑再判定。**
4. **`flutter test` 有 flake。** B8 §6 A6 首跑 `+799 -1`（`symptom_backfill_page_test.dart` 补录用例），单跑 `+5` 绿、复跑 `+825` 全绿。**判定前必须复跑一次。**

### 4.5 归属不可判定清单（3 项，需人工确认）

| # | 对象 | 现象 | 影响 | 建议 |
|---|---|---|---|---|
| 1 | `services/api/src/modules/doctor/doctor.controller.ts` | 有 14 行**纯格式化**改动，B7 声明「非本批」 | 无法确定作者 | 单独提交为 chore，或回退 |
| 2 | `apps/mobile/test/` | 仅 48 个文件被 git 跟踪；`test/disease_page_test.dart` 等 `git ls-files --error-unmatch` 报 `did not match any file(s) known to git` | 无法用 git 证明某测试是新增还是修改 | 提交前先 `git add -A` 建立基线 |
| 3 | `apps/mobile/lib/features/records/` 整目录 | untracked，B3 与 B8 都改过 | 回退只能人工比对 | 尽快首次提交，建立基线 |


---

## 5. 遗留与后续

按「**真机依赖** / **登记未修** / **产品级缺口**」三类分。三类都不算「已完成」，但性质不同：第一类是要补环境，第二类是要补代码，第三类是要补决策。

### 5.1 真机依赖类（补环境即可关闭）

| # | 项 | 阻塞原因 | 关闭条件 |
|---|---|---|---|
| E1 | P0-5 的 24h 自动清理时序（B4 A11） | 本机无 docker | 有 docker 的环境跑一次真实 24h，或把 `PARSE_SOURCE_RETAIN_HOURS` 压到秒级 |
| E2 | `docker compose config/up` 验证（B5 A10） | 本机 `docker --version` 不存在 | 同上 |
| E3 | 医生端扫码闭环（B7 A11） | 需同时起 API + doctor-web + 患者端 | 三端联调一次 |
| E4 | Web 真实 PDF → 解析 → 趋势（B6 A7） | 需 API + parse-worker + 真实报告 | 起服务上传一份真实 PDF，刷新 `/` |
| E5 | 移动端 UI 走查（B1 A5/A6、B2 A11–A14、B3 A8–A11、B8 A6–A9） | ✅ 2026-12-22 已在 Android 模拟器 AVD `ibd_api34` 完成（见 §3.5.1 / S2 走查记录）；剩余：真机未测、错误态未注入、清除单位勾选与五页新增/删除未实测 | 补真机走查即可完全关闭 |

**E5 是最大的一块**：B1 已经证明「模拟器 + uiautomator dump」这条路能走通，其余四批只是没做。建议统一用这套方法补，不要等真机。

### 5.2 登记未修类（要补代码，按建议归属分批）

| # | 项 | 证据 | 建议归属 |
|---|---|---|---|
| U1 ✅ **已关闭** | ~~P2-D 用药历史 / 复查列表用 `for` 展开进 `Column`~~ | `medication_history_section.dart` 原 9 处 `for (`、`followup_page.dart` 原 3 处 | B9 已完成：首批 20 条 +「显示更多」，`followup_page` 改 `ListView.builder`；见 §3.5.2 |
| U2 ✅ **已关闭** | ~~P2-E 组件与 token 不统一、深色模式部分失效~~ | `annual_report_page.dart` 原 7 处 `Colors.(grey\|orange)` → lead 实测 **0**；`medication_page.dart` 自写 `_SectionHeader` 已删 | B9 已完成：改用 `context.ibd` token + 共享 `IbdSectionHeader`；见 §3.5.2 |
| U3 ✅ **已关闭** | ~~P2-J `advisoryHitsIn` 生产 0 调用~~ | 定义原在 `copy_policy.dart:43`；`lib` 全域实测 **0** 命中；`test` 13 处（3 个测试文件 + 自检） | B9 已**删除**（非接线）：检查函数迁至 `apps/mobile/test/support/advisory_copy_guard.dart`；见 §3.5.2 |
| U4 ✅ **已收口（用户选 B；声明口径待会签）** | P2-K `DisclaimerFooter` 挂 6 处 vs `kInterpretationPages` 声明 5 个 | 用户裁定 B：单一事实源收口为 6 页，`kInterpretationPages` 为唯一清单（含 `clinical_pages.dart` 就诊摘要）；实际挂载 6 文件不变，测试引用常量并新增就诊摘要页脚渲染断言，lead 全量 Flutter 962 通过；时间轴/量表页另议，声明口径待产品/法务会签 | 已实施并本地验证：见文末 v1.3 |
| U5 | P1-5 第 8 页未接入错误态 | B8 自述 7/8；`encounter_page.dart` / `immunization_page.dart` 均无 `ibdErrorMessage(` 命中 | B8 收尾（**先确认是哪一页**） |
| U6 ✅ **已关闭** | ~~`scripts/ci-fullstack.sh` 启动 worker 未设 `PARSE_WORKER_TOKEN`~~ | lead 复核：`scripts/ci-fullstack.sh:19-21` 已有注释 + `export PARSE_WORKER_TOKEN="${PARSE_WORKER_TOKEN:-ci-parse-worker-token}"`（该脚本 `:29` 直启 worker，不经 compose） | 无需动作；B5 §5.3 D4 已由 lead 修复并写入 `:21` |
| U7 | `queue-smoke.mjs` / `storage-queue-smoke.mjs` 默认连 `127.0.0.1:6379` | B5 §5.3 D9；删端口后本地直连失败 | 改 `docker compose exec redis redis-cli` 或自设 `REDIS_URL` |
| U8 | `env-guard.ts:48-51` 对空串 `DEV_SMS_CODE` 判错 | B5 §6.4 F2；`docker-compose.yml:57` 默认给空串 → compose 启动必须显式设 ≥6 位非占位值 | 单独立项（既有行为） |
| U9 | `POST /parse` 传坏 PDF → 500 | B5 §5.3 D7；fitz 解析坏夹具抛未捕获异常 | 单独立项（非本批引入） |
| U10 | `README.zh-CN.md:203` 仍把「解析后删原件」列为未完成 | B4 §5.4 ④；状态归 `docs/session-worklist.md` | 文档同步 |
| U11 | `wellnessBackfillExistingNote` 成死代码且文案过期 | `core/checkin/wellness_backfill.dart:136-138`；已在 `symptom_backfill_page.dart:245-254` 就地改写 | 删除死代码 |
| U12 | 补录写入契约列名两份定义 | `kCheckinColumns`（`checkin_patch.dart:10`，25 项）vs `repositories.dart:767-798` upsert map（28 键去 3 = 25） | 收敛为单一来源 |
| U13 | `symptom_page.dart:529` `_save()` 无 try/catch | B2 §5.4 | B9 健壮性专项 |
| U14 | 已入库的非法检验日期需一次性清洗 | B2 §5.4（`normalizeLabDate` 只拦新写入） | 写一次性迁移脚本 |
| U15 ✅ **已关闭** | ~~`ai_rules_page.dart:115`、`warning_rules_page.dart:46` 内联 `'$e'`~~ | task-27（spec-b8）两处均改用 `ibdErrorMessage`：`ai_rules_page.dart:116`、`warning_rules_page.dart:47`；`grep` 全 `features/` 内联 `'$e'` → 0 命中 | 无需动作 |
| U16 ⚠️ **部分关闭** | P1-13 体积断言只卡入口 | B7 §5.3 ④；B9 裁剪后 `echarts-*.js` 482,395 B（471.1 KiB）、`exceljs-*.js` 939,146 B（917.1 KiB）仍超 500 kB（各自路由懒加载，不在首屏） | B9 已做按需裁剪（-6.71%）；**门禁阈值未改**（`check:bundle` 仍只断言入口 ≤ 400 kB），剩余部分按「书面接受现状」处理 |
| U17 ✅ **A-min 已完成** | Web localStorage 跨标签页不同步 | B6-决策 第 8 条明确「本批不做」；2026-12-23 用户选 A-min | B9 Web 专项：仅 Trends/SkillCommunity 两页只读监听，Web typecheck/build 通过；未做真实浏览器多标签动态验收，见文末 v1.3 |
| U18 | `doctor.controller.ts` 14 行纯格式化改动 | B7 §6.2 声明非本批 | 单独 chore 提交或回退 |
| U19 | **`features/` 内仍有 23 处内联 `'$e'` 未接入 `ibdErrorMessage`** | lead 实测（`grep "\$e" apps/mobile/lib/features` 后按 `\$e` 词边界过滤）：`analysis/` 12 处 —— `clinical_pages.dart:289,346,945`、`export_page.dart:53`、`annual_report_page.dart:55,75`、`flare_page.dart:80,95,116,133`、`timeline_page.dart:108,159`；`records/` 6 处 —— `adverse_event_page.dart:83,201`、`encounter_page.dart:57`、`immunization_page.dart:58`、`nutrition_page.dart:50`、`psych_page.dart:87`；`medication/medication_history_section.dart:91,501,526` 3 处；`lab/lab_entry_page.dart:448,979` 2 处。B8 只覆盖 8 页（决策第 6 条显式限定范围） | B8 收尾扩围：`ibdErrorMessage` 已存在且单例，机械替换 + 补测试即可；**顺带修掉 P1-5 剩下的第 8 页（encounter / immunization）** |

U6 与 U15 已由 lead 复核关闭（见上表），**当前无带「CI 会红」风险的遗留项**。

> **2026-12-22 更新（B10，commit `67cb0e1`）**：U5、U11、U12、U13、U14、U19 已修复/收口；U7 已改为强制显式 `REDIS_URL`（成功路径待有 Redis≥5 环境补测）；U8 已把 compose 默认 `DEV_SMS_CODE` 改为 `123456` 并由 env-guard 拦生产默认值；U9 坏 PDF 已改 422 / 队列返回 engine=error。**仍开放**：U1–U4、U16–U18，以及 S2 走查新登记的 S2-F1（P1，正常值显示未测）、S2-F2/F3（P3）、S2-F5 一般路径（P2）、S2-F6（P2）。U1–U5、U7–U14、U16–U19 均为「不阻塞提交」的改进项；其中 **U19 是唯一有明确修复路径、且能顺带补齐 P1-5 尾巴的一项**，建议优先。

> **2026-12-23 更新（B9 + B11，历史记录）**：U1、U2、U3、U16 已收口（U16 仅做裁剪，门禁未扩）；S2-F1、S2-F2/F3、S2-F5 已修。当时 U4/U17/U18/S2-F6/S6-9 开放。
>
> **2026-12-23 下午 v1.3（m03218 七条裁定）**：G1=B、U4=B、S6-9=A 已由用户在当前会话选定；U4 收口 6 页（行为不变，改单一清单/注释/测试）；U17 做 A-min（只读两页）；S6-9=A 维持简洁模式隐藏 5 项记录入口（仅收窄说明文案+断言）；S2-F6 先搁置 paused；S2-1..S2-4 维持 blocked 备注「用户自装自跑」仅备 Runbook；S5-1a..g PoP 已实现并由 lead 本地最终复测（`REQUIRE_POP` 默认 false，不宣称就绪/灰度/合规）。真机/微信开发者工具/真实浏览器多标签/真实 Redis/跨设备云恢复强制模式仍未验证；本轮改动未提交、未 push，GitHub Actions 未复跑。

### 5.3 产品级缺口（不覆盖，需产品决策）

这些不是「代码没写好」，是「产品还没定义」。列出来是为了防止被误当成工程缺陷反复返工。

| # | 缺口 | 报告出处 | 为什么工程修不了 |
|---|---|---|---|
| G1 | **P0-7 无留存机制**（无 onboarding / 连续打卡 / 回顾；用药提醒默认关） | 报告 `:183`、§4.3 `:137` | 需要先定义「用户为什么每天回来」，以及真推送由谁做 |
| G2 | 换机 / 多设备链路（P1-14） | 报告 `:203`、§4.3 `:139` | 产品已裁定「无登录墙」（`docs/compose/spec/prd-gap-audit.md:38` C1）；B5 只出设计草案，账号体系要单独立项 |
| G3 | 医生侧无闭环 | 报告 §4.3 `:141` | P1-10/11/12 已修前端，但「医生怎么被授权、授权码怎么分发」是产品流程 |
| G4 | 数据可信度不足（无 CDAI / HBI / partial Mayo / SCCAI 标准评分） | 报告 §4.3 `:143` | 需要临床顾问定义评分口径与权重，不是工程能定的 |
| G5 | 商业模式为零 | 报告 §4.3 `:145` | 纯商业决策 |
| G6 | 医疗合规：数据出境、红旗阈值无循证、替代医生风险、最小披露、SaMD 分类 | 报告 §4.4 `:147-157` | 需法务 / 临床 / 合规三方签字 |
| G7 | §6 的「三件事」（10 秒一件事 / 复诊前夜 / 提醒闭环） | 报告 §6 `:222-245` | 是产品路线图，不是缺陷修复 |

**注意 G3**：报告把它列为「最致命缺口」之一，而 P1-10 / P1-11 / P1-12 只修了前端表现（二维码出真图、详情结构化、审计加入口）。**「医生侧无闭环」这个判断在今天依然成立**，不要因为三条 P1 打勾就认为缺口已补。

### 5.4 建议的下一批（B9+）

| 批次 | 主题 | 覆盖 | 理由 |
|---|---|---|---|
| B9 ✅ 已完成（U17 已做 A-min） | Web 与性能专项 | U1、U2、U3、U16、U17 | U1/U2/U3/U16 已收口；U17 2026-12-23 经用户裁定做 A-min（仅两页只读监听），不等于全量热同步；见 §3.5.2 与 v1.3 |
| B10 ✅ 已完成 | 移动端健壮性收口（实际范围扩为九项） | U19、U5、U13、U11、U12、U14、U7、U8、U9 | 已提交 `67cb0e1`；见 §3.5.1 |
| B11 ⚠️ 命名冲突 | 账号与换机（P1-14 实现） | G2 | 依赖 B5 §5.4 的设计草案，是最大的一块产品缺口。**注意**：2026-12-22 实际执行时 `B11-` 前缀被临时用于 S2 走查新发现（S2-F1/F2/F3/F5，见 §3.5.2），与本节规划的「B11 账号与换机」无关，两者不要混淆 |
| B12 | 临床评分（G4） | G4 | 需先有临床口径，再谈实现 |


---

## 6. 结论与建议

### 6.1 五条结论

**结论 1：33 条问题全部有归属，无遗漏。**
25 条完整覆盖、3 条部分覆盖（P1-5 / P1-11 / P1-12）、4 条未分配（P2-D/E/J/K）、1 条产品级（P0-7）。派单口径的「32 条」比实测少 1 条，差异已定位到 P2 第 11 条（`:218`）。

**结论 2：证据强度是「单测 + 构建 + 静态核对」，不是「端到端」。**
Flutter 全量 884 例全绿（B9/B11 后）、三端 build 进 CI、web 入口从 2,186.93 kB 降到 4,968 B —— 这些是硬证据。但真实 PDF 解析链路、医生端扫码闭环、docker 全栈时序、移动端真机 UI，**一项都没跑过**。

**结论 3：跨批没有硬冲突，但「编辑权冲突」真实发生过 3 次。**
B8 代修 B3 半成品（`encounter_page.dart` / `immunization_page.dart`）、B2 主动避让 B8（`symptom_page.dart`）、B6/B7 同目标（`vite.config.ts` / `ci.yml`）。三次都已闭环或已避让，无覆盖残留。

**结论 4：本仓库的 git 归属能力已失效，这是流程债。**
380 条改动、262 个 untracked、`features/records/` 整目录无 HEAD 基线。三批（B3/B7/B8）独立得出「`git diff --stat` 不能用于本批」的结论。**在首次提交建立基线之前，任何「谁改了什么」的追问都无解。**

**结论 5：最大的风险不在代码，在「看起来做完了」。**
P0-6 的 `REQUIRE_POP` 默认仍是 `false`；P1-5 是 7/8 页；P1-11/P1-12 的服务端前置依赖超范围；「医生侧无闭环」这个 §4.3 致命缺口判断依然成立。**这些都必须写进对外口径。**

### 6.2 可交付状态判断

| 维度 | 状态 | 说明 |
|---|---|---|
| 代码完整性 | ✅ 可交付 | 8 批改动全部落盘，无半截文件（B8 代修的 2 处已清干净） |
| 编译 / 类型 | ✅ 通过 | `pnpm typecheck` 7 包 Done；`flutter analyze` 0 error / 0 warning |
| 单元测试 | ✅ 通过（884 例） | `flutter test` `00:42 +884: All tests passed!`（含 B9/B11 新增 15 例）；`flutter analyze` 0 error / 0 warning（5 条既有 info） |
| 构建门禁 | ✅ 通过 | 三端 build 全绿，入口 4,968 B < 400 kB |
| 端到端 | ⛔ 未验证 | T1–T4 无 docker 阻塞；T5–T8 已走查；清除单位勾选、五页新增/删除、错误态注入、真机 仍未实测（见 §3.5 / §3.5.2） |
| 提交状态 | ✅ 已全部提交并 push | B1–B8 与 B10：`731190b`→`c1b4a43`、`67cb0e1`；B9：`025eb19`；B11：`586c392`；docs：`70279bb`。B9/B11 合计 33 个路径（19 改 + 14 新增），工作区已干净 |

**判定**：上表为 v1.2/提交基线（`70279bb` 等）历史状态；v1.3 本轮改动未提交、未 push，本地最终实测为 Flutter 962 例通过、PoP/Web 门禁通过等，**仍不能进入「验收关闭」阶段**（未验证范围见文末 v1.3 节）。

### 6.3 提交建议（按依赖排序，8 个 commit）

当前所有改动混在一个工作区，直接 `git add -A` 会得到一个无法回滚的巨大 commit。建议按依赖拆：

| 顺序 | 批次 | 理由 |
|---|---|---|
| 1 | B1 | 独立，无前置 |
| 2 | B2 | 依赖 `repositories.dart` 基线，后续 B3 要用 |
| 3 | B3 | 依赖 B2 的 `repositories.dart`；`features/records/` 首次入库 |
| 4 | B8 | 依赖 B1（`dashboard_tab.dart`）+ B2（`symptom_page.dart`）+ B3（`encounter/immunization`） |
| 5 | B4 | 解析侧第一刀（`parse.service.ts` / `main.py` / `docker-compose.yml`） |
| 6 | B5 | 依赖 B4 的同三个文件，必须在 B4 之后 |
| 7 | B6 | Web 侧（`vite.config.ts` / `ci.yml` / `package.json`） |
| 8 | B7 | 依赖 B6 的 `ci.yml` 与 `vite.config.ts`，必须在 B6 之后 |

**第 1 步之前先做一件事**：把 `apps/mobile/test/` 与 `apps/mobile/lib/features/records/` 加入版本控制，建立 HEAD 基线。否则后面所有批次的 diff 都无法归属。

> **执行结果（2026-12-22，S1）**：基线 `6e1b96a`；8 批 commit `731190b` → `c1b4a43`；docs `2a18de3`；依赖审计修复 `e517487`；文档同步 `b8aac05`；B10 `67cb0e1`。提交清单见 `docs/IBDers-remediation/git-提交清单.md`，CI run `50991475858` 全绿。
> **B9/B11（2026-12-23，已执行）**：33 个路径（19 改 + 14 新增）按建议拆成 3 个 commit 并已 push —— `025eb19` fix(B9): 性能与视觉专项（U1/U2/U3/U16）、`586c392` fix(B11): S2 走查新发现（S2-F1/F2/F3/F5）、`70279bb` docs(IBDers): B9/B11 结论回填总册 v1.2 与 session-worklist P13。CI run `51227249435`。

### 6.4 对外表述口径

| ✅ 可以说 | ❌ 不能说 |
|---|---|
| 8 个批次、33 条问题全部有归属，25 条完整覆盖 | 「32 条问题全部修复」 |
| Flutter 全量 884 例单测通过（含 B9/B11 新增 15 例） | 「端到端测试通过」 |
| 三端 build 已进入 CI 门禁，web 入口 2,186.93 kB → 4,968 B | 「性能问题已解决」（echarts 471.1 KiB / exceljs 917.1 KiB 仍在，只是不在首屏） |
| B9 收口 4/5 项（U1 虚拟化、U2 视觉 token、U3 删死代码、U16 echarts 裁剪 -6.71%） | 「门禁已覆盖全部 chunk」（`check:bundle` 仍只断言入口 ≤ 400 kB） |
| 解析原件超期清理已实现并有 smoke 覆盖 | 「24h 自动清理已验证」（T1 未执行） |
| 越权读取已修复并有 smoke 覆盖 | 「身份模型已完成」（`REQUIRE_POP` 默认仍 false） |
| 错误态覆盖 7/8 页 | 「错误态已全量覆盖」 |
| 合规风险已识别并登记 | 「合规风险已解除」 |
| 2 项转需求细化（U17 跨标签同步、S2-F6 English 首页）并已给出可选范围与工作量 | 「跨标签同步/多语言已支持」 |

> **v1.3 对外口径补充（2026-12-23）**：可以说——U17 A-min 两页只读重读已落盘且 Web 构建通过；G1-B 极简打卡/本机连续天数/每周回顾/通知动作闭环已实现并随移动端本地自动化通过（全量 `+962`）；PoP S5-1a..g 已实现并有各端本地自测/lead 复测（api-client 104、Web 130、小程序 146、API e2e 76/76、Flutter 962）；U4-B 6 页单一清单/测试完成；S6-9=A 行为不变仅说明收窄。**不能**说——S2-1..S2-4 已通过（仍 blocked，用户自装自跑）；U17/ PoP 已通过真实浏览器/真机/微信开发者工具/真实 Redis/生产环境；`REQUIRE_POP` 已开启或 PoP 已就绪/灰度/合规；G1 真机通知已验收；U4 已获法务会签；S2-F6 已实现。

### 6.5 本册的局限

1. **v1.1 未重新执行任何验收**，结论抄录自各批 §5/§6，只做交叉核对（§4 的磁盘实测是唯一的独立验证）。**v1.2 已补一次独立复测**：§3.5.2 的 884 例单测、analyze、typecheck、lint、web build、parse-items smoke、`git diff --check` 均由 lead 在整合后的工作区实跑，非抄录。
2. **未读报告 §7 复核记录**（`:249` 起）。若需要「报告结论 → 原始证据」的完整链条，需另取。
3. **未逐行核对 8 份 B*.md 的全部正文**。§2 的问题摘要取自报告 §5 原文与各批 §1 标题，未做逐字比对。
4. **B5 验收已于 2026-12-22 收口**（task-18 completed）：A1–A9 独立重跑通过、A10 静态核对、A11 通过；F1 补 44B DER 归一化与指纹统一，`smoke:pop` 17 项断言全 true，已接入 `services/api/package.json` 的 `smoke:pop` 与 `.github/workflows/ci.yml` 的 api-smoke job。F2 仅登记（见 U8）。本册 §2 中 B5 行原记「验收中」，应以 task-18 结论为准。

---

## 附：本册用到的复核命令

```powershell
# 1. P2 条数（期望 11）
$l = Get-Content 'docs/IBDers-使用体验与产品缺口分析报告.md'
($l[207..218] | Where-Object { $_ -match '^- ' }).Count

# 2. 共用文件是否单一实现（期望各 1）
(Select-String -Path 'apps/web/vite.config.ts' 'manualChunks').Count
(Select-String -Path '.github/workflows/ci.yml' 'web-build:').Count

# 3. 三批共用的 lab_entry_page.dart 三处标记是否都在（期望 4 / 1 / 1）
(Select-String -Path 'apps/mobile/lib/features/lab/lab_entry_page.dart' 'normalizeLabDate').Count
(Select-String -Path 'apps/mobile/lib/features/lab/lab_entry_page.dart' 'IbdStickyAction').Count
(Select-String -Path 'apps/mobile/lib/features/lab/lab_entry_page.dart' 'purgeAfterParse').Count

# 4. B9 收口核对（v1.2 校准：期望 0 / 0 / 13）
#    U2 已把 7 处硬编码色改为 context.ibd token；U3 已删除 lib 侧定义，
#    检查函数迁至 apps/mobile/test/support/advisory_copy_guard.dart。
(Select-String -Path 'apps/mobile/lib/features/analysis/annual_report_page.dart' -SimpleMatch 'Colors.grey','Colors.orange').Count   # => 0
(Select-String -Path 'apps/mobile/lib/core/ui/copy_policy.dart' -SimpleMatch 'advisoryHitsIn').Count                              # => 0
(Get-ChildItem -Recurse -Path 'apps/mobile/test' -Filter *.dart | Select-String -Pattern 'advisoryHitsIn').Count                   # => 13

# 5. 提交后工作区规模（v1.2 校准：期望 0）
#    历史值对照：v1.1 记 ~382（B1–B8 全部未提交）→ S1 提交 8 批 + B10 后 33 →
#    2026-12-23 提交 B9(025eb19)/B11(586c392)/docs(70279bb) 后归零。
(git status --porcelain).Count

# 6. features 内联 '$e' 的处数（v1.2 校准：期望 0；B10 U19 已全量改为 ibdErrorMessage）
#    注意：PowerShell 双引号里的 $ 会被当变量展开，须用单引号包裹正则；
#    且要排除 '$excludedCount' 这类长变量名，按词边界过滤。
(Get-ChildItem -Recurse -Path 'apps/mobile/lib/features' -Filter *.dart | Select-String -Pattern '\$e([^A-Za-z0-9_]|$)').Count
# 历史值对照：v1.1 记 23 条（B8 只覆盖 8 页时的残留），B10 后归零。
```

---

## 附：v1.3 本轮执行结果（2026-12-23 下午，m03218 七条裁定）

> 详细文件清单、设计说明与边界见 [m03218-七条裁定执行记录](IBDers-remediation/m03218-七条裁定执行记录.md)。以下为 lead 基于**最终工作区**的本地实测；本轮改动**未 commit、未 push**，未触发/复跑 GitHub Actions，不可写成 CI 已验收。

### 裁定执行终态

| 裁定 | 终态 | 关键事实 |
|---|---|---|
| Docker Desktop + WSL2 / S2-1..S2-4 | **blocked（用户自装自跑）** | 已备 [S2-自装自跑Runbook.md](IBDers-remediation/S2-自装自跑Runbook.md)；本机未安装，未代跑，四项均未记通过；已知 Redis healthcheck/医生管理员 token/App 无扫码依赖等缺口已列 Runbook |
| U17 跨标签同步 | **完成 A-min** | 仅 `Trends.tsx`（`ibd_web_labs`）与 `SkillCommunity.tsx`（`ibd_web_skills`）加 storage 只读重读；不改编辑页/不写回；Web typecheck/build 通过；**未做真实浏览器多标签动态验收** |
| English 首页 S2-F6 | **paused** | 用户裁定等全部功能开发完成后再做；未实现、未改行为 |
| G1 留存机制 S6-1 | **完成（本地实现/自动化）** | 用户选 B；极简打卡 5 字段/昨日预填可改、本机连续天数可关不惩罚且补录恢复、每周回顾事实趋势无评分、提醒点击直达+已完成+稍后提醒+完成后重排；新增药物仅同意且通知授权后开启，存量默认仍关；无积分/徽章/排行榜/断签惩罚/远程 push |
| PoP S5-1a..g | **完成（实现与本地自测）** | api-client/Web/小程序/App/服务端全部落盘；`REQUIRE_POP` 默认仍 false；不宣称就绪/灰度/合规；真实 Redis 成功路径、真实浏览器多标签、真机、微信开发者工具等未验；强制模式下 App legacy 恢复仍 401 为已知缺口 |
| U4 DisclaimerFooter S6-8 | **完成（实现/本地测试）** | 用户选 B；`kInterpretationPages` 唯一清单 6 页（含就诊摘要），测试引用常量并断言渲染，`advisoryHitsIn` 门禁保留；时间轴/量表页另议；**声明口径待产品/法务会签** |
| S6-9 简洁模式 5 个记录入口 | **完成（行为不变）** | 用户选 A；不改隐藏逻辑（13 隐藏/9 保留），仅将中英文说明收窄为「检验记录 / lab records」并同步断言，显式列出 5 项为预期隐藏；最终全量测试通过 |

### 最终本地实测（lead）

- `pnpm install --frozen-lockfile`：通过（Already up to date）。
- `pnpm typecheck`：通过（7 个 workspace）。
- `pnpm lint`：通过，**0 errors / 6 warnings**（`apps/miniapp/src/lib/api.ts:66-67` 2 条；`apps/web/src/lib/web-pop.ts:146,155,238` 3 条；`services/api/src/storage/files.controller.ts:98` 1 条；均非失败门禁）。
- 格式：`pnpm format:check` 通过；`pnpm format:dart:check` 通过（最终工作区）。
- `pnpm --filter @ibd/api build`：通过；`smoke:pop`：ok:true；`smoke:pop-e2e`：**ok:true，76/76，failures:[]**（NestFactory 真实 HTTP + 内存替身依赖；不是真实 Redis/库/浏览器全栈）。
- `pnpm --filter @ibd/api-client test:pop`：**PASS 104，FAIL 0**。
- `pnpm --filter @ibd/web test:pop`：**ok:true，checksPassed=130**（Vite SSR + 内存 IndexedDB/WebCrypto 垫片，非真实浏览器）；`typecheck`、`test:parse-items`（ok:true，checks=9）、`build`（614 modules）、`check:bundle`（`entry OK assets/index-B1p5wqCG.js 4970B`，阈值 409600B）均通过；仅既有 echarts/exceljs 大 chunk 警告。
- `pnpm --filter @ibd/miniapp test:pop`：**146 passed，0 failed**；typecheck 通过（Node 脚本/验签，非微信开发者工具或真机）。
- `apps/mobile`：`flutter test --no-pub -r compact` → **`00:55 +962: All tests passed!`**；`flutter analyze --no-pub` → exit1，**仅 5 条既有 info、0 error / 0 warning**（`food_stool_page.dart:306` 命名；`geo_community_page.dart:116` use_build_context_synchronously；`test/text_scale_test.dart:35/41/58` textScaleFactor deprecated）。
- `pnpm secrets:scan`：通过（扫描 10436 行，无敏感信息）；`git diff --check`：exit0；改动未提交、未 push。

### 不得越界的未验证范围

- **S2-1..S2-4**：Docker Desktop + WSL2 由用户自装自跑，runbook 未执行；解析 24h 清理、真实 PDF→趋势、医生端扫码/授权闭环均无本轮端到端证据（App 无 mobile_scanner，只能手工输入 code）。
- **PoP**：生产/真实 Redis 成功消费与并发、真实 PostgreSQL、真实浏览器多标签/隐私模式、微信开发者工具/真机小程序、Android/iOS 真机安全存储与通知、跨设备云恢复强制模式、安全合规签字、GitHub Actions 均未验证。PoP 审计/观察模式仍需后续，`REQUIRE_POP` 默认 false 不得在未完成验证前改为 true。
- **G1**：真机/模拟器通知权限弹窗与系统送达、点击冷启动、Android/iOS 通知动作按钮归属、真实跨天/时区变化无真机证据；本轮仅自动化测试与源码复核。
- **U4**：声明口径仍需产品负责人/法务会签，时间轴/量表页是否新增挂载另议；**S2-F6 paused**；S6-9 仅说明措辞澄清、行为未变。
