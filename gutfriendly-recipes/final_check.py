# -*- coding: utf-8 -*-
from openpyxl import load_workbook
wb = load_workbook("output/Gut_Friendly_Recipes.xlsx", read_only=True)
print("sheets:", wb.sheetnames)
for s in wb.sheetnames:
    ws = wb[s]
    print(f"  {s:<12} rows={ws.max_row:>6} cols={ws.max_column:>3}")
wb.close()
import os
print()
for f in sorted(os.listdir("output")):
    print(f"{os.path.getsize('output/'+f)/1024:>9.1f} KB  {f}")
