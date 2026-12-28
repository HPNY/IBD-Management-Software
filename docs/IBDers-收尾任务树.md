# IBDers 整改收尾任务树

> 版本：v1.1（2026-12-23 追加 m03218 七条裁定执行终态）｜原基线 Timeline 树：`tree-e8dde37e972ae816`；本轮执行树：`tree-714f30e03415a91f`｜来源：《IBDers 整改任务总册》§5–§6、[m03218 执行记录](IBDers-remediation/m03218-七条裁定执行记录.md)
> 状态图例：blocked=阻塞；paused=搁置；进行中=已开始未收口。下方原表格保留基线描述，最新裁定/证据见 §裁定执行状态。
> 范围：**只覆盖尚未完成的事项**。已完成的 8 批（B1–B8，33 条问题、25 条完整覆盖）见 `tree-512aef920ee6f8df` 与 [IBDERS-整改任务总册.md](IBDERS-整改任务总册.md)。

## 0. 树形总览

```
root  IBDers 整改收尾：提交、验证与遗留收口
├─ S1  提交与基线（可立即执行）
│  ├─ S1-1  建立 git HEAD 基线（首次入库）  [P0]
│  ├─ S1-2  按依赖顺序拆 8 个 commit  [P0]
│  ├─ S1-3  处理 U18：doctor.controller.ts 14 行纯格式化改动  [P1]
│  ├─ S1-4  push 并确认 CI 全绿  [P0]
│  └─ S1-5  同步文档状态（U10 等）  [P2]
├─ S2  端到端验证（T1–T8，补环境）
│  ├─ S2-1  T2：docker compose config/up 跑通  [P1]
│  ├─ S2-2  T1：解析原件 24h 自动清理时序（B4 A11）  [P1]
│  ├─ S2-3  T4：Web 真实 PDF → 解析 → 趋势出现该点（B6 A7）  [P1]
│  ├─ S2-4  T3：医生端扫码闭环（B7 A11）  [P1]
│  ├─ S2-5  T5：移动端 UI 走查——打卡/检验（B2 A11–A14）  [P2]
│  ├─ S2-6  T6：移动端 UI 走查——记录六页（B3 A8–A11）  [P2]
│  ├─ S2-7  T7：移动端 UI 走查——大字体/错误态/中英（B8 A6–A9）  [P2]
│  ├─ S2-8  T8：真机字体与大字体 1.25× 叠加（B1 A5/A6）  [P2]
│  └─ S2-9  回填 T1–T8 结论到总册 §3.5  [P1]
├─ S3  B9 性能与视觉专项（U1、U2、U3、U16、U17）
│  ├─ S3-1  U1：用药历史 / 复查列表虚拟化  [P2]
│  ├─ S3-2  U2：视觉 token 收口与深色模式修复  [P2]
│  ├─ S3-3  U3：advisoryHitsIn 接线或删除（P2-J）  [P2]
│  ├─ S3-4  U16：echarts 按需裁剪或书面接受现状  [P2]
│  └─ S3-5  U17：Web localStorage 跨标签页同步  [P2]
├─ S4  B10 移动端与服务端收尾（U5、U7–U9、U11–U14、U19）
│  ├─ S4-1  U19：23 处内联 '$e' 改 ibdErrorMessage（优先）  [P1（优先）]
│  ├─ S4-2  U5：P1-5 第 8 页接入错误态（encounter / immunization）  [P1]
│  ├─ S4-3  U13：symptom_page._save() 加 try/catch  [P1]
│  ├─ S4-4  U11：删除 wellnessBackfillExistingNote 死代码  [P2]
│  ├─ S4-5  U12：补录列名收敛为单一来源  [P2]
│  ├─ S4-6  U14：已入库非法检验日期一次性清洗  [P2]
│  ├─ S4-7  U7：queue-smoke 默认 REDIS_URL 适配无宿主端口  [P2]
│  ├─ S4-8  U8：DEV_SMS_CODE 空串判错（env-guard）  [P2]
│  └─ S4-9  U9：POST /parse 传坏 PDF 返回 500  [P1]
├─ S5  身份模型收口（P0-6 尾巴）
│  ├─ S5-1  三端 PoP 自测证据  [P1]
│  ├─ S5-2  REQUIRE_POP_AUDIT 观察模式灰度  [P2]
│  ├─ S5-3  REQUIRE_POP 默认改 true  [P1]
│  └─ S5-4  P1-11 / P1-12 服务端前置依赖确认  [P2]
├─ S6  产品级缺口（需产品/临床/法务决策）
│  ├─ S6-1  G1：留存机制定义（P0-7）  [P1]
│  ├─ S6-2  G2：换机与多设备（P1-14）  [P1]
│  ├─ S6-3  G3：医生侧闭环  [P1]
│  ├─ S6-4  G4：临床评分（CDAI / HBI / partial Mayo / SCCAI）  [P1]
│  ├─ S6-5  G5：商业模式  [P2]
│  ├─ S6-6  G6：医疗合规三方签字  [P1]
│  ├─ S6-7  G7：三件事路线图  [P1]
│  └─ S6-8  U4：DisclaimerFooter 挂载点确认（P2-K）  [P2]
├─ S7  治理与对外口径
│  ├─ S7-1  统一对外口径（可以说 / 不能说）  [P2]
│  ├─ S7-2  收尾复跑总册附录复核命令  [P2]
│  └─ S7-3  状态同步：timeline / 任务板 / session-worklist  [P2]
```

