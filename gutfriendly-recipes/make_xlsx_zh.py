# -*- coding: utf-8 -*-
"""生成中文 Excel 工作簿"""
import json, csv
from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Alignment
from openpyxl.utils import get_column_letter

OUT = "output"
data = json.load(open(f"{OUT}/recipes_zh.json", encoding="utf-8"))
recipes = data["recipes"]
labels = list(csv.DictReader(open(f"{OUT}/labels.csv", encoding="utf-8-sig")))
idx = json.load(open(f"{OUT}/label_index.json", encoding="utf-8"))

HEAD_FILL = PatternFill("solid", fgColor="1F4E79")
HEAD_FONT = Font(color="FFFFFF", bold=True, size=10)
CAT_FILLS = {"meal": "DDEBF7", "advanced": "FCE4D6", "exclusion": "E2EFDA",
             "course": "FFF2CC", "other": "F2F2F2", "dietary": "E4DFEC"}

wb = Workbook()

def style_header(ws, ncol, width_map=None):
    for c in range(1, ncol + 1):
        cell = ws.cell(row=1, column=c)
        cell.fill = HEAD_FILL; cell.font = HEAD_FONT
        cell.alignment = Alignment(vertical="center", wrap_text=True)
    ws.freeze_panes = "A2"
    ws.row_dimensions[1].height = 30
    if width_map:
        for col, w in width_map.items():
            ws.column_dimensions[col].width = w

def gt(r, g):
    return "、".join(idx[t]["label_zh"] or idx[t]["label_en"] for t in r["label_groups"].get(g, []))

# 1 食谱主表（中文）
ws = wb.active; ws.title = "食谱主表"
cols = ["食谱ID", "食谱名称（中）", "食谱名称（英）", "餐次", "菜品类型", "饮食模式", "排除成分",
        "特殊场景", "其他", "标签数", "全部标签", "时长(分)", "份数", "配料数", "步骤数",
        "来源", "浏览数", "图片链接", "备注", "食谱链接"]
ws.append(cols)
for r in recipes:
    ws.append([r["id"], r["name_zh"], r["name_en"], gt(r, "meal"), gt(r, "course"), gt(r, "dietary"),
               gt(r, "exclusion"), gt(r, "advanced"), gt(r, "other"), r["label_count"],
               "、".join(idx[t]["label_zh"] or idx[t]["label_en"] for t in r["label_ids"]),
               r["total_minutes"], r["servings"], len(r["ingredients"]), len(r["steps_en"]),
               r["source"], r["total_views"], r["image"], r["notes_zh"], r["url"]])
style_header(ws, len(cols), {"A": 13, "B": 34, "C": 38, "D": 12, "E": 14, "F": 28, "G": 44,
                             "H": 14, "I": 14, "J": 8, "K": 58, "L": 10, "M": 8, "N": 9,
                             "O": 9, "P": 12, "Q": 10, "R": 38, "S": 38, "T": 58})
for row in ws.iter_rows(min_row=2, max_row=ws.max_row):
    for cell in row:
        cell.font = Font(size=10)
        cell.alignment = Alignment(vertical="top", wrap_text=cell.column in (2, 3, 6, 7, 11, 18, 19, 20))
ws.auto_filter.ref = f"A1:T{ws.max_row}"

# 2 标签矩阵
ws2 = wb.create_sheet("标签矩阵")
tag_ids = [l["tag_id"] for l in labels]
ws2.append(["食谱ID", "食谱名称（中）"] + [l["label_zh"] or l["label_en"] for l in labels])
for r in recipes:
    s = set(r["label_ids"])
    ws2.append([r["id"], r["name_zh"]] + [1 if t in s else 0 for t in tag_ids])
style_header(ws2, len(tag_ids) + 2, {"A": 13, "B": 34})
for c in range(3, len(tag_ids) + 3):
    ws2.column_dimensions[get_column_letter(c)].width = 6
    ws2.cell(row=1, column=c).fill = HEAD_FILL
    ws2.cell(row=1, column=c).alignment = Alignment(text_rotation=90, vertical="bottom", horizontal="center")
ws2.row_dimensions[1].height = 130
for row in ws2.iter_rows(min_row=2, max_row=ws2.max_row, min_col=3, max_col=len(tag_ids) + 2):
    for cell in row:
        cell.alignment = Alignment(horizontal="center")
        if cell.value == 1:
            cell.fill = PatternFill("solid", fgColor="C6E0B4")
for row in ws2.iter_rows(min_row=2, max_row=ws2.max_row, min_col=1, max_col=2):
    for cell in row:
        cell.font = Font(size=10)

