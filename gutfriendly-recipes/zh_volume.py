# -*- coding: utf-8 -*-
import json, os, collections

recipes = json.load(open("output/recipes.json", encoding="utf-8"))["recipes"]
tot_name = sum(len(r["name"]) for r in recipes)
tot_ing  = sum(len(i["text"] or "") for r in recipes for i in r["ingredients"])
tot_step = sum(len(s) for r in recipes for s in r["steps"])
tot_note = sum(len(r["notes"] or "") for r in recipes)
n_ing = sum(len(r["ingredients"]) for r in recipes)
n_step = sum(len(r["steps"]) for r in recipes)
print(f"names  {len(recipes):>5} 条  {tot_name:>7} 字符")
print(f"配料   {n_ing:>5} 条  {tot_ing:>7} 字符")
print(f"步骤   {n_step:>5} 条  {tot_step:>7} 字符")
print(f"备注   {sum(1 for r in recipes if r['notes']):>5} 条  {tot_note:>7} 字符")
print(f"合计        {tot_name+tot_ing+tot_step+tot_note:>7} 字符")
print()
per = sorted(((len(r['name']) + sum(len(i['text'] or '') for i in r['ingredients']) + sum(len(s) for s in r['steps']) + len(r['notes'] or '')), r['name']) for r in recipes)
print("最长 5 道:", [(n, c) for c, n in per[-5:]])
print("最短 3 道:", [(n, c) for c, n in per[:3]])
print("平均:", sum(c for c, _ in per) // len(per))