统计：**7 个分组、43 个原子任务**（S1 5 / S2 9 / S3 5 / S4 9 / S5 4 / S6 8 / S7 3）。

## 1. 分组说明

| 分组 | 目标 | 叶子数 | 权重 | 前置 |
|---|---|---|---|---|
| S1 | 先让改动可归属、可回滚：建立基线、拆 8 个 commit、推送并确认 CI 全绿 | 5 | 2 | 无，可立即执行 |
| S2 | 补环境后把「单测 + 静态」升级为端到端证据，回填总册 §3.5 | 9 | 2.5 | docker / 模拟器 / 真机 |
| S3 | 总册 §5.4 的 B9：列表虚拟化、token 收口、死代码、Web 体积与跨标签同步 | 5 | 1.5 | S1-1 |
| S4 | B2/B8 尾巴：错误态内联、保存异常边界、列名单一来源、非法日期清洗、坏 PDF 返回码、smoke 连接串 | 9 | 1.5 | S1-1 |
| S5 | P0-6 尾巴：三端 PoP 自测 → 观察模式 → REQUIRE_POP 默认 true；医生端服务端前置确认 | 4 | 1 | S1-1、S2-1 |
| S6 | G1–G7 与 U4：先出决策再立项，工程修不了 | 8 | 1.5 | 产品 / 临床 / 法务 |
| S7 | 统一对外口径、复跑复核命令、三处状态同步 | 3 | 0.5 | 收尾阶段 |

## 2. 逐组任务明细

### S1 提交与基线（可立即执行）

| ID | 任务 | 优先级 | 前置 | 验收 / 证据 |
|---|---|---|---|---|
| S1-1 | 建立 git HEAD 基线（首次入库） | P0 | 无（第一步） | 把 apps/mobile/test/（当前仅 48 个文件被跟踪）与 apps/mobile/lib/features/records/ 整目录等 untracked 入库，建立可归属的 HEAD 基线。证据：总册 §4 共用文件核对、§6.1 结论 4。验收：git ls-files apps/mobile/lib/features/records 有输出；git status --porcelain 为空。 |
| S1-2 | 按依赖顺序拆 8 个 commit | P0 | S1-1 | 顺序 B1→B2→B3→B8→B4→B5→B6→B7（总册 §6.3）；禁止 git add -A 一锅端。验收：8 个 commit 存在，每个 commit 后可编译且受影响测试通过；提交信息含批次号与问题编号。 |
| S1-3 | 处理 U18：doctor.controller.ts 14 行纯格式化改动 | P1 | S1-2 | services/api/src/modules/doctor/doctor.controller.ts 有 14 行纯格式化改动，B7 声明非本批。单独 chore commit 或回退。验收：该文件要么不在 diff 中，要么单独成 commit。 |
| S1-4 | push 并确认 CI 全绿 | P0 | S1-2、S1-3 | 推送后确认 CI：typecheck（7 包）、flutter test（825 例）、三端 build、web check:bundle、smoke:pop、env-guard 全绿。验收：CI 全绿；若失败按 job 定位并修复。 |
| S1-5 | 同步文档状态（U10 等） | P2 | S1-4 | README.zh-CN.md:203 仍把「解析后删原件」列为未完成；docs/session-worklist.md 标 R14 状态；总册 U6/U15 已关闭、U19 已登记。验收：grep 无过期描述；文档与代码状态一致。 |

