# IBDers 使用体验与产品缺口分析报告

> 分析对象：`C:\Users\huangmingyu\Desktop\IBD Management Software`（IBDers v0.1.0）
> 分析日期：2026-12-22
> 方法：四路由码走查（移动端 / 多端 / 后端 / 产品缺口）+ 关键结论逐条回码复核。所有结论均标注 `文件:行号`，未标注的均为推断，已在文中标明。
> 阅读建议：只想看结论 → 第 1 节与第 6 节；要排期 → 第 5 节。

---

## 1. 结论摘要

**一句话：功能完成度约 95%，使用意愿设计约 0。**

仓库已经交付了 PRD v1.3 的 44 项与 R14 的 19 项，页面、字段、测试（移动端 139 个测试文件、`flutter test` 725 项通过）都在。但把它当成产品用一遍之后，最突出的问题不是「缺功能」，而是**功能存在却走不通**：

| # | 结论 | 严重度 | 证据锚点 |
|---|---|---|---|
| 1 | 开「简洁模式」后，录入检验与查看检验记录的唯一入口被一起隐藏，功能变成死路 | **P0** | `apps/mobile/lib/features/home/dashboard_tab.dart:223-330` |
| 2 | PC Web 的「趋势分析」永远画不出图：唯一数据源 `ibd_web_labs` 只能靠手工导入 JSON 写入 | **P0** | `apps/web/src/pages/Trends.tsx:27`；`apps/web/src/pages/DataExport.tsx:128` |
| 3 | 打卡页读取失败会永久停在转圈，且保存条被同时隐藏，用户既看不到错误也退不出去 | **P0** | `apps/mobile/lib/features/symptom/symptom_page.dart:124-233`、`:752-761` |
| 4 | 检验日期是自由文本，无校验、无日期选择器，可存空串/乱串并污染趋势与时间线 | **P0** | `apps/mobile/lib/features/lab/lab_entry_page.dart:849`、`:963-972` |
| 5 | 解析失败时 PDF 原件不删，而客户端唯一的删除接口又恒返回 403 → 患者报告可能永久留在服务器 | **P0** | `services/api/src/modules/parse/parse.service.ts:321-325`；`services/api/src/storage/files.controller.ts:95-105` |
| 6 | 匿名者可自述任意 `appUserId` 铸造短时会话；`parse.list` 不校验患者归属 → 可枚举他人解析结果 | **P0** | `services/api/src/auth/auth.service.ts:276-287`；`services/api/src/modules/parse/parse.service.ts:203-209` |
| 7 | 没有「每天回来的理由」：无 onboarding、无连续打卡、用药提醒默认关、真推送仍阻塞 | **P0（产品级）** | `apps/mobile/lib/core/notify/reminder_prefs.dart:45-49`；`docs/session-worklist.md` P8.4 |
| 8 | 大字体开关是「替换」而非「相乘」系统字号，系统放大字体在 App 内被强制拉回 1.0× | P1 | `apps/mobile/lib/main.dart:119-123` |
| 9 | 打卡只能补录 4 项，腹痛/排便/Bristol 等 9 个分区漏一次就永远补不回来 | P1 | `apps/mobile/lib/features/symptom/symptom_backfill_page.dart:193-239` |
| 10 | 三端数据完全不通（App 设备 UUID / Web localStorage / 小程序 wx storage） | P1 | `apps/web/src/pages/*.tsx`、`apps/miniapp/src/lib/api.ts:8-27` |

如果只用三句话概括：**移动端能用作个人电子笔记本，但离「患者愿意每天打开」还差一套留存机制；多端是三个互不连通的原型；后端能力已具备雏形，但身份模型与失败路径的隐私承诺尚未兑现。**

---

## 2. 项目是什么

### 2.1 定位

IBDers 是面向炎症性肠病（克罗恩病 / 溃疡性结肠炎）患者的**全病程自我管理 App**。产品第一原则写在 README 里：

> 「医疗数据默认只存在你自己的手机上；未明确授权前不上传服务器」

这是一个**明确以隐私为卖点**的产品，因此后文所有关于「数据实际流向」的判断，都必须拿这条承诺当标尺。

### 2.2 代码结构

