# PRD v1.3 工作清单（可执行 · 可验收）

> **用途**：`docs/IBD病程管理程序PRD-v1.2.md` → v1.3 的排期基线。只收「改 PRD 口径 + 补齐能力」的工作项，不收日常 bugfix。
> **输入**：`audit-evidence/v13-issue-matrix.md`（30 条 C 项 + 9 条 B 项，均含 V1.2 行号与建议动作）；Lead 修正决策 10 条；`audit-evidence/v13-medical-evidence.md`（**2026-11-02 已生成**，FCP 分层以该卷为准）；`audit-evidence/v13-code-evidence.md`（file:line 代码事实）。
>
> **当前进度（2026-12-21）**：PRD v1.3 文本已落地（`docs/IBD病程管理程序PRD-v1.3.md`，1570 行）；英文版 `docs/IBD-Disease-Course-Management-PRD-v1.3.md` 已交付（V13-43）。**批0 全部完成**：V13-01/04/05/06 的 UI/代码部分已落地（证据 `docs/audit-evidence/V13-01/04/05/06.md`），V13-02/V13-03 为 PRD 文本。**批1 进行中**：V13-07 指标字典、V13-08 检验宽表、V13-09 参考范围来源优先级、V13-10 值语义、V13-11 解析追溯与 accuracy 口径已完成（证据 `docs/audit-evidence/V13-07.md`、`V13-08.md`、`V13-09.md`、`V13-10.md`、`V13-11.md`；长表 + 宽表同事务双写、列只增不删、参考范围 PDF 原文优先于映射表并标来源、带运算符/定性值只记原文不做数值比较、解析项可回溯 confidence/aliasesHit/sourcePdf 且准确率无样本显示「暂无」）、V13-12 activity_score 三拆与 SES-CD 0–56 口径已完成（证据 `docs/audit-evidence/V13-12.md`；`exams` 表 v15 拆 score_type/score_value/score_raw/score_table_version，SES-CD 量程 0–56 与分段、超量程标「超出量程」不拒存，IBUS-SAS 状态改三档）、V13-13 超声综合评估归并已完成（证据 `docs/audit-evidence/V13-13.md`；Limberg 与肠壁厚度/分层、IBUS-SAS 并列进「超声综合评估」分组，不再单列 Limberg 趋势、不出好转/加重结论）、V13-14 检查类型六值枚举 + 兼容映射已完成（证据 `docs/audit-evidence/V13-14.md`；`exams` 表 v16 增 `type_code`，`type` 存报告原名称原值留档，六值下拉录入、按 `type_code` 分组统计无「未知」，旧数据按原值关键词回填映射；证据 `docs/audit-evidence/V13-14.md`）、V13-15 ParseReviewQueue 待核对队列已完成（证据 `docs/audit-evidence/V13-15.md`；`parse_review_queue` 表 v17，解析抛错/零指标即入队 pending，同文件重复失败只累加 `fail_count` 不增行，人工补齐转 `manual_fixed` 移出待核对，可重新打开；入口「设置 → 解析待核对队列」，队列随密文备份导出/恢复）、V13-16 已处理 PDF 清单已完成（证据 `docs/audit-evidence/V13-16.md`；`processed_pdf_log` 表 v18，检验解析成功/失败都记账，去重键 `lab|日期|项目`（排序去重）与 `exam|日期|类型`，同名同大小落 `skipped_duplicate` 不增行并提示，改名/改大小落 `updated`，解析结果摘要随清单留档，删原件后仍可查；入口「设置 → 已处理 PDF 清单」，按处理日期倒序分页 20 条/页）、V13-17 记录级去重与重复提示已完成（证据 `docs/audit-evidence/V13-17.md`；去重键 lab|日期|项目（排序去重）与 exam|日期|六值类型，命中已有记录不新增行、不覆盖旧行，界面弹「这份检验/检查已经录过了」；库未打开或查询失败时退回普通写入，备份恢复不走去重）、V13-18 检查记录服务端化 + 报告路径策略已完成（证据 `docs/audit-evidence/V13-18.md`；服务端 `exams` 实体/迁移/模块 + `/api/v1/exams`，按 `(patientId, clientRecordKey)` 幂等，重复推送返回 duplicate 不新增行；App 库 v19 增 `report_path`/`server_id`/`synced_at`，录入弹窗可填报告索引（只存字符串、原件按用完即删），列表可复制索引、可「同步到云端」，断网先落本机、联网重推不重复）、V13-19 每日日记补体重/体温/急性加重/夜间症状已完成（证据 `docs/audit-evidence/V13-19.md`；`symptom_diaries` 表 v20 增 weight_kg/fever_c/flare_flag/nocturnal_symptom 且未记录留 NULL 不臆造 0，体温 >38℃ 与自述急性加重进入 Flare 🔴 原因，打卡页「体重与体温」分区含即时红框提示，趋势页新增体重曲线，四列随密文备份导出/恢复）、V13-20 注射排期医嘱优先已完成（证据 `docs/audit-evidence/V13-20.md`；`injections` 表 v21 增 `next_appointment`/`schedule_rule`/`deviation_days`/`deviation_reason`/`deviation_note`/`reschedule_log`，`next_appointment` 为下次注射最高优先且 `planned_date` 一字不改，未设预约回退计划日期，「上次实际 + 56 天」只作参考并提示「相差 N 天，已按预约延后/提前记录，未改动医嘱」，偏差天数 = 实际 − 预约（无预约取计划）只读、7 值偏差理由与备注均选填不阻断；注入/维持双频率：App 暂按单频 8 周排期，协议库差异见 V13-35））、V13-21 记录型实体 schema 已完成（证据 `docs/audit-evidence/V13-21.md`；库 v22 建 `encounters`/`immunizations`/`nutrition_records`/`psych_checks` 四表 + 索引，可注入仓储层读写，Encounter 三值、疫苗与筛查用 category 区分、BMI 缺身高留空不估算并带体重下降信号、心理 0–6/0–6/0–7 越界只提示，v21→v22 建表幂等且旧数据不动；5 实体均为「✅ App 数据层 / ❌ 界面与服务端未产品化」）、V13-22 用药变更史七类 + 用药监测频率枚举已完成（证据 `docs/audit-evidence/V13-22.md`；库 v23 建 `medication_changes` 七类变更表（旧 adjust/pause/resume/stop/switch 映射为 dose_change/hold/route_change/stop/resume，原值留 `legacy_code`，未知类型拒绝写入）与 `monitoring_items` 六值频率表（`as_directed`/`per_injection` 不判逾期只提示，P1M–P12M 加月得到期日、到期当天不算逾期、过期第 1 天起算逾期天数，未知频率拒绝写入）；界面在「用药」页新增「用药变更史」与「用药监测」两区块；七类各占时间轴一类，v22→v23 建表幂等且既有 medications 表不动）、V13-23 统一 TimelineEvent 表 + 九类排序权重已完成（证据 `docs/audit-evidence/V13-23.md`；库 v24 建 `timeline_events`，唯一索引 `(type, ref_id)` 保证同一事件不重复，九类权重 90/80/70/60/50/40/30/20/10 单测锁定「用药变更>注射>就诊>检查>检验>症状>疫苗>营养>心理」，检验/检查/注射/用药变更写入即同事务挂钩、其余 8 张源表由 `syncIncremental()` 增量补齐，时间线页两段式展示「近 12 个月」与「历史事件（>12 个月）」且历史不删除、支持手动整节重建）、V13-24 检验日期四层优先级已完成（证据 `docs/audit-evidence/V13-24.md`；库 v25 `labs.date_source` 落 sample/collected/reported/filename/manual，提取顺序样本号 `20\d{6}G\d+` → 采集日期 → 报告时间 → 文件名，命中即止，某层日期非法则继续下一层，四层都没命中不覆盖已填日期并以「日期」为缺失项写进待核对队列；本地 `.txt` 有正文可跑四层，云端解析不回传正文故只走文件名兜底）、V13-25 指标名子串误匹配排除规则已完成（证据 `docs/audit-evidence/V13-25.md`；新增 `lab_name_match.dart` 的 `MetricNameRuleSet`：拉丁别名整词（`CR` 不命中 `CRP`、`CA` 不命中 `CA125`、`P` 不命中 `PLT`）、中文靠排除清单、多候选按命中长度取最长且长度并列才交待核对；排除词落在字典 `conflicts`（补 P 的「碱性磷酸酶」、CA 的「钙卫蛋白」、ALB 的「白蛋白/球蛋白」/`A/G`/`AG`、Hb 的「糖化血红蛋白」，AGR 补别名「白蛋白/球蛋白比值」），匹配函数内无具体指标名；8 例冲突样本 + 40 项规范名 + 18 个常见写法回归全过，「胆红素」仍 3 候选进待核对）、V13-26 病案号等非检验数值过滤已完成（证据 `docs/audit-evidence/V13-26.md`；新增 `lab_noise_filter.dart` 七条数据驱动规则（病案号/样本号/床号/页码/日期/序号/长数字流水号），过滤点 `_applyParsedItems` 覆盖本地 Skill 与云端两条链路，被滤行不进表单不入库，解析卡片新增「解析日志：已过滤 n 条非检验数值（病案号 ×1、样本号 ×1）」并逐条列出命中项；`LabNoiseFilter(rules:, patientId:, minLongDigits:)` 可配置，`13070186` 示例与「同批正常指标不受影响」均有单测）、V13-27 检查报告解析流程 + 档案产品化已完成（证据 `docs/audit-evidence/V13-27.md`；新增 `exam_parse.dart` 五层日期（检查日期>报告日期>报告时间>样本号/超声号>文件名）与六值类型识别、`mergeExamParseResults` 按「日期+类型+部位」把同报告多项目合并 1 条并在 `exams.note`（v26）列全部项目、跨日期/独立部位分条；`exam_parse_apply.dart` 统一落库并接 V13-15 待核对队列、V13-16 已处理清单、V13-17 记录级去重与重复提示；入口「检查 → 解析检查报告（文本）」；PRD L49 口径已拆成「检验报告（已跑通）/ 检查报告（Skill 侧试跑，产品化见 §2.1.5）」；❌ 图片型 PDF/OCR 与服务端检查解析仍未实现）、V13-28 症状日记补录（体温 35–42℃ 校验、四项可空、只改这四项不覆盖该日其他列）已完成（证据 `docs/audit-evidence/V13-28.md`；新增 `wellness_backfill.dart` 与补录页，入口为打卡页 AppBar history 图标；`SymptomRepository.upsertWellness` 读-改-写合并写入，未触碰的列原样保留）、V13-29 用药监测清单模块已完成（证据 `docs/audit-evidence/V13-29.md`；`monitoring_items` v23 支持 7 种可创建状态（PRD 六值 + 「不设频率（仅记录）」，`planned_frequency` 落空串），`as_directed` 与不设频率都不判逾期只提示，P1M–P12M 按到期日算逾期天数，未知频率拒绝写入；界面新增逾期横幅「有 n 项监测已到期」、逾期项置顶、卡片显示「上次复查」并可「标记已复查」（写 `last_date`/`last_result`/`reviewed`）；PRD §2.2.4 已标 ✅ App 已实现 / ❌ 服务端无监测表与逾期判定）、V13-30 用药变更史模块（七类）已完成（证据 `docs/audit-evidence/V13-30.md`；库 v27 增 `medication_changes.legacy_code`（旧 5 值 adjust/pause/resume/stop/switch 原值可追溯）；停药必填原因为界面 + 仓储双层校验（`medicationChangeReasonIssue`，仓储层直接抛错，绕过 UI 也写不进）；`medicationPlanIssues` 自动比对变更史与当前用药——最近一次为停止而当前用药仍在用/暂停 → 横幅列出「已停药但当前用药仍在用」，最近一次为开始/恢复/调量而当前用药无记录 → 提示缺记录；界面展示「当前方案（据变更史推导）」；当前用药读取 5 秒超时失败只跳过比对、不误报；变更随备份导出/按 id 去重恢复）；V13-31 就诊/住院/急诊模块已完成（证据 `docs/audit-evidence/V13-31.md`；`encounters` v22 三类型录入 + 列表 + 类型筛选计数，字段留空存 NULL 不写「无」，主诉与处理都空拒绝保存，记录后 `syncIncremental()` 自动生成时间轴 encounter 事件；就诊摘要新增【最近就诊】段，取 `visit_date` 最新一条并拼机构/科室/医生/主诉/处理/住院区间/住院号）；V13-32 疫苗与感染筛查模块已完成（证据 `docs/audit-evidence/V13-32.md`；`immunizations` v22 录入页「疫苗与筛查」：类别下拉（疫苗/感染筛查）+ 日期 + 项目 + 剂次（可选，非正整数给提示）+ 结果 + 备注，留空不写「无」，缺剂次写「剂次未记录」而不是第 0 剂；列表按类别筛选并给计数；页面与空态只陈述「只记录已经发生的项目，不做该不该接种的判断；具体请咨询医生」，单测断言「建议接种 / 需要补种 / 应接种」零命中；记录后 `syncIncremental()` 补 immunization 事件进时间轴；`ImmunizationRepository.listAll` 修正未知类别不再退化为「全部」）；V13-33 营养状态模块已完成（证据 `docs/audit-evidence/V13-33.md`；`nutrition_records` v28 增 `height_cm`，BMI 由身高体重派生且不可手改——录入弹窗无任何 BMI 输入框、只读块实时显示 `BMI：22.9（派生）`，缺身高显示「未记录（缺身高）」不估算；特殊饮食起止（结束早于开始拒绝保存，三种区间文案）；`nutritionFactLine` 一行事实摘要；营养检验不双写有结构断言：表内无检验列、全库仅 `nutrition_records` 一张 nutrition 表；入口「分析 → 就诊与报告 → 营养状态」）、V13-34 心理轻量记录（PHQ-2 / GAD-2 + 受影响天数）已完成（证据 `docs/audit-evidence/V13-34.md`；新增 `psych_facts.dart` 与心理筛查页，入口「分析 → 就诊与报告 → 心理筛查」；可只填 PHQ-2 或 GAD-2，不要求 PHQ-9；三项（PHQ-2 / GAD-2 / 受影响天数）至少填一项，分数各 0–6、天数 0–31，界面与 `PsychCheckRepository.insert` 双层校验，越界或全空直接拒绝写入；≥3 分只提示「需要进一步评估（阳性应转完整量表），具体请咨询医生」，不做诊断、不给用药建议；月度节奏为产品节奏而非指南要求，上次筛查 +1 个月（夹目标月最后一天）到期后只在页面顶部提示，可「本期不再提醒」或彻底关闭，不写待办、不阻塞录入；prefs 键 `psych_monthly_enabled` / `psych_monthly_dismissed_for` 读写失败静默；本项不改表，沿用 `psych_checks` v22）；、V13-35 注射排期纠偏已完成（证据 `docs/audit-evidence/V13-35.md`；服务端 `complete` 默认不再顺延（`rescheduleDelay === true` 才顺延），开启需 `rescheduleConfirmed` 二次确认且返回文案写明「仅作参考、不改动医嘱排期」；`upcoming` 与偏差基准改以 `nextAppointment` 优先；偏差天数保留负值（提前为负），原因/备注为空存 NULL 不阻断；迁移 `1727900000000-AddInjectionScheduleFields`；App 时间线补显偏差 · 原因 · 备注；诱导/维持双频率服务端四协议本已按周偏移实现）、V13-36 预警规则表（10 类）已完成（证据 `docs/audit-evidence/V13-36.md`；新增 `core/rules/warning_rules.dart` 10 条数据驱动规则，每条含编号/触发条件/数据源/输出/**文案禁令**，`warningRuleTableIssue()` 自检编号连续、编码唯一、输出无禁令词；FCP 按 D-1 分层（报告参考上限优先，无参考时 >150 提示活动、50–150 只记灰区，不再用单一 200 μg/g），症状趋势固定「只展示，不作结论」；入口「分析 → 预警规则表」同时列出本机命中与依据）；V13-37 待办中心已完成（证据 `docs/audit-evidence/V13-37.md`；库 v29 建 `todos` 表 + `core/todo/` 仓储与「分析 → 待办中心」页，去重键 `ruleCode|eventKey` 保证同一事件不重复生成，完成写 `completed_at` 与备注、可重新打开，清空已完成需确认，随密文备份导出并按去重键幂等恢复；`flutter test` 604 项通过）；V13-38 统一时间轴呈现已完成（证据 `docs/audit-evidence/V13-38.md`；PRD 新增 §2.4.3 呈现口径：九类固定图标/颜色/标签 + 排序键 `at DESC, sort_weight DESC, created_at ASC, id ASC`（权重 90…10 快照锁定）+ 默认仅近 12 个月 + 历史事件每页 10 条游标翻页（`olderPage`，`limit + 1` 判尾页、页面按 `id` 去重，滚动到底自动续页）+ 进入页面只增量补齐不重建；`flutter test` 606 项通过）；V13-39 活动度与量表呈现口径已完成（证据 `docs/audit-evidence/V13-39.md`；SES-CD 值行统一「原文 / 数值 · 分段」（0–2/3–6/7–15/≥16，无法判定时显示「分段缺失」），仪表盘/详情页不产出「Limberg 好转/加重」；量表文案去「SF-36 得分」「标准 8 维」「SIBDQ 得分」，短名统一 `PHQ-9` / `IBDQ 自评` / `生活质量自评` / `Mini QoL`；量表页默认只显示各量表最近一次，历史默认折叠为「查看全部 n 条历史」，SF-36 8 域趋势默认折叠；`flutter test` 609 项通过）；V13-40 预警与解读文案去建议化已完成（证据 `docs/audit-evidence/V13-40.md`；新增 `core/ui/copy_policy.dart` 禁词表（`kAdvisoryPhrases` 16 条固定搭配 + `advisoryHitsIn` + `kBoundaryMarker` + `kShowToDoctorPhrase`），全仓 `lib/` 禁词 0 命中；改写 11 处 UI 文案（flare_page 区块标题「建议」→「可以怎么做」、ai_rules 排便提示、symptom_page 体温提示、clinical_pages/drug_review_page「医生建议」→「医生意见」、processed_pdf_page、medication_change/medication_history_section「必须」→「需」、my_doctors_page「医生建议」→「医生留言」、warning_rules_page「诊疗建议」→「诊疗意见」）；5 个解读页 `DisclaimerFooter` 回指 §1.5；`boundary_copy_test.dart` 由 2 例扩为 4 例全仓守卫；`flutter test` 611 项通过）、V13-41 数据完整性自检已完成（证据 `docs/audit-evidence/V13-41.md`；`core/diagnostics/data_integrity_check.dart` 11 项判定 + 三态 + 修复入口，`features/settings/data_check_page.dart` 数据体检页与设置页入口，`LocalDb.schemaVersion` 常量；`flutter test` 624 项通过）、V13-42 备份与导出目录约定已完成（证据 `docs/audit-evidence/V13-42.md`；`core/export/export_naming.dart` 单点命名 + `docs/backup-export-convention.md`：JSON 备份 `ibders_backup_<时间戳>.json`、CSV 目录 `ibders_export_<时间戳>/`、归档 `IBDers备份/<yyyy-MM>/`、恢复契约 format/schemaVersion/17 顶层键，明确不做 PDF/DOCX/zip；`flutter test` 630 项通过）；V13-44 注射偏差理由字段与偏差天数已完成（证据 `docs/audit-evidence/V13-44.md`；7 值枚举 `deviationReasonIssue` + 仓储层拒绝未知码、时间轴摘要合成「延后 5 天：预约或门诊冲突」、服务端 `DEVIATION_REASONS` 校验 400、`planned_date` 回归断言不变；`flutter test` 633 项通过、`smoke:injections` ok）；批0–批4 全部完成；closeout 收口已完成（证据 `docs/audit-evidence/closeout.md` + 索引 `docs/audit-evidence/README.md`；44 行状态与证据逐项核对一致、补 V13-02/03 证据、修正 V13-43 状态；`flutter analyze` 仅 2 条存量 info、`flutter test` 633 项通过、`smoke:exams` 与 `smoke:injections` 均 ok）。
> **配套**：仓库规则要求新增工作必须登记进 [docs/session-worklist.md](session-worklist.md)（见 README「工作清单状态规则」）；代码类验收执行 [README 二次验证规则](../README.zh-CN.md#二次验证规则强制)。
> **范围边界**：本清单不新增手术、PDF/DOCX 导出、AI 预测类工作（见附 C）。

## 0. 使用规则

### 0.1 状态与登记

| 字段 | 规则 |
|---|---|
| 状态 | 全表初始 `待办`；开工改 `进行中`、完成改 `已完成`、受阻改 `阻塞` 并写原因。状态必须**同时**回写 `session-worklist.md`，只改面板不改清单＝未完成 |
| 登记 | 每个 V13 ID 已在 `session-worklist.md` 新增 **P8.5「PRD v1.3 对齐」**段逐行登记（2026-11-02），验收标准引用本表同名行 |
| 关闭 | 关闭前须满足附 B 全部 DoD；无证据不得关；无法验证的标 `阻塞` 并写解除条件 |

### 0.2 优先级

| 级别 | 定义 |
|---|---|
| P0 | 不做则 v1.3 不成立，或触碰合规红线（医学口径错、诊断/建议越界、数据模型阻塞后续批次） |
| P1 | 影响数据质量或口径一致性，应进 v1.3，可与 P0 分两步落地 |
| P2 | 工程规范/文档完备性，可后置到 v1.4 |

### 0.3 工作量（粗估，单人日）

S ≤ 0.5 天（口径/文案/单字段）｜M 1–2 天（模型/单模块）｜L 3–5 天（跨端改造/迁移+端到端验收）。

### 0.4 批次顺序（严格串行）

批0 文档与口径 → 批1 数据模型与指标字典（**阻塞批2/3/4**）→ 批2 解析能力 → 批3 模块补全 → 批4 规则与呈现。
批1 内按 V13-07 指标字典 → V13-08 宽表 → V13-12/13 评分 → V13-15/16/17 档案三件套 → 其余顺序执行。

---

## 1. 批0 · 文档与口径（只改 PRD 文本与口径，不写业务代码）

| ID | 任务 | PRD v1.3 章节 | 现状（Skill / App） | 动作 | 验收标准（可判定） | 依赖 | 工作量 | 优先级 | 状态 |
|---|---|---|---|---|---|---|---|---|---|
| V13-01 | 全局产品边界与文案禁令（PRD 文本已完成，剩余 UI） | §1.5（已落地）；回指 §2.5.2、§2.7.3、§4.1 | **PRD §1.5 已落地**；剩余：5 个解读页 UI 未回指 §1.5，UI 文案仍有「建议就医」类表述 | 5 个解读页回指 §1.5；全仓 UI 禁用词清理（与 V13-40 同批） | 5 个解读页均可见边界声明并回指 §1.5；UI grep「建议立即就医/建议近期复查/推荐治疗/应加用」共 0 命中 | 无 | S | P0 | 无 | S | P0 | 已完成（2026-11-02；证据 `docs/audit-evidence/V13-01.md`；5 个解读页经 `DisclaimerFooter` 回指 §1.5 与 `kBoundaryRef`，`core/ui/copy_policy.dart` 16 条固定搭配全仓 0 命中，`test/boundary_copy_test.dart` 守卫） |
| V13-02 | 文档头五态图例 + V1.3 修订清单 + §4.2.6 矩阵 + §7 遗留待办 | 文档头；§4.2.6；§7；§9 | 已完成（PRD 文本，2026-11-02） | 无 | v1.3 已含：五态图例（✅/⚠️/🧩/❌/➕）、21 条 V1.2→V1.3 修订清单、§4.2.6 增 10 行、§7 增 7 组待办 | — | S | P0 | 已完成（2026-11-02；证据 `docs/audit-evidence/V13-02.md`；五态图例 :10、V1.2→V1.3 修订清单 21 条 :1656–1676、§4.2.6 补 10 行、§7 V1.3 新增七组 :1585–1591） |
| V13-03 | 附录 B Skill v1.4.1 能力映射表 | 附录 B | 已完成（PRD 文本，2026-11-02） | 无 | 16 行能力映射在位；版本号来自 Skill 版本记录（1.0.0–1.4.1） | V13-02 | S | P1 | 已完成（2026-11-02；证据 `docs/audit-evidence/V13-03.md`；附录B :1678、16 行映射 :1685–1700） |
| V13-04 | 粪便钙卫蛋白分层参考 + 阈值线纠偏 | §2.1.3 L205–222；§2.6 趋势；§2.11 规则引用 | **PRD 口径已落地**：报告参考线 + 分层 ≤50 / 50–150 / >150（AGA 场景）、删「金标准/缓解线」。代码 `lab_panels.dart:69,172` 仍写死 `refMax=200`；趋势仅一条阈值线 | 分层线可分别开关；阈值线标注来源（报告参考 / 指南场景）；200 仅作「某院报告参考上限」示例 | 数值来源＝v13-medical-evidence.md（≤50 阴性 / 50–150 灰区 / >150 提示活动性炎症）；PRD「200 缓解线」0 命中；UI 图例含三层区间与「参考线非诊断结论」；阈值常量仅 1 处定义 | 无 | S | P0 | 无 | S | P0 | 已完成（2026-11-02；证据 `docs/audit-evidence/V13-04.md`；分层 ≤50/50–150/>150 已成表，200 仅作「某院报告参考上限」注释（`core/lab/lab_panels.dart:156,261`；:424 的 200 属前白蛋白 refMin，与 FCP 无关）；PRD「200 缓解线」0 命中） |
| V13-05 | SF-36 可比性禁令与 UI 命名 | §2.7.4 L495–509；§2.6 呈现 | **PRD 已落地**禁令与「域映射/锚点与标准不同、无 PCS/MCS」说明；UI 仍可能以「SF-36 得分」呈现 | UI 标签改「生活质量自评（简化版）」；量表页常驻禁令 | 全仓 UI 与 PRD grep「SF-36 得分」0 命中；量表页有禁令文案；8 域 0–100 与旧版快照逐项一致 | 无 | S | P1 | 无 | S | P1 | 已完成（2026-11-02；证据 `docs/audit-evidence/V13-05.md`；分段标签与短名均为「生活质量自评」（`features/analysis/survey_page.dart:281`、`core/survey/survey_kit.dart:288`），「SF-36 得分」全仓 0 命中，禁令见 `survey_kit.dart:305` 与 `test/survey_comparability_test.dart`） |
| V13-06 | IBDQ 定义纠偏（自定义 10 题，非 SIBDQ） | §2.7.4 L500 | **PRD 已落地**：自定义 10 题 1–5 分、总分 10–50、非 SIBDQ；UI 标题仍为「简版 IBDQ」 | UI 标题含「自定义」；补总分范围断言测试；标准 SIBDQ 仅列「可选后续项」不排期 | UI 标题含「自定义」；单测断言总分 10–50；不与 SIBDQ 结论并列展示 | 无 | S | P1 | 无 | S | P1 | 已完成（2026-11-02；证据 `docs/audit-evidence/V13-06.md`；标题「IBDQ · 肠道生活质量（自定义，10 题，非 SIBDQ）」（`core/survey/survey_kit.dart:274`），总分 10–50 有单测断言，与 SIBDQ 结论不并列） |
| V13-43 | 英文版 PRD v1.3 翻译 | 全文 | 未开始；当前仅中文 v1.3，英文停留在 v1.2 | 中文定稿后同步翻译 `IBD-Disease-Course-Management-PRD-v1.3.md`，与中文逐节对齐（重点 §1.5 / §2.1.5–2.1.7 / §2.2.3–2.2.5 / §2.8–2.11 / §3.2） | 英文版节数与中文一致（允许标题本地化）；关键口径（FCP 分层、SES-CD 0–56、Limberg 0–3、SF-36 禁令、注射医嘱优先）逐条对应；无新增承诺 | V13-02 | L | P1 | V13-02 | L | P1 | 已完成（2026-12-21；证据 `docs/audit-evidence/V13-43.md`；`docs/IBD-Disease-Course-Management-PRD-v1.3.md` 与中文逐节对应，h1–h5/表格行/代码块计数一致；V13-44 后两版同步更新） |

## 2. 批1 · 数据模型与指标字典（阻塞批2/3/4；每项以迁移后行为断言验收）

| ID | 任务 | PRD v1.3 章节 | 现状（Skill / App） | 动作 | 验收标准（可判定） | 依赖 | 工作量 | 优先级 | 状态 |
|---|---|---|---|---|---|---|---|---|---|
| V13-07 | 指标字典（核心 14 + 可选 26） | §2.1.2、§2.1.3、§2.1.7（新增） | App：仅 7 项核心面板；手动录入按类别分组无清单；无字典 | 建字典表（规范名/别名/单位/参考范围/核心或可选/是否派生）；录入面板与趋势指标选择同源读字典 | 字典行数＝14 核心 + 26 可选；录入面板可选指标数＝字典可选数；趋势下拉无字典外指标；缺字典项时构建测试失败 | 无 | L | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-07.md`；`flutter test` 206 项通过） |
| V13-08 | 检验长表 → 宽表（解析中间态 + 存储） | §3.1 L587–596；§2.1.1 输出 | App/服务端：嵌套 items[] 文档式，无宽表；列集合随解析浮动 | 解析长表 + 存储宽表双写（同事务）；列＝核心 ∪ 历史出现可选指标，未测留空，只增不删 | 解析 1 份报告后 long 行数＝items 数、wide 恰 1 行；未测列为空不报错；出现新可选指标时自动加列且旧行空值；重解析不产生重复列 | V13-07 | L | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-08.md`；`flutter test` 215 项通过） |
| V13-09 | LabItem 参考范围来源优先级 | §3.1；§2.1.1 | Skill：PDF 原文优先已跑通；App：模板常量 ref_range，referenceRange 仅拆 min/max，无来源 | 加 refSource（pdf/mapping），两值并存，PDF 优先；UI 标「来自映射表」 | PDF 自带范围时 refSource=pdf 且值等于原文；缺失时 refSource=mapping 且回退默认；并存时展示 PDF 值并有来源标记 | V13-08 | M | P1 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-09.md`；`flutter test` 226 项通过） |
| V13-10 | LabItem 值语义（运算符/定性原文） | §2.1.1 L152/L161；§3.1 L592 | PRD 将 value 定义为浮点数；无运算符承载；异常判定会做数值比较 | 加 valueOperator / valueRaw / valueQualitative；异常判定不得对带运算符值做数值比较 | 「>1800」入库 valueRaw 原样、value 可空带 operator，UI 原样展示；该值不出现「高于参考上限」数值判断（单测）；定性「阴性」不参与数值排序 | V13-08 | M | P1 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-10.md`；`flutter test` 246 项通过） |
| V13-11 | 解析追溯字段与 accuracy 口径 | §3.1 L587–596、L646；§2.1.1 | 无 confidence/aliasesHit/sourcePdf；accuracy 有列无统计（L704） | 加 confidence、aliasesHit、sourcePdf（先落库后统计）；accuracy 统计口径写入 §2.1.1 | 任一解析结果可查 confidence 数值与命中别名；无样本时显示「暂无」而非 0%；旧数据字段为空不报错 | V13-08 | M | P1 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-11.md`；`flutter test` 255 项通过） |
| V13-12 | activity_score 三拆 + SES-CD 总分口径 | §2.1.4 L237；§2.6.1 L416；§3.1 L604；§2.1.5（新增） | App：单一 score 自由文本 + 正则提 Limberg/SES-CD；Skill：肠镜 SES-CD、超声 IBUS-SAS 原文已跑通 | activity_score{score_type, score_value, score_raw}；SES-CD 总分口径 0–56，吻合口狭窄项是否计入须注明（另计/不含）；分段存储；IBUS-SAS 状态改三档 | 缺 activity_score 的旧数据不报错、score_raw 原样展示；SES-CD 输入 56 通过、57 拒绝或标异常（行为固定）；仪表盘/摘要显示分段或「分段缺失」 | 无 | L | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-12.md`；`flutter test` 268 项通过） |
| V13-13 | 超声综合评估归并（Limberg / IBUS-SAS） | §2.6.1 L415；§2.1.4 L237 | App：Limberg 当独立炎症指标做趋势；PRD 写「IBUS-SAS 未支持」（过宽） | Limberg（血流信号分级）归入「超声综合评估」，与肠壁厚度、IBUS-SAS 并列；不单独出好转/加重结论；IBUS-SAS 状态改三档 | PRD 仪表盘不再出现「Limberg 好转/加重」字样；分组标题为「超声综合评估」；IBUS-SAS 三档文字在位且 App 标未实现 | V13-12 | S | P1 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-13.md`；`flutter test` 268 项通过） |
| V13-14 | 检查类型六值枚举 + 兼容映射 | §2.1.4 L227–231；§3.1 L600 | PRD/App：CT、MRI、X光、超声、胃肠镜、病理、胶囊内镜混排，无 CTE 单列/无「其他」兜底 | 六值枚举（肠镜/MRI小肠造影/CTE/病理/超声彩超/其他）+ 旧值兼容映射表（原值留档） | 旧数据「CT/X光」映射后落入六值之一且原值可查；新增检查只能选六值；统计按六值分组无「未知」 | 无 | M | P1 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-14.md`；`flutter test` 277 项通过） |
| V13-15 | ParseReviewQueue 待核对队列 | §2.1.6（新增）；§3.1 | Skill：解析失败人工核对队列已跑通；App/服务端：无，仅成功路径 | 建实体（文件名/路径/已识别/缺失项/原因/加入日期/状态 pending 或 manual_fixed）+ 列表与修正入口（界面见 V13-27） | 构造解析失败 → 队列 +1 条 pending；人工补齐后状态 manual_fixed 且移出 pending；同文件重复失败合并计数不增行 | 无 | M | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-15.md`；`flutter test` 285 项通过） |
| V13-16 | ProcessedPdfLog 已处理 PDF 清单 | §2.1.6（新增）；§4.1 L720 | 全文无；删原件后无「这份报告处理过」的痕迹 | 建实体（文件名/大小/日期/类型/去重键/处理日期/状态 done、updated、skipped_duplicate、failed、pending）；「用完即删」只删原件不删此表 | 删原件后清单仍可查该文件与解析结果；五状态均可构造出现；清单按处理日期倒序分页 | V13-15 | M | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-16.md`；`flutter test` 295 项通过） |
| V13-17 | 去重键（记录级）与重复提示 | §2.1.6；§3.1；§4.2.7 L876 | 全文无记录级去重；跨端仅快照 version 大者胜 | 去重键：检验＝日期+项目、检查＝日期+类型；重复→skipped_duplicate 并提示，不覆盖旧行 | 同日期同项目 PDF 重复上传 → 不新增行、清单落 skipped_duplicate 并弹提示；不同日期同项目、同日期不同项目均正常新增；重传不覆盖旧行 | V13-16 | M | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-17.md`；`flutter test` 304 项通过） |
| V13-18 | Examination 服务端化 + 报告路径策略 | §3.1、§3.2 L700；§4.1 L720 | App：仅客户端本地表；服务端无实体/API；附件 ❌ | 服务端实体 + API + 迁移方案；检查类默认留报告路径/索引、原件按策略删除，与已处理清单绑定 | App 新建检查后服务端 GET 可读且同一条；断网写入联网同步不重复；报告路径存在时清单可跳转；字段为空不阻塞保存 | 无 | L | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-18.md`；服务端 `exams` 实体/迁移/模块 + `smoke:exams` 通过，App 库 v19 增 report_path/server_id/synced_at、记录级幂等键推送，`flutter test` 313 项通过） |
| V13-19 | SymptomDiary 补字段（体重/发热/急性加重/夜间症状） | §2.7.1 L442–453；§3.1 L651–663 | App：symptom_diaries 仅 8 项，无体重/发热/急性加重；L480 承认缺体温字段 | 加 weightKg / feverC / flareFlag / nocturnalSymptom + 迁移；体重与体温作为预警输入 | 旧日记读新字段为 null 不报错；录体重后趋势出现该点；feverC>38 可触发 Flare 🔴 条件；迁移脚本重复执行 0 变更（幂等） | 无 | M | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-19.md`；`symptom_diaries` 表 v20 增四列且未记录留 NULL，体温 >38℃ 触发 Flare 🔴，趋势页体重曲线，`flutter test` 326 项通过） |
| V13-20 | Injection 加 nextAppointment / scheduleRule | §2.2.3 L288–293；§3.1 L621–629 | App：无 nextAppointment；L293 把「自动调整后续排期」当待实现目标 | 加字段（nextAppointment / scheduleRule / rescheduleLog / **deviationDays / deviationReason / deviationNote**）；设计边界改医嘱/预约优先、不自动改写医嘱；+56 天仅参考校验；诱导/维持双频率标注实现状态 | nextAppointment 为排期最高优先；+56 天与 nextAppointment 冲突时只提示「参考位移 N 天」不改日期；旧数据为空时回退旧计算不报错；实际日期≠计划/预约时偏差理由可选填写（验收见 V13-44） | 无 | M | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-20.md`；`injections` 表 v21 六列，预约优先不改 `planned_date`，56 天仅参考提示，偏差天数/7 值理由/备注可选，`flutter test` 336 项通过） |
| V13-44 | 注射偏差理由字段与偏差天数（可选填写） | §2.2.3 规则 6；§3.1 Injection | 无 deviation 字段；App「今天已打」只写 actual_date；服务端 complete 只写 actualDate；偏差无记录 | 加 deviationDays（系统计算、只读）、deviationReason（7 值枚举：doctor_adjusted / appointment_conflict / illness / travel_work / forgot / supply / other，**可选**）、deviationNote（**可选**）；实际日期与计划/预约相差 ≥1 天时提示可补理由，但**不阻断提交**；偏差不改 plannedDate/医嘱 | 相差 0 天可提交；相差 ≥1 天未选原因 → **仍可提交**，记录仅显示偏差天数；填原因则时间轴摘要含原因（如「延后 5 天：预约冲突」）；偏差天数正负正确（计划 11-14、实际 11-19 → +5）；后续 plannedDate 不变（回归断言） | V13-20 | S | P1 | 已完成（2026-12-22，证据 `docs/audit-evidence/V13-44.md`；7 值枚举仓储/服务端双层校验、时间轴摘要「延后 5 天：预约或门诊冲突」、`flutter test` 633 项通过） |
| V13-21 | 记录型实体 schema（就诊/疫苗/营养/心理） | §3.1；§2.8–§2.10（新增） | Skill 侧已跑通；App/服务端全仓 0 命中，未实现 | 建 Encounter、Vaccination、InfectionScreen、NutritionRecord、PsychCheck 实体 + 迁移；全部标「Skill 侧已跑通 / App 未实现 / 待产品化」 | 5 实体均可建表读写；PRD 三态标注 5/5 到位；旧库升级后无表缺失、无数据丢失（升级前后快照对比） | 无 | L | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-21.md`；`flutter test` 342 项通过） |
| V13-22 | MedicationChange 七类 + monitoring.frequency 枚举 | §2.2.2 L266；§2.2.4（新增）；§3.1 | 服务端已有 adjust/pause/resume/stop/switch 五值；无监测频率概念 | changeType 七值（start/stop/dose_change/route_change/frequency_change/hold/resume）+ 旧值映射；monitoring.frequency 枚举 as_directed/P1M/P3M/P6M/P12M/per_injection，as_directed 不参与逾期判定 | 七类均可写入并在时间轴各占一类；as_directed 永不产生逾期（单测）；P1M 到期 1 天即逾期；旧 5 值映射后无丢失 | 无 | M | P1 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-22.md`；`flutter test` 364 项通过） |
| V13-23 | 统一 TimelineEvent 表 + 排序权重 | §2.4.1 L340–356；§3.1 | App：timeline 仅 lab、med、med_end、inj_done、inj_plan、exam、surgery、qol 8 类；无唯一/增量/滚动 12 月/排序规则 | 统一事件表（type/at/refId/payload）+ 九类排序权重常量；增量追加、滚动 12 个月由查询层实现 | 九类事件在同一时间轴可见；同一事件不重复；默认查询返回近 12 个月；权重单测锁定「用药变更>注射>就诊>检查>检验>症状>疫苗>营养>心理」 | V13-21、V13-22 | L | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-23.md`；`flutter test` 384 项通过） |

## 3. 批2 · 解析能力（依赖批1 schema 与字典；T13 检查服务端化为本批前置）

| ID | 任务 | PRD v1.3 章节 | 现状（Skill / App） | 动作 | 验收标准（可判定） | 依赖 | 工作量 | 优先级 | 状态 |
|---|---|---|---|---|---|---|---|---|---|
| V13-24 | 检验日期四层优先级 | §2.1.1 L93–96 | Skill：四层已跑通；App：仅样本号 + 采集日期两级，无报告时间/文件名兜底，正则缺 20 前缀 | 四层：样本号 20\d{6}G\d+ > 采集日期 > 报告时间 > 文件名；先命中即止并留 dateSource | 四类样本各 3 例均取到预期日期且 dateSource 正确；无任何日期时落待核对队列不报错；「26G123」类不误判为样本号 | V13-15 | M | P1 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-24.md`；`flutter test` 415 项通过） |
| V13-25 | 指标名子串误匹配排除规则 | §2.1.1、§2.1.7（新增） | Skill：排除规则已跑通；App：仅 patient_id_mismatch / crp_multiline 两条硬编码 | 别名全词/边界匹配 + 排除清单（磷/碱性磷酸酶、钙/钙卫蛋白、肌酐/肌酸激酶、白蛋白/白球蛋白比） | 8 例冲突样本全部正确（「碱性磷酸酶」不命中「磷」、「钙卫蛋白」不命中「钙」）；回归样本命中率不降；规则可配置非硬编码 | V13-07 | M | P1 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-25.md`；`flutter test` 432 项通过） |
| V13-26 | 病案号等非检验数值过滤 | §2.1.1 | Skill：已跑通；App：只有一句「病案号误匹配过滤」，无字段/规则/示例 | 含 8 位病案号行不入 items；补规则与示例 | 示例 13070186 不入 items；同 PDF 正常指标不受影响；规则命中计数可在解析日志查看 | V13-25 | S | P2 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-26.md`；`flutter test` 444 项通过） |
| V13-27 | 检查报告解析流程 + 档案产品化（含 L49 口径修正） | §2.1.5、§2.1.6（新增）；§2.1.1 L49；§2.1.4 L238 | Skill：检查 PDF 解析试跑通过、未写入；App/服务端：无检查解析；L49 却声称支持检查 PDF，与 L238 矛盾 | 检查管线：类型枚举取六值；日期优先级 检查日期>报告日期>报告时间>样本号/超声号>文件名；同报告多项目合并 1 条并在备注列项目；不同日期或部位独立结论才分条；报告路径留档。同时落地待核对队列、已处理清单、重复提示 UI，并把 L49 改成「检查报告 Skill 侧试跑、产品化见 §2.1.5」 | 同份肠镜 PDF 含 3 项目 → 合并 1 条且备注含 3 项目；跨日期/不同部位 → 分 2 条；重复上传 → skipped_duplicate 且界面提示；解析失败 → 待核对队列 pending；PRD L49 不再声称检查 PDF 已实现 | V13-14、V13-15、V13-16、V13-17、V13-18 | L | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-27.md`；`flutter test` 477 项通过） |

## 4. 批3 · 模块补全（模型在批1，本批做录入/展示/业务逻辑）

| ID | 任务 | PRD v1.3 章节 | 现状（Skill / App） | 动作 | 验收标准（可判定） | 依赖 | 工作量 | 优先级 | 状态 |
|---|---|---|---|---|---|---|---|---|---|
| V13-28 | 症状日记补录界面（体重/发热/急性加重/夜间症状） | §2.7.1 L437–460 | ✅ App 已实现（`symptom_diaries` v20 四列 + 补录页 V13-28）；❌ 服务端未实现 | 录入与校验（体温 35–42℃）+ Flare 输入联动；四项均可空 | 四项可录入并回显；体温越界拒绝并提示；三项全空可保存；离线可用 | V13-19 | M | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-28.md`；`flutter test` 503 项通过） |
| V13-29 | 用药监测清单模块 | §2.2.4（新增） | Skill 侧已跑通；App 已实现（`monitoring_items` v23 + 监测清单 V13-29）；❌ 服务端无监测表与逾期判定 | 监测计划列表、频率枚举取用、逾期计算排除 as_directed、完成后留痕 | 7 种频率均可创建；as_directed 显示「遵医嘱」且无逾期标记；P1M 逾期出现待办且完成后记录时间；PRD 标「待产品化」 | V13-22 | M | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-29.md`；`flutter test` 509 项通过） |
| V13-30 | 用药变更史模块（七类） | §2.2.2 L260–276；§2.2.5（新增） | Skill 侧已跑通；App 已实现（`medication_changes` v27 + 变更史模块 V13-30）；❌ 服务端仅 5 值 | 七类变更录入/展示/接入时间轴；停药必须填原因 | 一次剂量调整生成 1 条 dose_change 且可查看前后值；停药无原因不可保存；变更史与当前方案一致（无「已停药仍在用」） | V13-22、V13-23 | M | P1 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-30.md`；`flutter test` 521 项通过） |
| V13-31 | 就诊 / 住院 / 急诊模块 | §2.8（新增） | Skill 侧已跑通；App 已实现（`encounters` v22 + 就诊记录页 V13-31）；❌ 服务端实体未实现 | 录入类型/日期/机构/科室/原因/转归 + 列表；就诊摘要可引用最近 1 次 | 三类各可创建 1 条并在时间轴出现；摘要可引用最近就诊；无记录时空态正常 | V13-21、V13-23 | M | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-31.md`；`flutter test` 534 项通过） |
| V13-32 | 疫苗与感染筛查模块 | §2.10（新增） | Skill 侧已跑通；App 已实现（`immunizations` v22 + 录入页 V13-32）；❌ 服务端实体未实现 | 疫苗/筛查项目 + 剂次 + 结果；只记录不判断是否需接种 | 疫苗与筛查各可录入 1 条（含剂次/日期/结果）；界面与文案不出现「建议接种/需要补种」；空态文案中性 | V13-21 | M | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-32.md`；`flutter test` 548 项通过） |
| V13-33 | 营养状态模块 | §2.9（新增）；§5.5 | Skill 侧已跑通；App 已实现（`nutrition_records` v28 + 营养状态页 V13-33）；❌ 服务端实体未实现 | 体重、身高、BMI 派生（不可手改）、特殊饮食起止；营养检验从检验表派生不双写 | 录入身高体重后 BMI 自动算出且不可编辑；特殊饮食有起止；营养检验值只在检验模块（grep 无双写表）；BMI 单测（70kg/1.75m→22.9） | V13-21 | M | P1 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-33.md`；`flutter test` 563 项通过） |
| V13-34 | 心理轻量记录（PHQ-2 / GAD-2 + 受影响天数） | §2.7.4 L495–509 | Skill 侧已跑通；App 已实现（`psych_checks` v22 + 心理筛查页 V13-34）；❌ 服务端无 PsychCheck 实体 | 月度可选轻量档 + 到期仅提示不强制、可关闭 | 可只填 PHQ-2/GAD-2 不填 PHQ-9；受影响天数 0–31 校验；到期提示可关闭且不阻塞其他操作 | V13-21 | M | P1 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-34.md`；`flutter test` 579 项通过） |
| V13-35 | 注射排期纠偏（服务端 complete） | §2.2.3 L277–309；§2.5.1 | 服务端 ✅ V13-35（`rescheduleDelay` 默认关闭 + `rescheduleConfirmed` 二次确认）；App ✅ 以 nextAppointment 优先 + 偏差可选原因/备注；❌ 图片型 PDF 解析未实现 | rescheduleDelay 默认关闭，改为可选并提示「仅参考、不改医嘱」；实际日期只记录，录入时若与计划/预约相差 ≥1 天，展示偏差天数并**可选**填写偏差原因（依赖 V13-44），不阻断保存；界面以 nextAppointment 优先 | 默认参数 complete 后后续排期日期不变（回归断言）；开启可选顺延需二次确认且写明「不改医嘱」；nextAppointment 存在时以它为准；偏差 ≥1 天时保存成功并显示偏差天数；未填原因不阻断；填了原因则在记录/时间轴显示 | V13-20 | M | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-35.md`；`flutter test` 581 项通过；`smoke:injections` ok） |

## 5. 批4 · 规则与呈现（依赖批3 数据源）

| ID | 任务 | PRD v1.3 章节 | 现状（Skill / App） | 动作 | 验收标准（可判定） | 依赖 | 工作量 | 优先级 | 状态 |
|---|---|---|---|---|---|---|---|---|---|
| V13-36 | 预警规则表（10 类） | §2.11（新增）；§5.2 | Skill 侧已跑通；App 已实现（`core/rules/warning_rules.dart`，10 类规则成表 + 本机命中，V13-36）；规则命中转待办属 V13-37 | 10 类规则逐条成表（编号/触发条件/数据源/输出/文案禁令）；FCP 用分层界值（报告参考上限优先；无参考时 ≤50 / 50–150 / >150，阳性与灰区分开，不写「缓解」）；症状趋势只展示不判上升 | 10 类规则各有可构造样本与期望输出；§2.11 与 §5.2 规则编号一一对应且无第二套阈值；症状趋势文案不含「上升/恶化」判定词 | V13-19、V13-22、V13-27 | L | P0 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-36.md`；`flutter test` 595 项通过） |
| V13-37 | 待办中心（规则命中 → 待办） | §2.11.2（新增） | App 已实现（`core/todo/`：`todo.dart` 值对象 + `todo_repository.dart` 幂等落库 + `features/todo/todo_page.dart` 页面；库 v29 `todos` 表，去重键 `ruleCode|eventKey`）：规则命中生成待办、可完成留痕；待办随备份导出并幂等恢复 | 规则命中生成待办、可完成并留痕；按事件去重 | 任一规则命中待办 +1；完成后留时间且不重复生成；同一事件重复触发不产生重复待办 | V13-36 | M | P1 | 已完成（2026-12-21，证据 `docs/audit-evidence/V13-37.md`；`flutter test` 604 项通过） |
| V13-38 | 统一时间轴呈现 | §2.4.1；§2.4.3（新增，已写入） | App 已实现（`core/timeline/`：九类枚举 + `kTimelineOrderBy` 排序 + `TimelineCursor`/`olderPage` 分页；`timeline_page.dart` 首屏近 12 个月、历史每页 10 条滚动续页）：九类统一渲染、排序权重、滚动 12 个月、增量追加 | 九类统一渲染 + 排序权重 + 滚动 12 个月 + 增量追加 | 九类均在时间轴出现；默认视图仅近 12 个月；滚动加载不重复不丢事件；排序与常量表一致（快照） | V13-23 | L | P0 | 已完成（2026-12-22，证据 `docs/audit-evidence/V13-38.md`；`flutter test` 606 项通过） |
| V13-39 | 活动度与量表呈现口径 | §2.6.1；§2.7.4 | App 已实现（`core/survey/survey_kit.dart` 文案与 `shortTitle` + `features/analysis/survey_page.dart` 折叠呈现；活动度页沿用 V13-12/V13-13）：SES-CD 值行「原文 / 数值 · 分段」、量表默认仅最近一次、SF-36 8 域趋势折叠、短名统一 | SES-CD 分段展示；Limberg 归入超声综合评估；SF-36/IBDQ 标签与禁令；4 量表默认折叠 | 仪表盘无「Limberg 好转/加重」；SES-CD 有分段或「分段缺失」；量表页默认仅显示已填最近一次；「SF-36 得分」0 命中 | V13-05、V13-06、V13-12、V13-13 | M | P1 | 已完成（2026-12-22，证据 `docs/audit-evidence/V13-39.md`；`flutter test` 609 项通过） |
| V13-40 | 预警与解读文案去建议化 | §2.7.3 L477–494；§1.5 | App 已实现（`core/ui/copy_policy.dart` 禁词表 + `advisoryHitsIn` 守卫 + 11 处文案改写；`test/boundary_copy_test.dart` 4 例全仓扫描）：全仓 UI 文案无建议动词、5 个解读页挂边界声明、提示语改「可向医生出示…」句式 | 改提示语（如「可就诊时向医生出示近期趋势」）；5 个解读页同步 | 全仓 UI 文案 grep 建议动词 0 命中（禁词表单测）；5 页均有边界声明；提示语为「可向医生出示…」句式 | V13-01 | S | P0 | 已完成（2026-12-22，证据 `docs/audit-evidence/V13-40.md`；`flutter test` 611 项通过） |
| V13-41 | 数据完整性自检（11 项） | §4.5（新增） | App 已实现（`core/diagnostics/data_integrity_check.dart` 11 项判定 + `core/db/local_db.dart` schemaVersion 常量 + `features/settings/data_check_page.dart` 数据体检页与设置页入口）：11 项按 PRD §4.5 逐条判定，通过/失败/无法判定三态，失败项给修复入口（升级库/补建表/跳对应页面），只读不改数据、无网络可运行 | 设置页自检：检查项/判定/修复动作 | 11 项均可运行并给出通过/失败/无法判定三态；失败项有修复入口；无网络可运行 | V13-36 | M | P2 | 已完成（2026-12-22，证据 `docs/audit-evidence/V13-41.md`；`flutter test` 624 项通过） |
| V13-42 | 备份与导出目录约定 | §4.1 L721；§4.2.7 | 已落文档与代码（`docs/backup-export-convention.md` + `core/export/export_naming.dart`）：三类产物命名固定（JSON 备份 `ibders_backup_<yyyy-MM-ddTHH-mm-ss>.json`、CSV 目录 `ibders_export_<时间戳>/` 含 5 个固定 csv、云端快照无文件名），归档按月 `IBDers备份/<yyyy-MM>/`；恢复契约 `format`/`schemaVersion=2`/17 顶层键 + Python 校验示例；明确不做 PDF/DOCX/zip、不自动备份 | 明确备份产物与目录命名（说明其对应 Skill 运行规范）；明确不做 PDF/DOCX | 文档含目录命名规则与示例；与不做清单一致（无 PDF/DOCX 承诺）；备份文件可被恢复脚本读取（恢复不在本期则标阻塞+解除条件） | V13-16 | S | P2 | 已完成（2026-12-22，证据 `docs/audit-evidence/V13-42.md`；`flutter test` 630 项通过） |

## 附 A · 与既有 T8 / T11 / T13 / T19 的关系（防重复排期）

| 既有任务 | 原范围 / 原验收 | v1.3 处理 | 对应 V13 | 冲突点与排期建议 |
|---|---|---|---|---|
| T8 | 趋势增强 + 「钙卫蛋白 200 阈值线」 | 阈值线改分层参考线（阴性/灰区/阳性）；200 不再单列；「缓解线」措辞删除 | V13-04（口径）；趋势叠加并到 V13-39 | **冲突**：T8 原验收含 200 单阈值线，须改验收；T8 不单独开工，拆为 V13-04 + V13-39 |
| T11 | 诱导/维持双频率、延迟顺延、实际日期 | 「延迟顺延」从目标改为设计边界：医嘱/预约优先、不自动改写；+56 天仅参考校验；实际日期只记录 | V13-20（模型）+ V13-35（服务端/界面） | **冲突**：T11 把「顺延」当待实现目标，须删；T11 并入 V13-20/35，不再单列 |
| T13 | 检查/手术服务端化（实体/API + 迁移；附件仅评估） | 检查服务端化提为批2 前置；检查解析在服务端实体之后 | V13-18（前置，批1）；V13-27（解析，批2） | 一致可合并：T13 = V13-18；T13 的手术部分**本清单未覆盖**，仍留 T13（见附 D-7） |
| T19 | 解析 Skill 夯实（check_fn 统一异常判定、multiline、accuracy 口径） | 拆入批1/批2 的 LabItem 语义与解析规则，不单列 | V13-10（值语义）、V13-11（accuracy）、V13-25/26（规则） | 合并，避免重复排期；T19 原验收需补「运算符值不做数值比较」「排除规则可配置」 |
| T9（补充） | 时间线增强 + 年/月缩放 + PDF 导出 | 时间轴部分并入统一时间轴；PDF 导出与不做清单冲突 | V13-38 | **冲突**：PDF 导出需 Lead 裁决（见附 D-2） |
| T10（补充） | 导出补全（就诊摘要/时间线/年报 PDF，DOCX 仅评估） | 与不做清单「PDF/DOCX 导出」冲突 | V13-42（只做目录约定） | **冲突**：需裁决是整体移出排期还是仅 v1.3 不新增 |
| T14（补充） | Flare 夯实（体温字段/发热条件） | 并入症状字段与录入 | V13-19、V13-28 | 建议合并关闭 T14，避免两套体温字段 |
| T16（补充） | 记录级去重合并、跨端同步 | 记录级去重键并入批1；跨端合并规则不变 | V13-17 | 部分重叠；跨端仍留 T16 |

## 附 B · DoD（完成定义）与验证要求

| 项 | 要求 | 判定方式 |
|---|---|---|
| 二次验证（代码类） | 按 README 规则：编译/静态检查零错误、无重复块与语法截断、新接口/上传/删除有归属校验、调用方签名一致、改动入口主路径跑通 | 命令输出留档；无法运行项写阻塞原因 |
| 二次验证（文档类） | 编译检查由「交叉核对」替代：中文版 ↔ 英文版 PRD 同节同口径、行号引用对 V1.2 基线复核、session-worklist 同步、README 能力表述同步 | 逐条勾选清单 + diff 审阅 |
| 数据迁移兼容 | local DB 版本号 +1；迁移脚本幂等；旧数据不静默覆盖（置空+标记+UI 提示，沿用 T1 裁决）；升级前快照、可回滚 | 幂等性脚本跑两次零变更；旧库样本升级后抽查不丢数据 |
| 服务端兼容 | 新实体/接口可空、可回退；迁移可重复执行；不动既有 version 冲突规则 | 迁移 dry-run + 回滚演练记录 |
| 证据留档 | 每项落 `docs/audit-evidence/<V13-ID>.md`（命令/输出/样本/人工核对结论） | 无证据不得标已完成 |
| 不伪造 | 缺凭据/真机/法务的项（推送真发、真机验收、法务审核、医学证据卷）标 `阻塞` 并写解除条件，不得用「已实现」代替 | 阻塞表与 session-worklist P8.4 对齐 |
| 状态回写 | 开工/完成/阻塞同步 session-worklist；只改面板视为未完成 | 收尾核对清单与实现一致 |

## 附 C · 不做清单（v1.3 不排期，不写入 PRD 承诺）

| 项 | 原因 | 与既有任务的关系 |
|---|---|---|
| AI 预测（活动度/复发预测） | 越界为医疗判断，违反「只记录不诊断」边界 | §5.2 只保留规则版预警，不升级 AI |
| 自动医疗建议（用药/复查/就医建议） | 合规红线；§1.5 明令禁止 | V13-01/V13-40 要去建议化，不再新增 |
| PDF / DOCX 导出 | 本期不做；避免把「导出」写成已实现 | **已裁决**（附 D-2）：v1.3 不新增；T9/T10 的 PDF 部分维持原任务、不扩围 |
| 手术示意图 / 影像附件 | 版权与合规成本高；T13「附件仅评估」 | 仅保留报告路径/索引（V13-18/27），不做图片附件 |
| 积分 / 荣誉 / 群组 | 非医疗目标，分散核心路径 | 与现有病友/社区规划不冲突，仅不做 |
| 4 量表全量常显 | 首屏噪声；量表默认折叠 | V13-39 实现折叠与最近一次展示 |
| 空壳 i18n 开关 | 开关存在但文案未译会误导 | T15 负责真翻译，本清单不新增空壳开关 |

## 附 D · 裁决结果（2026-11-02 Lead 已定）

| # | 事项 | 裁决 |
|---|---|---|
| D-1 | FCP 规则界值（原「CRP≥5 且 FCP≥200」与分层口径冲突） | **已定**：规则 2 不再写死 200；用「FCP 高于报告参考上限（默认 200，按报告）+ 分层提示（≤50 阴性 / 50–150 灰区 / >150 提示活动性炎症，AGA 场景）」；200 仅作本机报告示例。V13-04/V13-36 按此实现 |
| D-2 | 不做清单「PDF/DOCX 导出」与既有 T9/T10 冲突 | **已定**：v1.3 不新增 PDF/DOCX 导出（保持 §4.1「打印视图」口径）；T9/T10 的 PDF 部分维持既有任务、不扩围，等用户另行点名 |
| D-3 | V13 ID 在 session-worklist 的登记位置 | **已定**：新增 P8.5「PRD v1.3 对齐」段逐行登记 V13-01…43，验收引用本清单（已登记） |
| D-4 | 医学证据卷与 FCP 数值 | **已解决**：`v13-medical-evidence.md` 已生成；采用 ≤50 阴性 / 50–150 灰区 / >150 提示活动性炎症（AGA 2023 场景），并注明各实验室界值不同、200 为本机报告参考上限 |
| D-5 | 检查类报告原件「用完即删」与「留路径回溯」 | **已定**（已写入 PRD §2.1.5/§4.1）：默认留报告路径/索引；原件删除遵循用户授权；删原件不删清单/去重键/索引 |
| D-6 | 英文版 PRD 是否同步 v1.3 | **已定**：本轮按用户选择只交付中文 v1.3；英文翻译登记为 V13-43（P1），中文定稿后同步 |
| D-7 | T13 的「手术服务端化」是否纳入本清单 | **已定**：仍留 T13（手术部分）；本清单只覆盖检查（V13-18）；T13 拆为「检查=V13-18（并入）/ 手术=原 T13 待点名」 |

## 附 E · 矩阵条目 → V13 ID 映射（30 条 C 项 + 9 条 B 项全覆盖）

| 矩阵来源 | V13 ID | 矩阵来源 | V13 ID | 矩阵来源 | V13 ID |
|---|---|---|---|---|---|
| C-01 | V13-24 | C-11 | V13-12 | C-21 | V13-21 / V13-32 |
| C-02 | V13-09 | C-12 | V13-18 | C-22 | V13-21 / V13-34 |
| C-03 | V13-10 | C-13 | V13-15 / V13-27 | C-23 | V13-20 / V13-35 |
| C-04 | V13-25 | C-14 | V13-16 / V13-27 | C-24 | V13-36 |
| C-05 | V13-26 | C-15 | V13-17 / V13-27 | C-25 | V13-37 |
| C-06 | V13-07 | C-16 | V13-19 / V13-28 | C-26 | V13-23 / V13-38 |
| C-07 | V13-08 | C-17 | V13-22 / V13-29 | C-27 | V13-41 |
| C-08 | V13-11 | C-18 | V13-22 / V13-30 | C-28 | V13-42 |
| C-09 | V13-14 | C-19 | V13-21 / V13-31 | C-29 | V13-01 / V13-40 |
| C-10 | V13-27 | C-20 | V13-21 / V13-33 | C-30 | V13-02 / V13-03 |
| B1 | V13-04 | B4 | V13-13 / V13-39 | B7 | V13-21 / V13-31~34 |
| B2 | V13-12 | B5 | V13-05 / V13-39 | B8 | V13-20 / V13-35 |
| B3 | V13-12 / V13-39 | B6 | V13-06 / V13-39 | B9 | V13-08~11 |
| 用户补充 2026-11-02（注射偏差理由） | V13-20 / V13-44 | | | | |

> 覆盖自检：C-01…C-30 全部有归属；B1…B9 全部有归属；用户补充需求（注射偏差理由）有归属；无「矩阵有、清单无」条目。批0/1/2/3/4 任务数分别为 7/18/4/8/7，合计 44；P0/P1/P2 分别为 23/18/3；其中 V13-02/V13-03 已完成（PRD 文本），其余 42 项待办。