### S2 端到端验证（T1–T8，补环境）

| ID | 任务 | 优先级 | 前置 | 验收 / 证据 |
|---|---|---|---|---|
| S2-1 | T2：docker compose config/up 跑通 | P1 | 需 docker 环境 | **blocked（用户自装自跑）**：用户自行安装 Docker Desktop + WSL2 并执行；agent 只备 [S2-自装自跑Runbook.md](IBDers-remediation/S2-自装自跑Runbook.md)，未代跑、未记通过。 |
| S2-2 | T1：解析原件 24h 自动清理时序（B4 A11） | P1 | S2-1 | **blocked（用户自装自跑）**：用户起全栈后按 Runbook 用 `PARSE_SOURCE_RETENTION_HOURS` 压时限观察；未执行、未记通过。 |
| S2-3 | T4：Web 真实 PDF → 解析 → 趋势出现该点（B6 A7） | P1 | S2-1 | **blocked（用户自装自跑）**：用户起 API + parse-worker 后按 Runbook 上传真实报告并核趋势；本轮未执行该端到端验收。 |
| S2-4 | T3：医生端扫码闭环（B7 A11） | P1 | S2-1 | **blocked（用户自装自跑）**：用户按 Runbook 起栈验收；已知 App 无扫码依赖，现阶段只能证明手工输入 32 位 code 的授权路径，不得写成扫码通过。 |
| S2-5 | T5：移动端 UI 走查——打卡/检验（B2 A11–A14） | P2 | AVD ibd_api34（无硬依赖） | 用 AVD ibd_api34 + adb uiautomator dump（B1 已验证可行）。覆盖：打卡错误态重试、非法日期拦截、检验值编辑（含清除单位）、补录 9 分区。验收：每项有截图或 dump 证据。 |
| S2-6 | T6：移动端 UI 走查——记录六页（B3 A8–A11） | P2 | AVD ibd_api34（无硬依赖） | 六页同构视觉、撤销交互（5 秒）、长按/菜单、搜索无匹配守卫。验收：逐页有证据。 |
| S2-7 | T7：移动端 UI 走查——大字体/错误态/中英（B8 A6–A9） | P2 | AVD ibd_api34（无硬依赖） | 步骤见 B8.md §5.8 :431。覆盖：大字体叠加系统字号（最大 2×）、错误态注入、中英切换。验收：有证据。 |
| S2-8 | T8：真机字体与大字体 1.25× 叠加（B1 A5/A6） | P2 | Android 真机/模拟器（无硬依赖） | 真机走查（flutter build windows --debug 报 Unable to find suitable Visual Studio toolchain，走 Android 真机或模拟器）。验收：有证据。 |
| S2-9 | 回填 T1–T8 结论到总册 §3.5 | P1 | S2-2…S2-8 全部完成 | 把每项从「待真机/待 docker」升级为「自动化」或「静态核对」，附命令与输出；未通过的登记为缺陷并进下一批。验收：总册 §3.5 与 §6.2 状态更新。 |

### S3 B9 性能与视觉专项（U1、U2、U3、U16、U17）

| ID | 任务 | 优先级 | 前置 | 验收 / 证据 |
|---|---|---|---|---|
| S3-1 | U1：用药历史 / 复查列表虚拟化 | P2 | S1-1 | medication_history_section.dart 9 处 for 与 followup_page.dart 3 处展开进 Column → 改 ListView.builder 或懒加载。验收：widget 测试通过；多年数据滚动不卡顿（可附 profile 帧耗时）。 |
| S3-2 | U2：视觉 token 收口与深色模式修复 | P2 | S1-1 | annual_report_page.dart 7 处 Colors.(grey\|orange)（:161,167,237,259,276,299,312）→ context.ibd；medication_page.dart 自写 _SectionHeader 5 处（:205,232,268,365,366）统一。验收：grep Colors.(grey\|orange) 0 命中；深色模式抽检正常。 |
| S3-3 | U3：advisoryHitsIn 接线或删除（P2-J） | P2 | S1-1 | copy_policy.dart:43 生产 0 调用（test 4 处）。二选一：接入越界文案校验，或删除并同步测试。验收：lib 下要么有生产调用、要么无定义；测试全绿。 |
| S3-4 | U16：echarts 按需裁剪或书面接受现状 | P2 | S1-1 | P1-13 体积断言只卡入口；echarts-*.js 516.47 kB、exceljs-*.js 938.56 kB 仍超 500 kB（各自路由加载，不在首屏）。做 echarts 按需引入，或由产品/工程签字接受并写进口径。验收：check:bundle 通过；结论落文档。 |
| S3-5 | U17：Web localStorage 跨标签页同步 | P2 | S1-1 | **已完成 A-min**（用户裁定）：仅 `Trends.tsx` 监听 `ibd_web_labs`、`SkillCommunity.tsx` 监听 `ibd_web_skills`，同源跨标签只读重读；不改可编辑页/不写回、不宣称全量热同步。Web typecheck/build 通过；未做真实浏览器多标签动态验收。详见执行记录 §8。 |

