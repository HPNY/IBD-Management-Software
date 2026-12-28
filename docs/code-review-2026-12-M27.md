# M-27 食谱字典库 · 代码评审报告（2026-12-28）

> 评审依据：[code-review-standard.md](../code-review-standard.md)（项目级标准）
> 变更定级：**C3 敏感**（新增 9 张内容表 + 迁移 `schemaVersion` 32→33）——作者定级准确，审查者复核后确认不应降级。
> 评审方式：① 独立审查者（子代理，不参与编写）② 作者 G1 自查
> 审查对象：M-27 全部新增/改动文件（数据层、图片缓存、纯逻辑、UI、构建工具、接线）

## 1. 结论

| 阶段 | 结论 |
|---|---|
| 审查初判 | **Request changes**（S1 × 1 + S2 × 11） |
| 修复后 | **S0 0 / S1 0 / S2 0**（11 条 S2 全部修复并各带回归测试）；剩余 2 条 S3 已评估并说明不改理由 |

最终门禁：`flutter test` **+1163 All tests passed**；`flutter analyze` 我的文件 **0 issue**（全仓 5 条均为既有 info）；`audit_bundle.py` exit 0；`audit_images.py` exit 0。

## 2. 意见与处置

### 2.1 S1（阻断）

| # | 位置 | 问题 | 处置 |
|---|---|---|---|
| 1 | `recipe_about_page._repair` | 丢弃 `repair()` 返回值，无条件提示「已重新导入」。内容包持续损坏时用户看到的是成功提示——「UI 显示成功但实际未生效」 | **已修**：按 `result.isReady` 分支，失败时提示 `修复未成功（错误码）：message`。新增 2 条回归测试（成功/失败），失败用例断言**不得**出现「已重新导入」 |

### 2.2 S2（严重）

| # | 位置 | 问题 | 处置 |
|---|---|---|---|
| 1 | `recipe_content_loader` 三个 `_insert*` | `batch.commit()` 的 Future 被丢弃（函数返回 void）。写失败变成 unhandled async error，而外层事务**照常提交**；叠加「事务内只校验 recipe 一张表」→「535 道菜但 0 标签」会被判 `ready`，UI 表现为筛选面板全空、每张卡都写「标签整理中」，无任何告警 | **已修**：三个函数改 `Future<void>` 并 `await`；事务内校验扩到 `recipe` / `label` / `label_category` / `nutrients_zh`（manifest 声明非 0 即逐一对账） |
| 2 | `recipe_content_loader` 幂等跳过判据 | 只看 `version` + `recipe` 行数（9 张表里只看 2 张）。与 #1 组合成**永久静默降级**：一旦某次只写进 recipe，此后每次启动都判「已就绪，跳过」，永不自愈、永不告警 | **已修**：新增 `_isContentComplete()` 四表对账，纳入跳过条件 |
| 3 | `recipe_page._load` 入口 | 无 `mounted` 守卫。`onRetry` 在 `await repair()` 之后调用它 → 页面被 pop 时 `setState() called after dispose()` | **已修**：入口加 `if (!mounted) return;` |
| 4 | `recipe_detail_page._load` 入口 | 同 #3 | **已修** |
| 5 | `recipe_page` 搜索性能 | `_visible` / `_matchLabels` 都是 getter，`itemBuilder` 每建一张卡就重跑全量搜索。审查者实测：单次 `searchRecipes` 10–14 ms（535 道），一帧建 10 张卡 = **100–140 ms/帧**（桌面），手机端必然掉帧 | **已修**：改为每次 build 只算一次（`_computeView()`），`itemBuilder` 只查表。新增真实 535 道规模测试（搜索「鸡」= 143 条） |
| 6 | 列表卡片冲突角标 | `RecipeQueryDoc.hasConflict` 只存 bool，把 `level` 丢了；卡片写死 `isAllergen: true`。实测 `is_lactose_free`（偏好型，36 道）被渲染成红色**过敏警示**——过度告警会训练用户忽略角标（需求 5.8 主流程第 5 条要求分两档） | **已修**：新增 `hasAllergenConflict`，卡片按真实 level 选色 |
| 7 | `audit_bundle.py --bundle-dir` | 只重定向 `BUNDLE_DIR`，而队列/残差仍写仓库交付路径。按契约 §9.3 做阴性对照会把临时副本的错误结果写进 `M27-补标队列.csv` / `M27-未译英文清单.csv` | **已修**：`--bundle-dir` 时输出跟随该目录；另加 `--out-dir` |
| 8 | `audit_bundle.py` 残差清单 | ① 正则只匹配小写 → 专名被截首字母（`Genesis`→`enesis`）；② context 取文本前 60 字而非命中处，人工复核搜不到词 | **已修**：正则改整词命中；context 取命中处 ±40 字；新增 `kind` 列（acronym / proper / lowercase）便于分诊 |
| 9 | `M27-内容包契约-v1.md` | 写「71 条」而实现是 18 条（同文件自相矛盾）；检查项写 10 项、实际 11 行 | **已修**：数字全部对齐实测（81 处 / 15 词 / 11 项检查），并补 `kind` 列说明 |
| 10 | `recipe_content_schema_test` | 名为「v32→v33」，但 setUp 只给 `version: 32` + `onCreate`，直接调 `ensureRecipeContentTables`——`LocalDb._onUpgrade` 的 `from < 33` 分支**一次都没跑过**，即真正会在用户设备上执行的入口零覆盖 | **已修**：照既有 10 个迁移测试的写法（v32 建库→关闭→v33 重开 + `onUpgrade`），首个用例不再手动建表 |
| 11 | `recipe_about_page` | M-27.8 整页**零测试**，导致 S1 #1 无人拦截 | **已修**：新增 `recipe_about_page_test.dart`（6 例：manifest 展示 / 缺失不崩 / 修复成功 / 修复失败 / 清理成功 / 部分失败） |