| 端 | 技术栈 | 规模 | 说明 |
|---|---|---|---|
| `apps/mobile` | Flutter | 140 个 dart 文件（lib 79 个 / 约 1.96 万行）、139 个测试文件 | 主 App，五 Tab |
| `services/api` | NestJS | 108 ts / 约 7777 行 / **22 个模块** | 仅承载可选云能力 |
| `services/parse-worker` | Python | 11 py / 988 行 | PDF 解析（Skill 正则 → LLM） |
| `apps/web` | React + Vite + ECharts + exceljs | 10 ts/tsx / 1550 行 | PC 深度分析 |
| `apps/miniapp` | Taro 微信小程序 | 9 文件 / 444 行 / 5 页 | 微信内轻量壳 |
| `apps/doctor-web` | React 单文件 | `App.tsx` 361 行 | 医生端 |
| `packages/domain-types` / `api-client` | TS | 131 / 262 行 | 共享类型与客户端 |

### 2.3 数据边界（实测，非文档声称）

App 真会上传服务器的只有 5 类数据：①PDF 原件（presign 直传）；②解析确认后的检验结果；③检查记录（手动同步）；④不良反应（手动同步）；⑤密文快照（AES-256-GCM + PBKDF2 10 万次，服务端只存密文，`core/backup/backup_crypto.dart:15-17`）。

用药、注射、症状、就诊、免疫、营养、心理、检验读取——这些接口在 `apps/mobile/lib/core/api/ibd_api_client.dart` 里**全部没有调用方**。也就是说：**核心病历确实只在本机，隐私承诺在「数据不上传」这一层是成立的**；问题出在「上传的那部分」的失败路径与身份模型上。

---

## 3. 用户视角：把五个 Tab 当真用一遍

### 3.1 首页（`dashboard_tab.dart`，789 行）

**做得好的**：隐私横幅把「数据仅存本机 / 已开启云同步（密文备份）」写在首屏；读取失败有可见的错误条 + 重试（`_LoadErrorBanner`），而不是静默显示 0；活动度三联灯把 CRP/ESR/钙卫合成一个「红黄绿」结论；注射与复查倒计时直接给出「还有几天」。这些是真正替用户做了判断的设计。

**用着别扭的**：

- 首屏信息密度高但**没有优先级**。问候语、隐私横幅、今日打卡、活动度、四个快捷入口、本机数据一次性铺开，新确诊患者第一屏不知道该点哪。
- 「本机数据」卡片只显示「检验记录 N 条」和「应用标识 前 8 位」。应用标识对用户没有任何意义，反而占掉一个黄金位置——它是给开发者看的。
- 首页是检验功能的**唯一入口**（`dashboard_tab.dart:243` 录入检验、`:301-308` 检验记录）。入口只有一个且不在 Tab 栏，用户一旦忘记就再也找不到。

### 3.2 打卡（`symptom_page.dart`，1995 行）

这是全 App 投入最重、设计最用心的页面：草稿自动保存（800ms 节流、跨日丢弃）、「和昨天一样 / 比昨天好 / 比昨天差」一键预填、近 6 周严重度热力图带数值区间图例（灰度/色盲也能读）、「没量过 ≠ 量了正常」的 NULL 语义、保存条常驻拇指区。**这些细节明显是认真想过患者真实处境的。**

但作为「日频入口」它过重了：

- **11 个分区、单页滚动**。PRD 自己写的场景是「睡前 60 秒」，而实际要填腹痛、排便、腹泻、Bristol、便血、里急后重、黏液、恶心、疲劳、腹胀、口腔溃疡、关节痛、睡眠 4 项、压力 2 项、体重、体温、急性加重……远超 60 秒。
- **首日体验最差**：快捷模板区块只在 `_yesterday != null` 时出现（`:782`），新用户第一天看到的是 11 张空白卡片，没有任何引导。
- **漏一天就补不回来**：补录页只开放体重 / 体温 / 夜间症状 / 急性加重 4 项（`symptom_backfill_page.dart:193-239`），而 `_save` 恒写今天（`symptom_page.dart:508`）。腹痛、排便、Bristol、睡眠、压力漏一次就是永久空洞。
- **读取失败即死页**：`_loadExisting()` 四个 `await` 无 try/catch，失败时 `_loading` 永远为 true，页面只剩 `CircularProgressIndicator`，同时 `bottomNavigationBar` 为 null——保存条消失，用户既不知道出错，也无法离开。