### S4 B10 移动端与服务端收尾（U5、U7–U9、U11–U14、U19）

| ID | 任务 | 优先级 | 前置 | 验收 / 证据 |
|---|---|---|---|---|
| S4-1 | U19：23 处内联 '$e' 改 ibdErrorMessage（优先） | P1（优先） | S1-1 | features/ 下 23 处内联 '$e'：analysis 12、records 6、medication 3、lab 2（清单见总册 U19）。改 ibdErrorMessage + 补测试 + grep 零命中门禁。验收：rg 过滤后 0 命中。 |
| S4-2 | U5：P1-5 第 8 页接入错误态（encounter / immunization） | P1 | S1-1（与 S4-1 同批） | records/encounter_page.dart:57 与 records/immunization_page.dart:58 仍写 _note = '读取…失败：$e'。与 U19 同批做掉；验收：两页错误态走 ibdErrorMessage 且有 widget 测试。 |
| S4-3 | U13：symptom_page._save() 加 try/catch | P1 | S1-1 | apps/mobile/lib/features/symptom/symptom_page.dart:529 保存无异常边界 → 失败时可见反馈（SnackBar/行内错误）且不丢已填数据。验收：注入写失败的单测。 |
| S4-4 | U11：删除 wellnessBackfillExistingNote 死代码 | P2 | S1-1 | core/checkin/wellness_backfill.dart:136-138 已成死代码且文案过期（页面内联改写于 symptom_backfill_page.dart:245-254）。删除并同步 wellness_backfill_test.dart:140-142。验收：grep 0 命中，测试绿。 |
| S4-5 | U12：补录列名收敛为单一来源 | P2 | S1-1 | kCheckinColumns（checkin_patch.dart:10，25 项）与 repositories.dart:767-798 upsert map（28 键去 3 = 25）两份定义 → 收敛为一份。验收：只有一处定义；双向差集测试保留。 |
| S4-6 | U14：已入库非法检验日期一次性清洗 | P2 | S1-1 | normalizeLabDate 只拦新写入，历史脏数据仍在。写一次性迁移脚本（dry-run 先列清单）。验收：脚本可重复执行（幂等）；清洗前后计数报告。 |
| S4-7 | U7：queue-smoke 默认 REDIS_URL 适配无宿主端口 | P2 | S1-1 | queue-smoke.mjs / storage-queue-smoke.mjs 默认连 127.0.0.1:6379；B5 已删 compose 6379 宿主发布。改 docker compose exec redis redis-cli 或要求自设 REDIS_URL。验收：按文档命令可跑通。 |
| S4-8 | U8：DEV_SMS_CODE 空串判错（env-guard） | P2 | S1-1 | env-guard.ts:48-51 对空串 DEV_SMS_CODE 判错，docker-compose.yml:57 默认给空串 → compose 启动必须显式设 ≥6 位非占位值。改判空逻辑或 compose 默认值。验收：默认配置可启动；生产仍拦占位值。 |
| S4-9 | U9：POST /parse 传坏 PDF 返回 500 | P1 | S1-1 | fitz 解析坏夹具抛未捕获异常。改 4xx 并返回可见错误码。验收：坏 PDF 用例返回 4xx；worker 不崩。 |

### S5 身份模型收口（P0-6 尾巴）