### 2.3 S3（建议）

| # | 位置 | 处置 |
|---|---|---|
| 1 | `recipe_detail_page` 营养单位取字典而非该食谱自己的值 | **已修**：`found.unit ?? item.unit`（库里有 per-recipe `nutrient.unit`，用错来源是潜在量纲错配） |
| 2 | 首页快捷入口硬编码「535 道」 | **已修**：改为「离线食谱 · 按标签查」，内容包升级后不再失真 |
| 3 | `recipe_content_repository_test` 断言无法区分「包版本」与「labels.json 版本」（两者同值） | **不改**：要真正区分需 re-import 夹具，成本高而收益低；登记备查 |
| 4 | `recipe_notes_html` 每轮 `substring` 复制剩余串（O(n·k)） | **不改**：备注实测最长 <2 KB，无实际风险 |

## 3. 审查者给出的 praise（值得保留的写法）

1. **图片缓存的文件名白名单**：文件名 = SHA-1 + 白名单扩展名，清理与 LRU 淘汰**只删**匹配该模式的文件——把「淘汰绝不误删文字数据」从调用方自觉变成结构性保证，且有路径穿越与「混入非图片文件不删」的专门测试。
2. **导入单事务 + 行数校验 + 删除顺序按外键拓扑**；`content_bundle` 用 `is_active` 保留历史而非删除，兼顾可追溯。
3. **离线用 `HttpOverrides` 一票否决**来证明「加载全程不联网」，把口头约定变成可失败断言；SHA-256 独立复算而不复用被测实现。
4. **冲突词表逐条列成可评审规则**（chestnut mushroom / water chestnut / peanut butter / butter beans / coconut milk / gluten-free bread），并配 `tamarind ≠ tamari` 反例。
5. **LRU 用稀疏假文件验证真实 150 MB 上限**，不必真分配内存；断言「只淘汰最久未用的那一张」而非模糊的「删到够为止」。

## 4. 专项清单结论（C3 强制 §5.1–§5.5、§5.8）

| 维度 | 结论 |
|---|---|
| §5.1 正确性与契约 | 通过（运行时类型校验、数值/空值失败分支、单位口径已修） |
| §5.2 数据完整性与持久化 | 通过（单事务、幂等、迁移只增不改、不进备份清单、无「删了再写」窗口期） |
| §5.3 授权与多租户 | 全部不适用（无 patientId/userId、无网络、仓储零写操作，已逐行确认） |
| §5.4 隐私与合规 | 通过（日志无 PHI、不打图片 URL；三处免责声明齐备且有测试；测试用真实内容包） |
| §5.5 客户端状态与生命周期 | 修复后通过（mounted 守卫、dispose、in-flight 保护齐备） |
| §5.8 配置、依赖与部署 | 通过（未新增依赖、未改 lock、无新增环境变量） |

## 5. 迁移可回滚性（审查者核实后改判）

审查者最初怀疑「无 down 脚本」应计 S2，核实仓库惯例后**改判为通过**：全库 33 个版本无一提供 down 脚本，惯例是「纯新增表 + 注释说明回滚方式」；本次 `ensureRecipeContentTables` 只做 `CREATE TABLE/INDEX IF NOT EXISTS`，无 ALTER / UPDATE / INSERT，不改任何既有表与既有数据。

回滚步骤（建议写入 PR 描述）：`DROP` 这 9 张表与 10 个索引 + `schemaVersion` 回 32。

## 6. BLOCKED（未验证，不声称通过）

| 项 | 原因 | 验证方式 |
|---|---|---|
| 真机首启 / 真实 SQLCipher 下 2.2 MB 导入的耗时与内存峰值 | 测试全跑在 `sqflite_common_ffi` **明文**临时库，与生产的加密库不是同一条路径 | 真机装包，`adb logcat` 给 `load()` 计时 |
| 真机冷启后立刻点「食谱字典」的时序 | 单飞有测试，但该时序未覆盖 | 真机冷启后立即进入，应看到「正在准备食谱字典」而非空列表 |
| `content_mode` 最终取值、无贝类 5 道 vs 需求「3 道」、`is_dairy_free` 记 `allergen` | 需法务/产品/临床确认 | 契约 §8 已登记为待确认项 |

## 7. 过程问题（待作者决定）

未提交工作区混了**至少 3 条任务线**：M-27 recipe（20 项）、POP/auth（19 项）、G1 engagement/quick-checkin（7 项）。违反约束 §1.2「一个任务一个分支 / 一个 PR / 一个 commit 集；禁止跨任务混合改动」。C3 变更尤其需要能独立回滚，建议拆提交。

## 8. 度量（标准 §9）

| 指标 | 值 |
|---|---|
| 意见总数 | S0 0 / S1 1 / S2 11 / S3 4 |
| 返工轮次 | 1 轮（独立审查 1 次 → 修复 → 复验通过） |
| 有效 diff 行数 | 约 5,900 行（含 9 张表迁移、内容包 JSON、测试）；超出 §9 的 400 行中位数，建议按任务线拆分提交 |
| 逃逸缺陷 | 待合并后统计 |