### 3.3 注射（`injection_page.dart` / `injection_schedule_ui.dart`）

排期、倒计时、覆盖确认、医嘱优先的文案（「产品不改写医嘱」）都做得规范。主要问题在「记录一次注射」之后的反馈链：完成后没有「下次是什么时候」的强提示，也没有把注射事件推回首页待办。

### 3.4 分析（`analysis_tab.dart`，500 行）

22 个入口按「趋势 / 明细 / 就诊报告 / 分析参考」四组平铺。分组比原来的 14 张平铺卡好，但**没有搜索、没有最近使用、没有按病情阶段推荐**。对一个刚确诊的患者，22 个入口里他今天只需要 1 个（打卡）和 1 个（趋势），其余 20 个是噪音。简洁模式虽然隐藏了 13 项，但代价是砍掉了检验入口（见 P0-1）。

### 3.5 我的（`settings_page.dart`）

设置项齐全（语言、可用性、提醒、备份、恢复、注销、数据体检），但它是**全 App 硬编码中文最严重的一页**（约 111 行），包括语言分组内部的「取消 / 保存」按钮——用户切到 English 后，设置页里仍然是一堆中文对话框。

### 3.6 新用户第一次打开会发生什么

这是本次分析最遗憾的发现：**没有 onboarding**。

全仓库搜不到任何首启引导（`grep 首启|onboarding` 只命中 `core/identity/local_identity.dart:4` 的一句 UUID 注释）。一个新确诊的患者装好 App 后看到的是：一个空首页 + 一句隐私横幅 + 一个需要滚到底才能保存的打卡页。

他不知道：该先录用药还是先打卡；不知道检验报告可以拍照解析；不知道这些数据复诊时能打印给医生看；不知道换手机会丢数据。**这些恰好是决定他三个月后还在不在用的信息。**

---

## 4. 产品经理视角：缺口在哪里

### 4.1 PRD 与实现的双向差集

**清单在做、PRD 没写验收的**：R14-13/14 服务端化、R14-19 门禁、V13-42 备份导出约定——这些是工程侧补的，合理。

**PRD 写了、清单里没有对应任务的**（真正被漏掉的）：

| 项 | 出处 | 说明 |
|---|---|---|
| 分析 Tab 平铺 14 卡 / 导出要滚 2 屏 | `docs/IBD模块功能规格-v1.0.md:131-135` | 信息架构问题，无任何任务号 |
| 打卡 10+ 字段过重 | 同上 `:320` | V13-19/28 只**加**字段，未减 |
| 4 个量表堆叠 60 题 | 同上 `:1502` | V13-05/06 只改名，未减负 |
| 睡眠/压力 6 字段只进不出 | 同上 `:1360` | 无任务 |
| 性能无 SLA | `docs/IBD病程管理程序PRD-v1.3.md:1153-1377` | 无任务 |

**明确不做（不算缺口）**：OBI 视频、复查自动建议、扫码授权、执业证核验、AI 预测、贡献积分（`docs/PRD-v1.3-工作清单.md:133-143`）。

### 4.2 26 个模块的频率分级

| 级 | 模块 | 判断 |
|---|---|---|
| **高频刚需** | M-11 打卡、M-12 排便、M-05 当前用药、M-16 提醒、M-07 注射排期、M-14 发作预警 | 日/周频，直接对应症状与用药安全 |
| **中频** | M-01/02 检验、M-03 趋势、M-04 检查、M-10 摘要、M-17 饮食、M-18 活动度、M-21 导出 | 月频或复诊前触发，**单次价值高但留存价值低** |
| **低频** | M-08 手术、M-09 时间线、M-19 年报、M-22 设置、M-15 量表 | 年频/一次性；年报是留存钩子而非日常功能 |
| **伪需求/空转** | M-13 睡眠压力、M-20 规则分析、M-23 药物评价、M-24 同城、M-26 Skill 社区、M-25 医患 | 无数据（社区 0 内容）、无入口、无闭环、重复（M-20 与 M-14 两套阈值） |

