# -*- coding: utf-8 -*-
P = "docs/recipe-library/M27-食谱库需求模块-v0.1.md"
doc = open(P, encoding="utf-8").read()
Q = chr(96)
def bt(s):
    return Q + s + Q

FIX = []
def rep(old, new, tag=""):
    FIX.append((old, new, tag))

# 第5章标题
rep("# 第 5 章 功能点详细需求（P0）", "# 第 5 章 功能点详细需求", "ch5-title")
rep("> 每节固定八段：描述 / 前置条件 / 主流程 / 异常流 / 字段规则 / 状态 / 验收标准 / 页面与入口。",
    "> 本章覆盖全部 8 个 P0 功能点（M-27.1 / 2 / 4 / 5 / 6 / 7 / 13 / 16）。每节固定八段：描述 / 前置条件 / 主流程 / 异常流 / 字段规则 / 状态 / 验收标准 / 页面与入口。", "ch5-note")

# 3.1 抓取表述
rep("| 数据质量校验与补标队列（内部工具） | 抓取管道（一次性离线工作，不属于 App） |",
    "| 数据质量校验与补标队列（内部工具） | 抓取管道作为 App 运行时的组成部分（不属于 App 运行时，但属于 M-27.16 的内容维护流程） |", "3.1")

# 3.2 优先级
rep("| M-27.3 | 标签与配料一致性校验 | Q | P1 |", "| M-27.3 | 标签与配料一致性校验 | Q | **P0** |", "3.2-pri")
rep("| M-27.16 | 内容更新与版权署名 | Q | P0 |", "| M-27.16 | 内容更新与版权署名 | Q | **P1** |", "3.2-16")

# 3.3 里程碑
rep("| **M2 能用起来** | 加 M-27.2、M-27.5、M-27.7 |",
    "| **M2 能用起来** | 加 M-27.2、M-27.3、M-27.5、M-27.7 |", "3.3-m2")
rep("| **M5 内容维护** | 加 M-27.14、M-27.16 | 有可持续的内容更新与纠错机制 |",
    "| **M5 内容维护** | 加 M-27.14、M-27.16 | 有可持续的内容更新与纠错机制（M-27.16 为 P1，此阶段完成） |", "3.3-m5")

# 5.1 内容包内置
rep("5. 检测到远端有新内容包且用户已同意（默认仅 Wi-Fi）时，下载增量包并切换版本。",
    "5. 内容包**随 App 内置**（首次安装即有完整内容）；运行期只下载增量包，且需用户同意（默认仅 Wi-Fi）。", "5.1-bundle")
rep("| 图片下载失败 | 使用占位图 + 重试按钮；**不得因图片缺失影响文字与筛选** |",
    "| 图片下载失败 | 使用占位图 + 重试按钮；**不得因图片缺失影响文字与筛选** |\n| 图片下载成功但文件小于 1 KB | 删除该文件并重新下载，最多重试 2 次，仍失败则用占位图并记录 |", "5.1-1kb")
rep("- Given 设备完全断网，When 首次打开食谱页，Then 能看到全部 535 道食谱并可打开详情，无网络错误提示。",
    "- Given 新装机且从未联网，When 首次打开食谱页，Then 能看到全部 535 道食谱并可打开详情（内容包内置），无网络错误提示。", "5.1-gwt")

# 5.2 单位异常
rep("| 单位为字面量 " + bt("<unit>") + "（实采 756 条） | 归为 " + bt("unknown") + "，数量置空，不参与汇总 |",
    "| 单位为字面量 " + bt("<unit>") + "（实采 756 条，**全部带克数**） | unit_std=unknown，**保留 quantity 与 grams**，按克汇总并标注「单位为估算」 |", "5.2-unit")
rep("| 原文残缺（如「extra virgin olive」缺 oil） | 按可读部分匹配，置信度降一档 |",
    "| 单位为 null（实采 485 条） | unit_std=unknown，保留 grams（若有），按克汇总 | \n| 原文残缺（如「extra virgin olive」缺 oil） | 按可读部分匹配，置信度降一档 |", "5.2-null")
rep("| unit_std | 枚举 7 值，不允许为 null |",
    "| unit_std | 枚举 7 值（含 unknown），不允许为 null；unknown 是合法值而非缺失 |", "5.2-rule")

# 5.4 删除无互斥断言 + OR 验收
rep("| 选中互斥标签（如无乳制品 + 含乳制品类饮食） | 不允许：数据中无互斥对，但 UI 需在结果为空时提示可能冲突 |",
    "| 选中语义可能冲突的标签 | 不在本节处理；统一由 M-27.7 的冲突消解规则（硬约束优先、软约束让位）处理 |", "5.4-mutex")
rep("- Given 在筛选状态切换为全局 OR，Then 结果数不少于 AND 模式。",
    "- Given 在筛选状态切换为全局 OR，Then 结果集恰好等于「全部选中标签覆盖食谱的并集」，且该并集包含 AND 模式结果集。", "5.4-or")

# 5.5 份数边界与四舍五入顺序
rep("| 份数换算 | 新数量 = 原数量 × 目标份数 / 原始份数，四舍五入到一位小数 |",
    "| 份数换算 | 新数量 = 原数量 × 目标份数 / 原始份数，四舍五入到一位小数；原始份数可达 40，大份数菜谱需支持 0.1 步进 |\n| 判定顺序 | **先按原值判定是否显示「少许」（小于 0.1），再执行四舍五入**；示例：原值 0.05 显示「少许」，不显示 0.1 |", "5.5-round")