# 3 标签字典
ws3 = wb.create_sheet("标签字典")
c3 = ["分类(中)", "分类(英)", "分类ID", "标签(中)", "标签(英)", "标签ID", "食谱数", "站点筛选器显示", "排序"]
ws3.append(c3)
for l in labels:
    ws3.append([l["category_zh"], l["category_en"], l["category_id"], l["label_zh"], l["label_en"],
                l["tag_id"], int(l["recipe_count"]), "是" if l["in_site_filter"] == "True" else "否",
                int(l["sorting_order"]) if l["sorting_order"] not in ("None", "") else None])
    f = CAT_FILLS.get(l["category_id"])
    if f:
        ws3.cell(row=ws3.max_row, column=1).fill = PatternFill("solid", fgColor=f)
style_header(ws3, len(c3), {"A": 14, "B": 12, "C": 12, "D": 26, "E": 32, "F": 30, "G": 9, "H": 14, "I": 8})

# 4 标签反查
ws4 = wb.create_sheet("标签反查")
ws4.append(["标签ID", "标签(中)", "标签(英)", "分类", "食谱数", "食谱名称列表"])
for l in sorted(labels, key=lambda x: -int(x["recipe_count"])):
    names = [r["name_zh"] for r in recipes if l["tag_id"] in r["label_ids"]]
    ws4.append([l["tag_id"], l["label_zh"], l["label_en"], l["category_zh"], int(l["recipe_count"]), " ｜ ".join(names)])
style_header(ws4, 6, {"A": 30, "B": 26, "C": 32, "D": 14, "E": 9, "F": 90})
for row in ws4.iter_rows(min_row=2, max_row=ws4.max_row):
    for cell in row:
        cell.font = Font(size=10)
        cell.alignment = Alignment(vertical="top", wrap_text=cell.column == 6)

# 5 配料明细（中英对照）
ws5 = wb.create_sheet("配料明细")
ws5.append(["食谱ID", "食谱名称（中）", "序号", "数量", "单位", "克数", "配料（中）", "配料（英）"])
n = 0
for r in recipes:
    for i, ing in enumerate(r["ingredients"], 1):
        ws5.append([r["id"], r["name_zh"], i, ing["quantity"], ing["unit"], ing["grams"],
                    ing.get("text_zh"), ing["text"]]); n += 1
style_header(ws5, 8, {"A": 13, "B": 32, "C": 6, "D": 9, "E": 10, "F": 9, "G": 52, "H": 52})
for row in ws5.iter_rows(min_row=2, max_row=ws5.max_row):
    for cell in row:
        cell.font = Font(size=10)

# 6 步骤（中英对照）
ws6 = wb.create_sheet("步骤")
ws6.append(["食谱ID", "食谱名称（中）", "步骤序号", "步骤（中）", "步骤（英）"])
for r in recipes:
    for i, s in enumerate(r["steps_zh"], 1):
        ws6.append([r["id"], r["name_zh"], i, s, r["steps_en"][i - 1]])
style_header(ws6, 5, {"A": 13, "B": 32, "C": 9, "D": 70, "E": 70})
for row in ws6.iter_rows(min_row=2, max_row=ws6.max_row):
    for cell in row:
        cell.font = Font(size=10)
        cell.alignment = Alignment(vertical="top", wrap_text=cell.column in (4, 5))

# 7 营养
ws7 = wb.create_sheet("营养每份")
nut_names = []
for r in recipes:
    for k in r["nutrients_per_serving"]:
        if k not in nut_names:
            nut_names.append(k)
NUT_ZH = {"Energy": "能量", "Fat_MUFA": "单不饱和脂肪", "Fat_PUFA": "多不饱和脂肪",
          "Saturated Fat": "饱和脂肪", "Monounsaturated Fats": "单不饱和脂肪",
          "Polyunsaturated Fats": "多不饱和脂肪", "Sodium": "钠", "Calcium": "钙",
          "Fiber": "膳食纤维", "Protein": "蛋白质", "Carbohydrates": "碳水化合物",
          "Fat": "脂肪", "Cholesterol": "胆固醇", "Sugar": "糖", "Potassium": "钾",
          "Iron": "铁", "Vitamin A": "维生素A", "Vitamin C": "维生素C",
          "Sugars": "糖", "Trans Fat": "反式脂肪", "Cholesterol ": "胆固醇"}
units = {k: v["unit"] for r in recipes for k, v in r["nutrients_per_serving"].items()}
ws7.append(["食谱ID", "食谱名称（中）", "份数"] + [f"{NUT_ZH.get(k, k)}({units.get(k, '')})" for k in nut_names])
for r in recipes:
    ws7.append([r["id"], r["name_zh"], r["servings"]] +
               [r["nutrients_per_serving"].get(k, {}).get("value") for k in nut_names])
style_header(ws7, len(nut_names) + 3, {"A": 13, "B": 32, "C": 8})
for c in range(4, len(nut_names) + 4):
    ws7.column_dimensions[get_column_letter(c)].width = 13

wb.save(f"{OUT}/Gut_Friendly_Recipes_中文版.xlsx")
print("saved:", wb.sheetnames, "| ingredients:", n)