### 4.3 五个最致命的缺口

**① 没有「每日回来」的理由。** PRD 全文没有留存口径、没有周活跃定义、没有打开频次目标；代码侧同样没有连续打卡、没有回顾、没有「今天该做什么」的收敛。用药提醒默认关闭（`reminder_prefs.dart:45-49`），远程真推送仍在阻塞清单里。六个核心场景里四个是低频事件（复诊前夜、换手机、旅行、候诊），只有「睡前 60 秒」是真日频，却承载了 10+ 字段——**摩擦方向与频次方向正好相反**。

**② 换机/多设备链路脆弱。** 产品明确无登录墙（`docs/compose/spec/prd-gap-audit.md:38` C1 裁定），README 也承认「卸载重装会丢本机密钥」。用户被要求相信「数据只在本机」，但同时又没有任何低成本的跨设备迁移路径——这是一个**信任与可用性的直接冲突**。

**③ 医生侧无闭环。** `apps/doctor-web/src/App.tsx:319-358` 的患者详情直接把 `JSON.stringify(detail, null, 2)` 渲染成 `<pre>`——医生看到的是一坨 JSON。授权码也是 `<pre>` 纯文本（`:280-293`），而 App 侧没有扫码依赖，只能手抄。服务端其实已经有按 scope 过滤的 labs/symptoms/alerts/summary 和审计写入，**UI 还停在原型阶段**。医生只「看」不「管」，产品就退化成电子笔记本。

**④ 数据可信度不足。** 全 App 搜不到 CDAI / HBI / partial Mayo / SCCAI 任何标准活动度评分（`grep` 0 命中），活动度只有 `flag == 'high'` 的三灯判断（`core/activity/activity_service.dart:15`）。趋势图没有轴刻度。这意味着用户无法回答「我现在活动度几分」，复诊时医生也不会认。**这是产品最应该建立的专业壁垒，目前是空的。**

**⑤ 商业模式为零。** PRD 没有商业模式章节，无成本、无收入、无获客、无 LTV/CAC。服务端要担 Postgres / Redis / 对象存储 / LLM / FCM 的成本，收入为 0。唯一缓冲是「数据可携带」。

### 4.4 医疗合规风险

| 风险点 | 现状 | 判断 |
|---|---|---|
| 给治疗建议 | `core/ui/copy_policy.dart:1` 有 16 条禁词表，5 个页面挂 `disclaimer.dart` | 文案层已闭环；但 `advisoryHitsIn` 在生产代码 **0 调用**，只在测试里用——新写的文案不会被运行时拦住 |
| 红旗阈值 | `core/flare/flare_service.dart:52` 疼痛 ≥8 判红、便血任一条判红 | **阈值无循证引用**，属临床判断越界边缘 |
| PHQ-9 第 9 题 | `features/analysis/survey_page.dart:74-95` ≥1 分弹求助卡 | ✅ 做对了 |
| 数据出境 | 解析上传为**明文**中转；Web 侧明文 `localStorage`；DPIA/知情同意仅模板 | **最大法律风险** |
| 替代医生 | 医生端任何注册者都能生成授权码（`App.tsx:261`） | 无资质核验 |
| 最小披露 | 小程序摘要含稳定 uid | 违反最小披露原则 |
| 医疗器械软件分类 | **全文未见 SaMD 分类评估** | 用「非诊断非治疗」文案规避，未做分类判定 |

---

## 5. 问题清单（按严重度）

### P0 — 会直接导致功能不可用或隐私承诺失效

**P0-1 简洁模式砍掉唯一检验入口**
`dashboard_tab.dart:223` 的 `if (!simple) ...[` 块同时包住了「录入检验」（`:243`）与「本机数据 → 检验记录」（`:301-308`），而分析 Tab 没有任何检验入口。开启简洁模式后，用户再也无法录入或查看检验，设置页文案却只说「隐藏次要入口与卡片」。