| ID | 任务 | 优先级 | 前置 | 验收 / 证据 |
|---|---|---|---|---|
| S5-1 | 三端 PoP 自测证据 | P1 | S1-1 | **S5-1a..g 已实现，lead 最终本地复测通过**：api-client 104、Web 130、小程序 146、API e2e 76/76、Flutter 全量 962 通过；真机/微信开发者工具/真实浏览器多标签、真实 Redis 成功路径、强制模式云恢复未验证；`REQUIRE_POP` 默认仍 false，不宣称已就绪/灰度/合规。见执行记录 §3、§6。 |
| S5-2 | REQUIRE_POP_AUDIT 观察模式灰度 | P2 | S5-1 | 生产先开 REQUIRE_POP_AUDIT=true 观察一段时间，收集不匹配样本。验收：观察期无异常或异常已定位。前置：S5-1。 |
| S5-3 | REQUIRE_POP 默认改 true | P1 | S5-1、S5-2 | auth.service.ts:217 默认值 false → true；同步 .env.example 与 docker-compose.yml 注释。前置：S5-1、S5-2。验收：默认值 true，冒烟与三端自测通过。 |
| S5-4 | P1-11 / P1-12 服务端前置依赖确认 | P2 | S2-1 | 确认 GET /doctor-data/audits 与 doctor-data 的 medications/injections 字段在真实环境可用；医生端占位替换为真实数据。验收：有运行态证据。 |

### S6 产品级缺口（需产品/临床/法务决策）

| ID | 任务 | 优先级 | 前置 | 验收 / 证据 |
|---|---|---|---|---|
| S6-1 | G1：留存机制定义（P0-7） | P1 | 产品决策（无工程前置） | 用户选 **B：低摩擦日频 + 轻量回顾**；移动端已实现极简打卡/本机连续天数/每周回顾/通知动作闭环与新增药物同意后开启，存量提醒默认仍关、无远程 push；lead 全量 Flutter 962 通过，真机通知权限/送达/iOS 动作按钮未验。见执行记录 §2。 |
| S6-2 | G2：换机与多设备（P1-14） | P1 | 产品决策（B5 §5.4 设计草案） | 产品已裁定「无登录墙」（prd-gap-audit.md:38 C1）；B5 只出设计草案。账号体系需单独立项：换绑状态机、恢复码、切换前置检查清单。 |
| S6-3 | G3：医生侧闭环 | P1 | 产品决策 | P1-10/11/12 只修了前端表现；「医生怎么被授权、授权码怎么分发、看完怎么回传」是产品流程。验收：端到端流程定义 + 责任边界。 |
| S6-4 | G4：临床评分（CDAI / HBI / partial Mayo / SCCAI） | P1 | 临床顾问口径 | 需临床顾问定义评分口径与权重；当前活动度只有三灯（activity_service.dart:15 仅 high→red）。验收：评分口径文档 + 实现排期。 |
| S6-5 | G5：商业模式 | P2 | 商业决策 | 纯商业决策：谁付费、为哪部分付费、免费额度。验收：一页纸结论。 |
| S6-6 | G6：医疗合规三方签字 | P1 | 法务 / 临床 / 合规签字 | 数据出境、红旗阈值无循证、替代医生风险、最小披露、SaMD 分类；需法务 / 临床 / 合规签字。验收：合规意见书或整改清单。 |
| S6-7 | G7：三件事路线图 | P1 | 产品路线图 | 10 秒一件事 / 复诊前夜高价值时刻 / 提醒闭环（报告 §6）。是产品路线图，不是缺陷修复。验收：路线图与里程碑。 |
| S6-8 | U4：DisclaimerFooter 挂载点确认（P2-K） | P2 | 产品确认哪页不该挂 | 用户选 **B：单一事实源收口为 6 页**。`kInterpretationPages` 现为唯一清单 6 项（含 `clinical_pages.dart` 就诊摘要）；测试改为引用常量并新增就诊摘要页脚渲染断言，lead 全量 Flutter 962 通过；时间轴/量表页不在本次清单，另议；声明口径仍待产品/法务会签。 |
| S6-9 | 简洁模式隐藏 5 个记录入口 | P2 | 产品确认是否预期 | 用户选 **A：维持现状，确认属预期**；不改 `analysis_tab.dart` 13 项隐藏/9 项保留逻辑；仅收窄中英文说明「检验记录 / lab record」并同步精确断言，加入 5 项显式回归预期；最终全量 Flutter 962 通过。见执行记录 §5。 |

