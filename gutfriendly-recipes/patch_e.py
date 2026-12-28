# -*- coding: utf-8 -*-
P = "docs/recipe-library/M27-食谱库需求模块-v0.1.md"
doc = open(P, encoding="utf-8").read()
Q = chr(96)
def bt(s):
    return Q + s + Q
FIX = []
def rep(old, new, tag):
    FIX.append((old, new, tag))

# 拼音：与项目既有决定对齐（代码显式不做拼音）
rep("| name_pinyin | TEXT | 是 | 中文拼音（含首字母），支持拼音搜索与排序 | 新增（生成字段） |",
    "| name_pinyin | TEXT | **否** | 拼音与首字母，**默认不启用**：项目既有决定是不做拼音（避免分词假阳性），仅当产品明确要求时再生成 | 可选（待产品决策） |", "4.2.1-py")
rep("| recipe(name_zh) 全文 + recipe(name_pinyin) | 关键词与拼音首字母搜索 |",
    "| recipe(name_zh) 子串匹配 | 关键词搜索（沿用项目既有 " + bt("recordSearchHaystack") + " 口径，不做分词与拼音） |", "4.4-py")
rep("2. 顶部提供搜索框，支持中文名、英文名、拼音首字母、食材名匹配。",
    "2. 顶部提供搜索框，支持中文名、英文名、食材名**子串匹配**（不做分词与拼音，与项目既有检索口径一致）。", "5.3-py")
rep("- Given 搜索「黄油」，Then 结果包含配料含黄油的食谱，并标注匹配配料。",
    "- Given 搜索「黄油」，Then 结果包含配料含黄油的食谱，并标注匹配配料，且不出现「副作用」式分词假阳性。", "5.3-gwt-py")

# 入口冲突
rep("**页面与入口**：首页快捷入口 / 底部导航「食谱」Tab。",
    "**页面与入口**：入口方案待决策（见 C-06）。默认方案 B——放在「首页」快捷入口，二级页承载列表；"
    "方案 A（新增第六个底部 Tab）会改变既有五 Tab 信息架构，需单独评审。", "5.3-entry")

# 附录 B 补充
rep("| 875685173 | 步骤 | 220°F / 105°C 温度换算可疑 | 需核对 |",
    "| 875685173 | 步骤 | 220°F / 105°C 温度换算可疑 | 需核对 |\n"
    "| 油封鸭 | 总时长 | total_minutes = 3,070（约 51 小时） | 核对是否为 3070 分钟的记录错误 |\n"
    "| 草莓香蕉雪葩 | 总时长 | total_minutes = 1,440（24 小时） | 核对 |", "appB-time")
rep("| 6104808 | 步骤 | 含软连字符 U+00AD（断词） | 清洗 |",
    "| 6104808 | 步骤 | 含软连字符 U+00AD（断词） | 清洗 |\n"
    "| 全局（485 条） | 配料单位 | unit 为 null | 归为 unknown，保留克数 |\n"
    "| 全局（374 条） | 配料数量 | quantity = 0（「适量/少许」哨兵值） | 定义为「未计量」状态 |", "appB-null")

miss = []
for old, new, tag in FIX:
    n = doc.count(old)
    if n == 0:
        miss.append((tag, old[:50])); continue
    doc = doc.replace(old, new, 1)
print("命中:", len(FIX) - len(miss), "/", len(FIX))
for t, s in miss:
    print("  未命中[" + t + "]:", s)
open(P, "w", encoding="utf-8").write(doc)
