# 备份与导出目录约定（V13-42）

> 对应 PRD v1.3 §4.1「备份范围」与 §4.2.7「端间数据同步」；本文是 App 侧唯一命名来源，
> 代码常量在 `apps/mobile/lib/core/export/export_naming.dart`（`ExportNaming`），本文与代码同改。
> 该约定同时说明它对应 Skill 运行规范 S1.4.1「备份规范」——Skill 侧要求「全部 md 到按日期目录」，
> App 侧落地为「时间戳文件名 + 用户归档按月目录」。

## 1. 产物清单

| 产物 | 生成入口 | 形态 | 是否含密文 |
|---|---|---|---|
| JSON 备份 | 设置 →「导出本地备份 JSON（明文）」 | 单个 `.json` 文件，17 类记录 + `localSkillCount` | 否（明文，分享前需自行保管） |
| CSV 多表导出 | 分析 →「数据导出」→「导出 CSV 并分享」 | 目录 + 5 个 `.csv`（检验/用药/症状/排便/量表） | 否（明文） |
| 云端密文快照 | 设置 →「上传加密快照」 | 服务端 `sync_snapshots` 一行（cipher/nonce/mac/kdfSalt/version） | 是（口令派生密钥，服务端不可解） |

## 2. 命名规则

所有时间戳均为**本机本地时间**，格式 `yyyy-MM-ddTHH-mm-ss`（冒号替换为连字符，避免 Windows/云盘非法字符）。

| 产物 | 规则 | 示例（2026-12-22 09:05:03） |
|---|---|---|
| JSON 备份文件 | `ibders_backup_<时间戳>.json` | `ibders_backup_2026-12-22T09-05-03.json` |
| CSV 导出目录 | `ibders_export_<时间戳>/` | `ibders_export_2026-12-22T09-05-03/` |
| 目录内 CSV | 固定 5 个：`labs.csv`、`medications.csv`、`symptoms.csv`、`bathroom.csv`、`surveys.csv` | 同上 |
| 用户归档目录 | `IBDers备份/<yyyy-MM>/`（按月） | `IBDers备份/2026-12/` |
| 云端快照 | 无文件名（服务端按 `(appUserId, dataType)` 唯一，`dataType='full'`） | — |

约定要点：

1. **不写死日期目录**：文件名自带时间戳，用户归档时才按月分目录；App 不自行创建 `IBDers备份/`（沙箱内无意义），由用户保存时选择。
2. **同秒重复导出覆盖同名文件**：时间戳精确到秒，同一秒内重复导出会覆盖，属预期行为（内容为同一时刻快照）。
3. **不使用空格与中文**：前缀全小写 + 下划线，便于脚本 `glob('ibders_backup_*.json')` 批处理。
4. **扩展名只有一种**：备份 `.json`、导出目录内 `.csv`，不生成压缩包。

## 3. 恢复可读性契约

任何恢复脚本只要满足以下三条即可读取 App 写出的备份：

1. `format` ∈ {`ibders.backup.v2`, `ibders.backup.v1`}；其他值一律拒绝（`unsupported backup format`）。
2. `schemaVersion` 为整数，当前为 `2`；脚本应按「只读已知键、忽略未知键」处理，保证向前兼容。
3. 顶层键见下表；**元字段**（`format`/`schemaVersion`/`exportedAt`/`appUserId`）不算记录表。

| 顶层键 | 内容 |
|---|---|
| `labs` / `medications` / `adverseEvents` / `injections` / `medicationCheckins` / `symptoms` / `bathroom` / `surveys` / `exams` / `surgeries` / `foodLogs` / `drugReviews` | 业务记录（数组） |
| `parseReviewQueue` / `processedPdfLog` / `medicationChanges` / `todos` | V13-15/16/30/37 新增档案（数组） |
| `localSkillCount` | 整数，仅统计口径，不参与恢复 |

App 自身恢复行为（`BackupService.importFromJsonString`）：按主键幂等，已存在记录跳过；
检验按 `labs`+`lab_items` 父子顺序写入；症状按日期、打卡按唯一键去重；重复恢复不翻倍。

### 最小恢复脚本示例（Python 3，只读校验）

```python
import json, sys

KNOWN = {'labs','medications','adverseEvents','injections','medicationCheckins','symptoms',
         'bathroom','surveys','exams','parseReviewQueue','processedPdfLog','medicationChanges',
         'todos','surgeries','foodLogs','drugReviews','localSkillCount'}

data = json.load(open(sys.argv[1], encoding='utf-8'))
assert data['format'] in ('ibders.backup.v2', 'ibders.backup.v1'), data['format']
missing = [k for k in KNOWN if k not in data]
print('schemaVersion =', data.get('schemaVersion'), '| missing keys =', missing or 'none')
print('rows =', {k: len(data[k]) for k in KNOWN if isinstance(data.get(k), list)})
```

## 4. 明确不做（与 PRD 附 C「不做清单」一致）

- **不生成 PDF**：年报/摘要的「打印视图」由用户在系统打印对话框自行另存为 PDF，App 不产出 PDF 文件。
- **不生成 DOCX**：任何导出路径都不写 `.docx`。
- **不生成压缩包**：CSV 多表以目录 + 多文件分享，不打 zip。
- **不做自动备份**：导出与上传都是手动触发；无定时任务、无后台静默上传。
- **不做云端明文**：云端只存 AES-GCM 密文，服务端不持有口令。

## 5. 已知边界

1. 时间戳是本地时间且不带时区偏移；跨时区换机时以文件内 `exportedAt`（ISO-8601 带偏移）为准。
2. 导出目录位于应用沙箱 `getApplicationDocumentsDirectory()`，分享后由用户选择落盘位置；App 不保证长期留存。
3. CSV 目录内没有索引/清单文件，表结构以各 CSV 首行表头为准。
4. 云端快照没有用户可见文件名，删除走「删除云端副本」，无归档概念。
5. 备份是**明文**：离开加密库后靠用户保管，App 只在 UI 上给出风险提示（`settings_page.dart:1024`）。