# -*- coding: utf-8 -*-
import json, csv, os, re
from openpyxl import load_workbook

CJK = re.compile(r"[\u4e00-\u9fff]")
d = json.load(open("output/recipes_zh.json", encoding="utf-8"))
R = d["recipes"]
print("食谱数:", len(R), "| 唯一ID:", len({r["id"] for r in R}))
chk = {
    "name_zh 全含中文": all(CJK.search(r["name_zh"]) for r in R),
    "name_en 保留": all(r["name_en"] for r in R),
    "steps_zh 长度匹配": all(len(r["steps_zh"]) == len(r["steps_en"]) for r in R),
    "ingredients text_zh 齐全": all(all(i.get("text_zh") for i in r["ingredients"]) for r in R),
    "url 保留": all(r["url"].startswith("https://") for r in R),
    "labels 保留": all("label_ids" in r for r in R),
}
for k, v in chk.items():
    print(("  OK   " if v else "  FAIL ") + k)
print()
print("双语配料条数:", sum(len(r["ingredients"]) for r in R))
print("双语步骤条数:", sum(len(r["steps_zh"]) for r in R))
print()
print("=== 样例（前 3 道）===")
for r in R[:3]:
    print(f"- {r['name_zh']}（{r['name_en']}）| {r['total_minutes']}分钟/{r['servings']}份")
    print(f"  配料: {r['ingredients'][0]['text_zh']}")
    print(f"  步骤: {r['steps_zh'][0][:60]}")
print()
wb = load_workbook("output/Gut_Friendly_Recipes_中文版.xlsx", read_only=True)
print("中文 Excel:")
for s in wb.sheetnames:
    ws = wb[s]; print(f"  {s:<10} {ws.max_row:>5} 行 × {ws.max_column:>2} 列")
wb.close()
print()
print("=== output 目录 ===")
for f in sorted(os.listdir("output")):
    print(f"{os.path.getsize('output/'+f)/1024:>8.1f} KB  {f}")