### S7 治理与对外口径

| ID | 任务 | 优先级 | 前置 | 验收 / 证据 |
|---|---|---|---|---|
| S7-1 | 统一对外口径（可以说 / 不能说） | P2 | 发布前 | 总册 §6.4 口径表纳入发布说明：可以说 825 例单测通过、25 条完整覆盖；不能说端到端通过、身份模型已完成、性能问题已解决。 |
| S7-2 | 收尾复跑总册附录复核命令 | P2 | 全部收尾后 | 6 组命令期望值：P2 条数 11、manualChunks 1、web-build job 1、normalizeLabDate 4 / IbdStickyAction 1 / purgeAfterParse 1、Colors.(grey\|orange) 7、advisoryHitsIn 1、工作区规模。验收：全部命中期望。 |
| S7-3 | 状态同步：timeline / 任务板 / session-worklist | P2 | 每个分组关闭时 | 每个分组关闭时同步本树叶子状态、团队任务板、docs/session-worklist.md 与总册。验收：三处状态一致。 |

## 3. 依赖关系与建议执行顺序

```
阶段 0（立即）      S1-1 建基线 → S1-2 拆 8 个 commit → S1-3 U18 → S1-4 push + CI → S1-5 文档同步
阶段 1（有 docker）  S2-1 compose 跑通 → S2-2 T1 清理时序 / S2-3 T4 PDF 链路 / S2-4 T3 医生端扫码（可并行）
阶段 2（模拟器）      S2-5 T5 → S2-6 T6 → S2-7 T7 → S2-8 T8 → S2-9 回填总册
阶段 3（低风险收尾）  S4-1 U19 → S4-2 U5 → S4-3 U13 → S4-9 U9 → S4-4 U11 → S4-5 U12 → S4-6 U14 → S4-7 U7 → S4-8 U8
阶段 4（B9 专项）     S3-1 U1 → S3-2 U2 → S3-3 U3 → S3-4 U16 → S3-5 U17
阶段 5（身份模型）    S5-1 三端 PoP → S5-2 观察模式 → S5-3 REQUIRE_POP 默认 true；S5-4 服务端前置确认
并行（产品线）        S6-1…S6-8 决策类任务，不阻塞工程阶段 0–5
收尾                  S7-1 对外口径 → S7-2 复跑附录命令 → S7-3 状态同步
```

**硬依赖（必须按顺序）**：
- `S1-1 → S1-2 → S1-4`（基线 → 8 个 commit → push/CI）；S3/S4/S5 全部依赖 `S1-1`。
- `S2-1 → S2-2 / S2-3 / S2-4`（docker 跑通是三个全栈验证的前置）；`S5-4` 依赖 `S2-1`。
- `S5-1 → S5-2 → S5-3`（三端 PoP 自测证据是 `REQUIRE_POP` 改默认的前置，B5 决策硬性要求）。
- `S2-2…S2-8 → S2-9`（全部 T 项完成才回填总册）。

**可并行**：S3 与 S4 互不依赖；S6 全部为决策类，可与工程并行；S2-5…S2-8 与 docker 类可并行（不同环境）。

## 4. 与问题编号的映射（可回查总册）