**P0-2 Web 趋势图永远为空**
`Trends.tsx:27` 只读 `localStorage['ibd_web_labs']`；全仓库唯一写入点是 `DataExport.tsx:128` 的手工 JSON 导入。`ParseBatch.tsx:105-108` 解析成功后走服务端 `confirmParse`，从不落本地。用户点「批量解析」期待看到趋势，实际图表永远空。

**P0-3 打卡页加载失败永久转圈**
`symptom_page.dart:124-233` 无 try/catch；失败时 `:760-761` 只渲染转圈，`:752-753` 同时把保存条置 null。本机库异常时最核心的页面白转圈，无错误说明、无重试、无法离开。

**P0-4 检验日期无校验**
`lab_entry_page.dart:963-972` 是自由文本「检验日期 YYYY-MM-DD」，`:849` 直接 `trim()` 入库。对照 `lab_records_page.dart:76` 编辑对话框反而有 `^\d{4}-\d{2}-\d{2}$` 校验——同一个字段两处标准不一致。可存空串或乱串，趋势、时间线、年报全按错误日期聚合。

**P0-5 解析失败 PDF 永久留在服务器**
`parse.service.ts:321-325` 的 `markFailed` 只改状态不删原件；队列不可用（`:149-157`）同样不删。客户端唯一删除通道 `files DELETE` 恒 403（`files.controller.ts:95-105`，强制走 `POST /parse/jobs/:id/delete-source`），而 App 只在解析成功后调用删除。LLM 报错 / Redis 挂 / 超时 → 含姓名、病案号、检验值的 PDF 永久滞留，用户无删除入口。**这直接违反「未明确授权前不上传服务器」的承诺。**

**P0-6 匿名可铸造任意身份会话 + 解析结果越权读**
`auth.controller.ts:59-101` 的 parse/sync/push/community 四个 `@Public()` 端点，对任意 `appUserId`（只要长度 ≥8，`auth.service.ts:276-287`）直接 upsert 用户并发短时会话；`REQUIRE_POP` 默认 false（`:213`），设备持有证明可缺省。叠加 `parse.service.ts:203-209` 的 `list()` 直接使用客户端传入的 `patientId` 而不校验归属，攻击者可枚举他人的解析任务与文件名。

**P0-7 无留存机制（产品级）**
无 onboarding、无连续打卡、无回顾、用药提醒默认关、真推送阻塞。功能完成度 95% 但使用意愿设计约 0。

### P1 — 明显影响日常使用

