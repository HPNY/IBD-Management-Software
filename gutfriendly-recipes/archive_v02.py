# -*- coding: utf-8 -*-
import os, shutil
D = "docs/recipe-library/"
A = D + "archive-v0.2/"
os.makedirs(A, exist_ok=True)
moved = []
for f in os.listdir(D):
    if f.endswith("-v0.2.md") or f.endswith("-v0.2.csv") or f.endswith("-v0.2.xlsx"):
        shutil.move(D + f, A + f)
        moved.append(f)
print("归档:", moved)
print("当前目录:", sorted(os.listdir(D)))
print("归档目录:", sorted(os.listdir(A)))
