# -*- coding: utf-8 -*-
import os, shutil
os.makedirs("docs/recipe-library", exist_ok=True)
src = "gutfriendly-recipes/docs/recipe-library"
moved = []
if os.path.isdir(src):
    for f in os.listdir(src):
        if f.endswith(".tmp"):
            shutil.move(os.path.join(src, f), os.path.join("docs/recipe-library", f))
            moved.append(f)
print("moved:", moved)
print("docs/recipe-library:", sorted(os.listdir("docs/recipe-library")))
