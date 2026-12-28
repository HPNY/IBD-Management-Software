# -*- coding: utf-8 -*-
import io, sys
P = "docs/recipe-library/M27-食谱库需求模块-v0.1.md"
doc = open(P, encoding="utf-8").read()
Q = chr(96)
def bt(s):
    return Q + s + Q

FIX = []
def rep(old, new):
    FIX.append((old, new))

# --- 1.1 份数 ---
rep("| 份数 | 1 至 12 份，均为整数 | 4 份最多（268 道） |",
    "| 份数 | 1 至 **40** 份，均为整数 | 4 份最多（268 道）；**18 道超过 12 份**（最高 40 份） |")
# --- 1.1 署名 ---
rep("| 含来源署名 | 527（98.5%） | 主要来源 EDAMAM，提供方 Nestle Health Science |",
    "| 含来源署名 | 527（98.5%） | source：EDAMAM 430 / MODULIFE 87 / ASPEIN 10 / 空 8；provider：Nestle 527、Foundation 8 |")
rep("| 含图片 | 535（100%） | 全部为 CloudFront 外链 |",
    "| 含图片 | 535（100%） | 全部为 CloudFront 外链；**8 道无来源署名**（provider 为 Foundation） |")
# --- 1.3 补 Trans Fats ---
rep("| 528 至 534 | 总脂肪、钠、饱和脂肪、钾、固体脂肪、钙、铁、MCT |",
    "| 527 至 534 | 总脂肪、钠、饱和脂肪、钾、固体脂肪、钙、铁、MCT |\n| **369** | **反式脂肪（Trans Fats）** |")
# --- 1.4 单位行 ---
rep("| **单位混乱**：50 种单位写法 | tablespoon / gram / cup / clove / pinch / handful 混用；756 条配料的单位值竟是字面量 " + bt("<unit>") + " | 无法汇总、无法生成采购清单、无法算总量 | M-27.2 |",
    "| **单位混乱**：50 种单位写法 | tablespoon / gram / cup / clove / pinch / handful 混用；756 条单位值为字面量 " + bt("<unit>") + "，另有 485 条单位为 null | 无法按标准单位汇总；但 756 条 " + bt("<unit>") + " **全部带克数**，可按克汇总 | M-27.2 |")
# --- 1.5 采购清单 ---
rep("| 生成采购清单（3,945/4,056 有克数） | 换算成「几个人吃几顿」的自动分量（份数语义不一致） |",
    "| 生成采购清单（4,056 条中 3,945 条有克数；扣掉 756 条单位异常后约 3,300 条可按标准单位汇总） | 换算成「几个人吃几顿」的自动分量（份数语义不一致） |")
# --- 4.2.1 servings ---
rep("| servings | REAL | 是 | 基准份数，1 至 12 | " + bt("servings") + " |",
    "| servings | REAL | 是 | 基准份数，实采范围 1 至 40 | " + bt("servings") + " |")
# --- 4.3 unit_std ---
rep("| unit_std | g / ml / pcs / tbsp / tsp / pinch / unknown | 所有单位必须归一到这 7 类之一 |",
    "| unit_std | g / ml / pcs / tbsp / tsp / pinch / unknown | 7 个枚举值之一；**unknown 是合法枚举，不是 null**（对应 756 条单位异常与 485 条无单位） |")

miss = []
for old, new in FIX:
    n = doc.count(old)
    if n == 0:
        miss.append(old[:50]); continue
    doc = doc.replace(old, new, 1)
print("命中:", len(FIX) - len(miss), "/", len(FIX))
for m in miss:
    print("  未命中:", m)
open(P, "w", encoding="utf-8").write(doc)
