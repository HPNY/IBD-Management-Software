# -*- coding: utf-8 -*-
P = "docs/recipe-library/M27-食谱字典库需求模块-v3.0.md"
doc = open(P, encoding="utf-8").read()
Q = chr(96)
def bt(s): return Q + s + Q
FIX = []
def rep(o, n, t): FIX.append((o, n, t))

# 0.2 离线表述
rep("| **完全离线**可用（内容随 App 内置） | 在线服务（不依赖网络与账号） |",
    "| **文字完全离线**（内容随 App 内置）；图片首次联网后离线 | 在线服务（不依赖网络与账号） |", "0.2-offline")
rep("| 只读的**内容查阅工具** | 记录工具（不记录任何用户行为与饮食） |",
    "| 只读的**内容查阅工具** | 记录工具（不持久化任何用户数据） |", "0.2-record")

# 2.1 措辞
rep("| **次用户：照护者** | 找菜做、看做法 | 不看病程数据，只看做法与配料 |",
    "| **次用户：照护者** | 找菜做、看做法 | 只看做法与配料 |", "2.1-word")

# 1.3 矛盾行修正
rep("| 标签与配料可能矛盾 | 已核验 8 道：标「无贝类」但配料含虎虾/蟹/龙虾，标「无大豆」但含 tamari | 字典**不做安全承诺**，只做索引；但需在详情页如实展示配料 | M-27.6 如实展示 |",
    "| 标签与配料可能矛盾 | **已逐条核验 5 道**：标「无贝类」但含虎虾 / 蟹肉 / 龙虾尾（3 道）、标「无麸质」但配普通面包（1 道）、标「无坚果」但配核桃面包（1 道） | 排除标签是字典核心检索路径，**不做提示等于把未校验标签交给过敏用户** | **M-27.11（P0）一致性提示** |", "1.3-contra")
rep("| 乳糖与乳制品语义不同 | 394 道「无乳糖」中 36 道只标无乳糖却含黄油/帕玛森/酸奶 | 用户可能误以为「无乳糖=无乳制品」 | 标签需附白话说明 |",
    "| 乳糖与乳制品语义不同 | 394 道「无乳糖」中 36 道只标无乳糖却含黄油/帕玛森/酸奶 | 用户可能误以为「无乳糖=无乳制品」 | 标签白话说明（M-27.2）+ 一致性提示（M-27.11） |", "1.3-lactose")

# 1.3 时长阈值
rep("| 源数据错误 | 菜名截断、步骤写 2025 minutes、总时长 3,070/1,440 分钟 | 直接展示会误导 | 如实展示 + 附录 B 留档 |",
    "| 源数据错误 | 菜名截断、步骤写 2025 minutes、总时长异常 3,070 分钟（油封鸭） | 直接展示会误导 | 超 1 天显示「超过 1 天」+ 附录 B 留档 |", "1.3-time")

# 3.2 总表加 M-27.11
rep("| M-27.10 | 打印与分享 | U | P2 | 生成可打印食谱卡、分享链接 |",
    "| M-27.10 | 打印与分享 | U | P2 | 生成可打印食谱卡、分享链接 |\n| M-27.11 | 标签一致性提示 | U | **P0** | 对标签与配料明显冲突的食谱给出静态提示角标，不做个体化判断 |", "3.2-add")

# 3.3 M1 加 M-27.11 与体积
rep("| **M1 能查** | M-27.1、M-27.2、M-27.3、M-27.6、M-27.8 | 断网可浏览 535 道、点开看做法、来源可溯 |",
    "| **M1 能查** | M-27.1、M-27.2、M-27.3、M-27.6、M-27.8、M-27.11 | 断网可浏览 535 道、点开看做法、来源可溯、已知矛盾标签有提示、内容包不超过 4.5 MB |", "3.3-m1")

# 4.2.1 checksum 与 version
rep("| version | TEXT PK | 是 | 形如 " + bt("2026.12.28") + " |",
    "| version | TEXT PK | 是 | 形如 " + bt("2026.12.28.1") + "（日期 + 构建号），同日重发不冲突 |", "4.2.1-ver")
rep("| checksum | TEXT | 是 | SHA-256，覆盖 recipes / labels 两个文件 |",
    "| checksum | TEXT | 是 | SHA-256，覆盖 manifest **之外**的全部内容文件（recipes / labels）；manifest 自身由包级哈希与签名保护 |", "4.2.1-sum")

# 4.2.2 字段映射修正
rep("| notes_html | TEXT | 否 | 备注原文，含 HTML | " + bt("notes_en") + " |",
    "| notes_html | TEXT | 否 | 备注原文，含 HTML（约 119 道为富文本） | " + bt("notes_en") + " |", "4.2.2-note")
rep("| name_en | TEXT | 是 | 英文原名，用于对照与原文核验 | " + bt("name_en") + " |",
    "| name_en | TEXT | 是 | 英文原名，用于对照与原文核验 | " + bt("name_en") + "（源文件字段名 " + bt("name_en") + "，英文原始包中为 " + bt("name") + "） |", "4.2.2-name")

# 4.2.5 字段名与 nutrition
rep("| ingredient | recipe_id, seq, raw_en, raw_zh, quantity, unit_raw, grams | 原文照录；不做实体归一，仅供展示与子串搜索 |",
    "| ingredient | recipe_id, seq, raw_en, raw_zh, quantity, unit_raw, grams | 原文照录（源字段为 " + bt("text") + " / " + bt("text_zh") + "，落库改名 raw_en / raw_zh）；不做实体归一 |", "4.2.5-ing")
rep("| nutrient | recipe_id, nutrient_key, label_zh, value, unit, per | 全部为 " + bt("perServing") + " |",
    "| nutrient | recipe_id, nutrient_key, label_zh, value, unit, per | 全部为 " + bt("perServing") + "；源数据只有英文 key，**label_zh 由内容包的 " + bt("nutrients_zh.json") + " 提供**（27 项一次性翻译） |", "4.2.5-nut")

# 4.4 索引表述
rep("| recipe(name_zh) | 中文子串搜索 |\n| recipe(name_en) | 英文子串搜索 |\n| ingredient(raw_zh) / ingredient(raw_en) | 配料子串搜索 |",
    "| recipe(name_zh) / recipe(name_en) | 精确等值与排序；**子串搜索走全表扫描**（535 条规模可接受） |\n| ingredient(raw_zh) / ingredient(raw_en) | 配料子串搜索同样为全表扫描 |", "4.4-idx")

# 4.5 图片表述
rep("| 图片 | 不进包，按需缓存；上限 150 MB（全库实测外推约 95 MB） |",
    "| 图片 | 不进包，按需缓存；上限 150 MB（**估算**约 95 MB，抽样 8 张外推，待实测）。图片策略受 C-03 约束，未决策前 5.1 相关验收标为待定 |", "4.5-img")

miss = []
for o, n, t in FIX:
    if doc.count(o) == 0:
        miss.append((t, o[:45])); continue
    doc = doc.replace(o, n, 1)
print("命中:", len(FIX) - len(miss), "/", len(FIX))
for t, s in miss: print("  未命中[" + t + "]:", s)
open(P, "w", encoding="utf-8").write(doc)