| 总册编号 | 总册条目 | 对应任务 |
|---|---|---|
| U1 | P2-D 用药历史 / 复查列表 for 展开 | S3-1 |
| U2 | P2-E 组件与 token 不统一、深色模式失效 | S3-2 |
| U3 | P2-J advisoryHitsIn 生产 0 调用 | S3-3 |
| U4 | P2-K DisclaimerFooter 挂 6 处 vs 声明 5 个 | S6-8 |
| U5 | P1-5 第 8 页未接入错误态（encounter / immunization） | S4-2 |
| U6 | ci-fullstack.sh PARSE_WORKER_TOKEN（已关闭） | —（已关闭） |
| U7 | queue-smoke 默认连 127.0.0.1:6379 | S4-7 |
| U8 | env-guard 对空串 DEV_SMS_CODE 判错 | S4-8 |
| U9 | POST /parse 坏 PDF 返回 500 | S4-9 |
| U10 | README.zh-CN.md:203 状态过期 | S1-5 |
| U11 | wellnessBackfillExistingNote 死代码 + 文案过期 | S4-4 |
| U12 | 补录列名两份定义 | S4-5 |
| U13 | symptom_page._save() 无 try/catch | S4-3 |
| U14 | 已入库非法检验日期需一次性清洗 | S4-6 |
| U15 | ai_rules / warning_rules 内联 '$e'（已关闭） | —（已关闭） |
| U16 | P1-13 体积断言只卡入口（echarts/exceljs 仍超 500 kB） | S3-4 |
| U17 | Web localStorage 跨标签页不同步 | S3-5 |
| U18 | doctor.controller.ts 14 行纯格式化 | S1-3 |
| U19 | features/ 内 23 处内联 '$e' 未接入 ibdErrorMessage | S4-1 |
| T1 | B4 A11 解析原件 24h 自动清理时序 | S2-2 |
| T2 | B5 A10 docker compose config/up | S2-1 |
| T3 | B7 A11 医生端扫码闭环 | S2-4 |
| T4 | B6 A7 真实 PDF → 解析 → 趋势 | S2-3 |
| T5 | B2 A11–A14 打卡错误态 / 非法日期 / 检验值编辑 / 补录 9 分区 | S2-5 |
| T6 | B3 A8–A11 六页同构视觉 / 撤销交互 / 长按 | S2-6 |
| T7 | B8 A6–A9 大字体叠加 / 错误态注入 / 中英切换 | S2-7 |
| T8 | B1 A5/A6 真机字体与大字体 1.25× 叠加 | S2-8 |
| G1 | P0-7 无留存机制（onboarding / 连续打卡 / 回顾 / 用药提醒默认关） | S6-1 |
| G2 | 换机 / 多设备（P1-14） | S6-2 |
| G3 | 医生侧无闭环 | S6-3 |
| G4 | 数据可信度：无 CDAI / HBI / partial Mayo / SCCAI | S6-4 |
| G5 | 商业模式为零 | S6-5 |
| G6 | 医疗合规：数据出境、红旗阈值、最小披露、SaMD 等 | S6-6 |
| G7 | 三件事路线图（10 秒一件事 / 复诊前夜 / 提醒闭环） | S6-7 |
| P0-6 尾巴 | REQUIRE_POP 默认仍 false，身份模型只完成一半 | S5-1 / S5-2 / S5-3 |
| P1-11 / P1-12 | 医生端详情服务端字段、审计端点运行态确认 | S5-4 |

覆盖核对：U1–U19（U6、U15 已关闭）= 17 项待办全部映射；T1–T8 = 8 项全部映射；G1–G7 = 7 项全部映射；另加 P0-6 尾巴与 P1-11/P1-12 运行态确认。

## 5. 与上一轮结论的对应关系

| 上一轮结论「尚未完成」条目 | 落到本树 |
|---|---|
| 1. 改动未 commit、未 push，工作区约 382 条变更 | S1-1 ~ S1-5 |
| 2. 端到端未验证（T1–T8），`REQUIRE_POP` 默认仍 false | S2-1 ~ S2-9、S5-1 ~ S5-3 |
| 3. 登记未修 19 项（U1–U19），其中 U6/U15 已关闭、U19 优先 | S3-1 ~ S3-5、S4-1 ~ S4-9、S6-8 |
| 4. 对外口径 | S7-1 ~ S7-3 |
| （补充）部分覆盖的尾巴 P1-5 / P1-11 / P1-12 | S4-2、S5-4 |
| （补充）产品级缺口 G1–G7 | S6-1 ~ S6-7 |

## 6. 边界与说明

- 本树**不重新打开**已完成的 B1–B8；如需回看规格/实施/验收记录，见 [docs/IBDers-remediation/](IBDers-remediation/)。
- 下方原表及「任务只创建、未派发」的历史说明是基线记录；m03218 七条裁定的最新执行终态见执行记录与本文件已更新的 S2/S3-5/S5-1/S6 行。本轮执行树 completed 的叶子为 U17、G1-B、PoP S5-1a..g、U4-B、S6-9 记录与终验；S2-1..S2-4 保持 blocked「用户自装自跑」，S2-F6 保持 paused。
- 同一 Timeline 树 ID：`tree-e8dde37e972ae816`；此前两棵树（分析树 `tree-69667856faea7588`、整改树 `tree-512aef920ee6f8df`）保持 done 不动。
- 验收口径沿用总册三类：自动化 / 静态核对 / 待真机或待 docker；S2 各项以「补到真实环境证据」为关闭条件。