| # | 问题 | 证据 | 用户可感知后果 |
|---|---|---|---|
| P1-1 | 大字体开关覆盖系统字号 | `main.dart:119-123` 用 `copyWith(textScaler: TextScaler.linear(scale))`，`core/ui/accessibility.dart:16` 只有 1.0/1.25 | 系统放大字体用户在 App 内被强制缩回 1.0×，无障碍设置失效 |
| P1-2 | 打卡只能补录 4 项 | `symptom_backfill_page.dart:193-239` | 漏打卡后 9 个分区永远补不回来，日历留空洞 |
| P1-3 | 检验数值录错无法修改 | `lab_records_page.dart:39-59` 编辑对话框只有日期与医院 | 解析错一个数只能删掉整份报告重录 |
| P1-4 | 六类记录无编辑无删除 | `features/records/{disease,adverse_event,encounter,immunization,nutrition,psych}_page.dart` 删除/编辑 grep 均 0 命中 | 误录一条就永久污染时间线 |
| P1-5 | 错误态普遍缺失或落在首屏之下 | `IbdErrorView` 仅 3 页；`IbdEmptyView` 业务页 0 处；错误多为列表底部一行 `Text`。B8 已把 8 页接入 `ibdErrorMessage`，但 `features/` 下仍有 23 处内联 `'$e'`（见总册 U19），其中 `records/encounter_page.dart:57` 与 `records/immunization_page.dart:58` 属于同批范围却未接入 | 用户看到「没有数据」而不是「读取失败」，被引导去补录已存在的数据 |
| P1-6 | 中英切换只换壳 | `core/i18n/app_locale.dart:7-14` 自述「只做壳层，业务页仍是中文」；B8 后 zh/en 各 **142** 个 key = 壳层 40（`app_locale.dart:74-119`）+ 设置页 102（`core/i18n/strings/settings.dart`）+ 首页 4（`core/i18n/strings/dashboard.dart`）；本报告原写 48，B8 规格改写的 40 只数了壳层。设置页非注释 CJK 仅 1 行（`settings_page.dart:149` 行尾注释） | 英文用户看到的仍是中文界面，切换像坏掉 |
| P1-7 | 三端数据完全不通 | Web=`ibd_web_*`、小程序=`ibd_mini_*`、App=设备 UUID | 同一用户三处各一份数据，无法合并 |
| P1-8 | 小程序「关联微信」是假状态 | `apps/miniapp/src/lib/wx_auth.ts:16-34` 无网络请求；订阅模板 ID 是 `TODO_...` 占位 | 用户以为已绑定、能收注射提醒，实际收不到 |
| P1-9 | 小程序注射页永远空 | `pages/injection/index.tsx:12-19` 只读 `ibd_mini_injections`，全仓库无写入点 | 页面恒显示「暂无本机排期」 |
| P1-10 | 医生端「二维码」是纯文本 | `doctor-web/src/App.tsx:280-293` `<pre>` 输出 payload；App 无扫码依赖 | 授权码要手抄，临床流程摩擦大 |
| P1-11 | 医生端详情 = 原始 JSON | `App.tsx:319-358` | 医生无法临床判读；无分页/搜索，病人多时不可用 |
| P1-12 | 审计能力有服务端无 UI | `doctor-data.module.ts:71-85,279-280` vs doctor-web 无入口 | 合规要求「谁看了什么」无法自证 |
| P1-13 | 三端零构建门禁 | `.github/workflows/ci.yml:184-202` 仅 web parse 冒烟；无 web/doctor-web/miniapp build | 产物超标无人拦（web 已 2.19MB 单 chunk） |
| P1-14 | 生产无患者登录，换机即失联 | `auth.service.ts:76-83`；`docker-compose.yml:58` 默认 `ENABLE_DEV_SMS_LOGIN=true` | 换机后旧 UUID 的明文数据无恢复路径 |
| P1-15 | env-guard 非生产整体跳过 | `config/env-guard.ts:11-14`；黑名单只含 `dev-*`，`change-me-jwt-secret`/`change-me-storage-secret` 不在内 | 照抄模板起生产不会被拦 |

### P2 — 体验与工程债

- 检验保存按钮不吸附（`lab_entry_page.dart:1276-1282` 在 ListView 末尾），填完要滚过 26 个可选指标 chip 才能保存。
- 量表、排便细表、用药记录无删除（用药只能「停用」）。
- 无搜索 / 无 Dismissible / 无长按菜单 / 无撤销——记录多了只能靠滚。
- 用药历史与复查列表用 `for` 展开进 `Column`（`medication_history_section.dart:531-555`、`followup_page.dart:148`），多年数据时卡顿。
- 组件与 token 不统一：`annual_report_page.dart:161,167,237` 用 `Colors.grey/orange` 绕过 `context.ibd`；`medication_page.dart:284+` 自写 `_SectionHeader`。深色模式在部分页面失效。
- Web 无 ErrorBoundary（`App.tsx:48-55` 无 `errorElement`），任何渲染异常整页白屏；导航里硬编码 `href="/lab-panels.html"`（`App.tsx:37-44`）而该文件不存在，点击必 404。
- `parse-worker` 的 `pymupdf` 缺失时静默返回空文本（`app/pdf.py:11-14`），解析失败没有可见原因。
- `parse-worker` 无鉴权（`app/main.py:245-262`）；Redis 不支持 TLS/db（`:36-45`）。
- `packages/api-client/src/index.ts:203-209` 缺 sync/symptom/medication/injection/records/doctor 方法，小程序与 Web 复用不了后端能力。
- `copy_policy.dart:43-44` 的 `advisoryHitsIn` 在生产代码 0 调用，越界文案只能靠测试发现。
- `DisclaimerFooter` 实际挂 6 处，而 `kInterpretationPages` 只声明 5 个（`copy_policy.dart:31-37`），清单与实现不一致。

---

## 6. 只做三件事

如果只能改三处，按这个顺序：

### 6.1 把打卡压成「10 秒一件事」

