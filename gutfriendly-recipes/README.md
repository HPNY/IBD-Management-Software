# gutfriendly-recipes · 食谱内容管线

把 crohnscolitisfoundation.org 的 Gut-Friendly Recipes 抓下来、译成中文、清洗、
打包成 App 内置的内容包。**App 运行时不需要本目录**——内容包已提交在
`apps/mobile/assets/recipe/`（见 `docs/recipe-library/M27-内容包契约-v1.md`）。

## 入库 vs 不入库

| 内容 | 是否入库 | 说明 |
|---|---|---|
| `*.py` / `*.js` 脚本 | ✅ | 管线本身，便于复现 |
| `build_bundle.py` | ✅ | **M-27 内容包构建器**（唯一被 App 交付依赖的脚本） |
| `recipe_conflicts.py` | ✅ | M-27.11 标签一致性离线核对（词边界 + 人工词表） |
| `audit_bundle.py` | ✅ | 发版前审计（11 项检查，退出码可作门禁） |
| `audit_images.py` | ✅ | 需求 7.1 图片可缓存率抽样实测 |
| `output/` | ❌ | 派生数据（约 19 MB），由管线生成 |
| `raw/` | ❌ | 抓取原始响应（约 10 MB） |
| `zh/trans/`、`zh/batches/` | ❌ | 机器翻译的中间批次 |
| `node_modules/` | ❌ | 抓取用的 headless 依赖 |

> 排除派生数据后本目录约 0.9 MB。历史提交里若曾包含它们，可用 `git gc` 回收。

## 重新生成内容包

```bash
# 1) 抓取 + 翻译 + 清洗（一次性；需要网络与 headless 浏览器）
python gutfriendly-recipes/build.py

# 2) 构建内容包（写入 apps/mobile/assets/recipe/）
python gutfriendly-recipes/build_bundle.py

# 3) 发版前审计（11 项检查；退出码 0 = 可发版）
python gutfriendly-recipes/audit_bundle.py

# 4) 图片可缓存率抽样（需求 7.1；需要网络）
python gutfriendly-recipes/audit_images.py
```

只重新构建（不改内容）时，直接跑第 2 步即可；重复执行产出字节一致（幂等）。

## 授权模式

```bash
python gutfriendly-recipes/build_bundle.py --content-mode excerpt
```

`full`（默认，内置全文）/ `excerpt`（仅配料摘要 + 原文链接）。最终取值受 C-04 法务结论约束。

## 一次性脚本

目录里有约 40 个 `probe_*` / `inspect*` / `patch_*` / `verify*` / `spec_*` 脚本，
是当初抓取与撰写需求文档时的一次性排查/生成工具。它们**不参与构建**，保留仅为留痕；
新增代码不要依赖它们。