rep("| 营养缺失（如碳水仅 8 道有） | 该项不显示，而非显示 0 或「未知」 |",
    "| 营养缺失 | 覆盖率低于 90% 的营养素整行不展示（碳水 1.5% 不展示；反式脂肪 69% 也不展示）；有值者才展示 |", "5.5-nut")
rep("| 营养口径 | 全部按「每份」展示，标题必须写明 |",
    "| 营养口径 | 全部按「每份」展示，标题必须写明；无通用每日参考值的项（MCT / Solid Fats / Trans Fats）只显示绝对值，不显示百分比 |", "5.5-pct")

# 5.6 过敏原映射（补齐）
rep("| 过敏原 = 乳制品 | must_include: " + bt("is_dairy_free") + " 且 " + bt("is_lactose_free") + "（硬约束） |",
    "| 过敏原 = 乳制品 | must_include: " + bt("is_dairy_free") + " 且 " + bt("is_lactose_free") + "（硬约束） |\n| 过敏原 = 蛋 | must_include: " + bt("is_egg_free") + "（硬约束） |\n| 过敏原 = 大豆 | must_include: " + bt("is_soy_free") + "（硬约束） |\n| 过敏原 = 花生 | must_include: " + bt("is_peanut_free") + "（硬约束） |\n| 过敏原 = 坚果 | must_include: " + bt("is_tree_nut_free") + "（硬约束） |\n| 过敏原 = 芝麻 | must_include: " + bt("is_sesame_free") + "（硬约束） |\n| 过敏原 = 芥末 | must_include: " + bt("is_mustard_free") + "（硬约束） |\n| 过敏原 = 芹菜 | must_include: " + bt("is_celery_free") + "（硬约束） |\n| 过敏原 = 羽扇豆 | must_include: " + bt("is_lupine_free") + "（硬约束） |\n| 过敏原 = 鱼 | must_include: " + bt("is_fish_free") + "（硬约束） |\n| 过敏原 = 甲壳类 | must_include: " + bt("is_crustacean_free") + "（硬约束） |\n| 过敏原 = 贝类 | must_include: " + bt("is_shellfish_free") + "（硬约束） |\n| 饮食偏好 = 无猪肉 | must_include: " + bt("is_pork_free") + "（硬约束） |\n| 饮食偏好 = 无红肉 | must_include: " + bt("is_red_meat_free") + "（硬约束） |", "5.6-allergen")
rep("| 饮食模式 = 素食 | must_include: " + bt("is_meat_free") + " 且 " + bt("is_fish_free") + "（硬约束） |",
    "| 饮食模式 = 素食 | must_include: " + bt("is_meat_free") + "（硬约束）；**不得叠加 is_fish_free**，否则会误杀鱼素食谱 |\n| 饮食模式 = 鱼素 | must_include: " + bt("is_pescatarian") + "（硬约束） |\n| 饮食模式 = 纯素 | must_include: " + bt("is_vegan") + "（硬约束） |", "5.6-veg")
rep("| 饮食模式 = 低 FODMAP | must_include: " + bt("is_fodmap_free") + "（硬约束） |",
    "| 饮食模式 = 低 FODMAP | must_include: " + bt("is_fodmap_free") + "（硬约束，正向包含语义，非排除语义） |", "5.6-fodmap")

# 5.6 phase 语义
rep("| phase | 必填才能生效软约束；unknown 时不施加 |",
    "| phase | 取 flare / remission / unknown；**仅当 phase=flare 时施加发作期软约束**，unknown 与 remission 均不施加 |", "5.6-phase")
rep("| 档案未设置 | 不施加约束，展示引导条，不阻断浏览 |",
    "| 档案未设置 | 不施加任何约束，展示引导条，不阻断浏览 |", "5.6-empty")

# 5.6 验收（改用已核验案例）
rep("- Given 上述档案，When 打开一道含奶油奶酪的食谱，Then 该食谱不出现在结果中，且若从收藏进入会显示风险提示。",
    "- Given 上述档案，When 打开一道配料含奶油奶酪的食谱，Then 该食谱不出现在结果中；若从收藏进入，则显示「含你需避开的乳制品」风险提示（判定依据为 M-27.3 的配料通道）。", "5.6-gwt")

# 5.7 署名动态
rep("1. 食谱页顶部固定一行说明：「食谱由克罗恩病与结肠炎基金会提供，仅供饮食参考，不能替代医嘱。」",
    "1. 食谱页顶部固定一行说明：「食谱内容仅供参考，不能替代医嘱。」（**不在此处声称内容方**，内容方按来源动态展示，见下条）", "5.7-note")
rep("4. 每道食谱底部展示：来源（内容方）、提供方（赞助方）、更新时间、原文链接。",
    "4. 每道食谱底部按 " + bt("source") + " 动态展示：EDAMAM / MODULIFE / ASPEIN 等来源，提供方 Nestle 或 Foundation；附更新时间与原文链接。", "5.7-source")
rep("| 来源署名 | 每道食谱必须能追溯到内容方与提供方 |",
    "| 来源署名 | 每道食谱必须展示 " + bt("source") + " 与 " + bt("provider") + "；8 道 " + bt("source") + " 为空的食谱使用降级文案「来源待补充」并进入 M-27.14 队列 |", "5.7-fallback")

miss = []
for old, new, tag in FIX:
    n = doc.count(old)
    if n == 0:
        miss.append((tag, old[:45])); continue
    doc = doc.replace(old, new, 1)
print("命中:", len(FIX) - len(miss), "/", len(FIX))
for t, s in miss:
    print("  未命中[" + t + "]:", s)
open(P, "w", encoding="utf-8").write(doc)
