# closeout 收口证据（V13-01 … V13-44）

- 日期：2026-12-22
- 范围：证据索引、双清单逐项核对、门禁复跑

## 一、证据索引

- 新增 `docs/audit-evidence/README.md`：44 项逐行列出「工作项 / 交付日期 / 证据文件」，并附 7 份非编号证据（P0 验收、差异矩阵、医学口径、代码证据、P8.x 各任务）。
- 补齐缺失证据：`V13-02.md`、`V13-03.md`（纯文档项，原为口头完成，本轮补 PRD 行号级验证）。
- 补齐引用：`docs/PRD-v1.3-工作清单.md` 中 V13-01/02/03/04/05/06/43 六项状态列补证据文件名与日期；`docs/session-worklist.md` 中 V13-02/03/43 行同步。

## 二、双清单核对

| 检查 | 结果 |
|---|---|
| 工作清单 V13 行数 | 44 行（:1 起表头，行序与编号一致） |
| 状态列全部为「已完成」 | ✅ 44/44（无「待办/进行中/阻塞」残留） |
| 状态列含证据文件名 | ✅ 44/44（V13-01…44 全部指向 `docs/audit-evidence/V13-XX.md`） |
| `docs/session-worklist.md` V13 行 | 44 行，状态与工作清单一致；V13-43 原为「待办」，本轮改为已完成 |
| 证据文件存在 | ✅ `docs/audit-evidence/V13-01.md` … `V13-44.md` 共 44 个，无缺号 |
| 中英 PRD 版本说明 | 两版页脚「英文版」说明由「另行翻译」改为「已翻译（V13-43）」 |

## 三、门禁复跑

| 门禁 | 命令 | 结果 |
|---|---|---|
| 静态分析 | `flutter analyze`（apps/mobile） | 2 条存量 info：`lib/features/analysis/food_stool_page.dart:306`、`lib/features/analysis/geo_community_page.dart:116`；无 error/warning |
| App 全量测试 | `flutter test`（apps/mobile） | **633 项全通过**（01:51） |
| 检查服务端冒烟 | `pnpm --filter @ibd/api smoke:exams` | `ok: true`（4 条断言，`duplicateOnRetry: true`） |
| 注射服务端冒烟 | `pnpm --filter @ibd/api smoke:injections` | `ok: true`（scheduled 15、defaultShifted 0、confirmedShifted 12、appointmentDeviationDays 2） |

## 四、结论与遗留

- V13-01…V13-44 全部完成，双清单状态一致，证据齐备，门禁全绿。
- 清单外遗留（不属 V13 范围，保持原状）：Phase 1 设计文档 D1–D4、P8.2 的 T8–T21、P1 真机 T2.x（缺 Firebase 凭据，BLOCKED）、T8.5/T8.6/T8.7、R0.8/R0.13/SWIPER-R1、main 分支保护未开。