打卡是唯一真日频入口，摩擦必须为 0。现状 11 个分区、首日无引导、漏一天补不回来。

做法：默认值 + 昨日模板前置（首日也显示）+ 只保留 5 个核心字段（腹痛、排便、腹泻、Bristol、整体感受），其余折叠进「补充」；补录页开放全部字段而不是 4 项。

### 6.2 把「复诊前夜」做成唯一高价值时刻

低频但决定「值不值得留着」。做法：一页可打印摘要（趋势图 + 用药变更 + 发作次数）+ 待问清单 + **标准活动度评分（HBI / partial Mayo）**。让医生看得懂，是产品最应该建立的专业壁垒。

### 6.3 把提醒做成闭环

注射 / 用药 / 复查三类提醒 + 完成后确认 + 漏打补救 + 解除真机推送阻塞。没有闭环的提醒只是噪音，还会被用户关掉。

### 6.4 工程侧的前置修复（不做了会持续失血）

1. 修 P0-1 / P0-3 / P0-4（三处纯代码缺陷，改动量小、收益直接）。
2. 修 P0-5：`markFailed`、队列不可用、超时都删原件，加 24h 未确认自动清理。
3. 修 P0-6：`parse.list` 改 `resolveOwnedPatientId`；`REQUIRE_POP` 默认 true；恢复流程不能拿用户输入当身份。
4. 补三端 build 门禁 + web 拆 chunk。

---

## 7. 附：本次分析的复核记录

为避免「文档说修了、代码没修」的误判，以下结论均亲自回码确认：

| 结论 | 复核方式 | 结果 |
|---|---|---|
| 大字体是替换而非相乘 | 读 `main.dart:119-123` + `accessibility.dart:16` | ✅ 确认，与 worklist 中 U12「已改为相乘」的描述不符 |
| i18n 只做壳层 | 读 `core/i18n/app_locale.dart` 全文 161 行 | ✅ 确认，48 个 key，业务页全中文 |
| Web 趋势无数据源 | `grep ibd_web_labs` 全 apps | ✅ 确认，仅 2 处命中（1 读 1 写） |
| 简洁模式隐藏检验入口 | 读 `dashboard_tab.dart:223-330` | ✅ 确认 |
| 打卡页无错误处理 | 读 `symptom_page.dart:124-233` | ✅ 确认，无 try/catch |
| 无标准活动度评分 | `grep CDAI\|HBI\|Mayo\|SCCAI` 全 lib | ✅ 确认，0 命中 |
| 用药提醒默认关 | 读 `reminder_prefs.dart:45-49` | ✅ 确认 |
| 解析失败不删原件 | 读 `parse.service.ts:321-325` | ✅ 确认 |
| `files DELETE` 恒 403 | 读 `files.controller.ts:95-105` | ✅ 确认 |
| Skill 控制器无鉴权 | 读 `skill.controller.ts:8-19` | ✅ 确认，类上无 `@UseGuards` |
| 匿名可铸任意 appUserId 会话 | 读 `auth.controller.ts:59-101` + `auth.service.ts:276-287` | ✅ 确认 |
| 密文备份服务端不可解密 | 读 `backup_crypto.dart` + `sync-snapshot.entity.ts` | ✅ 确认，AES-256-GCM + PBKDF2 10 万次 |

**一处需要修正的子结论**：后端走查报告称「`GET /sync/ciphertexts?appUserId=他人` 可拉他人密文快照」。复核 `services/api/src/auth/app-user-id.ts:8-18` 后发现 `resolveAppUserId` 会比对 JWT 内身份并在不一致时抛 `ForbiddenException`，因此该接口本身是安全的。真正的越权面在 `parse.list`（不校验归属）与会话铸造（可自述任意 appUserId）。

---

## 8. 一句话总结

**这是一个设计方向正确、工程底子扎实、但还没有想清楚「用户为什么留下」的产品。** 它已经把「数据只在本机」做成了真实的技术约束，也把打卡页的每一个细节都打磨过；它缺的不是功能，而是三样东西：**一条让用户每天回来的路径、一个让医生愿意用的界面、一套让「数据只在本机」在失败路径上也成立的机制。**