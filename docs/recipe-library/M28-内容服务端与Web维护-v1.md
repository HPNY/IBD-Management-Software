# M-28 内容服务端与 Web 维护 · 设计契约 v1

> **状态**：设计定稿，实现中。本文是**接口冻结点**——服务端、Web 端、App 端三方据此并行。
> 上游：`M27-内容包契约-v1.md`（内容包格式）、`archive-v0.2/M27-食谱库需求模块-v0.2.md`（M-27.1 增量、M-27.16 内容更新、后台内容工具）。

## 1. 目标与边界

### 1.1 目标

把 M-27 从「发版即冻结的只读内容包」改为「**Web 后台维护的活内容 + App 同步展示**」：

1. Web 后台可完整维护食谱内容（CRUD + 标签字典 + 营养字典 + 导入导出）；
2. 支持**社区投稿 + 审核发布**：患者投稿 → 后台审核 → 发布新版本 → 所有患者 App 同步可见；
3. App 启动时同步后端最新发布版本到本地加密库，**断网仍可用**；
4. 内置的 535 道降级为**预备数据（seed）**：仅在「从未同步过任何发布版本」时作为兜底。

### 1.2 边界

- **不改变**内容包的 4 文件格式与 SHA-256 校验规则（见 `M27-内容包契约-v1.md` §2）——App 端 31KB 的校验/导入/自愈管线**原样复用**；
- **不改变** App 端 9 张内容表结构与检索层（`lib/core/recipe_query/`）；
- **不做**在线增量 diff（v0.2 曾设计新增/修改/删除三张增量表）——本期发布即全量快照，增量留待后续；
- **不做**图片托管：`image_url` 仍是外链，App 端 LRU 缓存策略不变。

## 2. 架构总览

```
Web 后台 (apps/web)
  ├─ 食谱内容管理：列表 / 编辑 / 新增 / 删除 / 标签字典 / 导入导出
  └─ 投稿审核：待审列表 → 通过（落为内容）/ 驳回
        │  REST (JWT + scope)
        ▼
服务端 (services/api)  modules/recipe-content
  ├─ 内容表：recipe_content_recipe / _label_category / _label / _nutrient_dict
  ├─ 投稿表：recipe_submission
  ├─ 发布快照：recipe_content_release（不可变，含 pack 三文件原文 + checksum）
  ├─ 管理端 API（鉴权）
  └─ App 读取 API（公开）：GET /recipe-content/pack/*
        │  下载 4 个文件
        ▼
App (apps/mobile)
  ├─ RecipePackSyncer：比版本 → 下载 → 校验 → 落到应用文档目录
  ├─ RecipeContentLoader(source: RecipeAssetSource.directory(下载目录))  ← 复用现有管线
  └─ 断网 / 从未同步 → 回退内置 assets/recipe（预备数据）
```

### 2.1 关键设计决策

| # | 决策 | 理由 |
|---|---|---|
| D1 | 一条食谱 = 一行，完整文档存 `payload jsonb` | App 消费的是整包，服务端不需要复杂查询；避免「结构化列 + JSON」双份真相导致漂移 |
| D2 | 发布 = **不可变快照**（三文件原文存 `text` 列） | 保证「校验和覆盖的字节」与「实际下发的字节」完全一致；回滚=指回旧 release |
| D3 | pack 文件用 `text` 而非 `jsonb` | `jsonb` 会重排键序与空白，导致 SHA-256 与服务端算出的不一致 |
| D4 | App 读取接口**公开**（`@Public()`） | 食谱内容不含用户数据；且 App 可能在登录前展示食谱 |
| D5 | 管理端写接口用独立 scope `content` | 与既有 `full` / `community` 并列，便于单独收回 |
| D6 | 版本号 `YYYY.MM.DD.N` | 与既有 `compareAppVersions` 点分数字比较兼容 |

## 3. 数据模型

### 3.1 `recipe_content_recipe`（食谱文档）

| 列 | 类型 | 说明 |
|---|---|---|
| `id` | uuid PK | 服务端主键 |
| `content_id` | varchar(64) UNIQUE NOT NULL | **内容包内的稳定 id**（如 `938169178`），App 侧 `recipe.id` 即此值 |
| `status` | varchar(16) NOT NULL DEFAULT 'draft' | `draft` / `published` / `archived` |
| `payload` | jsonb NOT NULL | 完整文档，结构与内容包 `recipes.json` 元素**同构** |
| `release_version` | varchar(32) | 最近一次包含它的发布版本 |
| `created_by` | uuid | 创建者（管理端用户或投稿人） |
| `submission_id` | uuid | 来源投稿（直接录入为 NULL） |
| `created_at` / `updated_at` | timestamptz | |

`payload` 顶层键（与 `recipes.json` 元素一致）：
`id` `name_zh` `name_en` `servings` `total_minutes` `image_url` `source_name` `source_url` `provider` `notes_zh` `notes_html` `ingredients[]` `steps[]` `nutrients{}` `conflict_flags[]` `label_ids[]`

> `label_ids` 在内置包里由 `recipe_label` 表表达；服务端为减少联表，直接内联在 payload 中，发布时再拆回 `recipe_label` 语义（App 端 loader 读的是 `recipes.json` + `labels.json`，`recipe_label` 由 loader 从 `label_ids` 生成——**保持内置包同构**）。

### 3.2 `recipe_content_label_category` / `recipe_content_label`

> **修订（2026-12-30）**：本节原把 `polarity`/`plain_zh`/`in_source_filter` 写在了分类上，**与实现不符**。以下为准确版本——这些字段都在**标签**上，分类只有 id/名称/排序/状态。

`recipe_content_label_category`（分类）：

| 列 | 类型 | 说明 |
|---|---|---|
| `id` | varchar(64) PK | 如 `meal`、`exclusion` |
| `nameZh` / `nameEn` | varchar(128) | 发布时映射为内容包的 `zh` / `en` |
| `seq` | int | 发布时映射为 `sort_order` |
| `status` | varchar(16) | `active` / `archived` |

`recipe_content_label`（标签）：

| 列 | 类型 | 说明 |
|---|---|---|
| `id` | varchar(64) PK | 发布时映射为内容包的 `tag_id` |
| `categoryId` | varchar(64) | 指向分类 id |
| `nameZh` / `nameEn` | varchar(128) | 映射为 `zh` / `en` |
| `polarity` | varchar(32) | `positive` / `exclusion`，**与内容包 `polarity` 同源** |
| `plainZh` | text | 白话说明，映射为 `explainer_zh`；**排除类必填**（需求 M-27.2） |
| `inSourceFilter` | boolean | 映射为 `in_source_filter` |
| `seq` | int | 映射为 `sort_order` |
| `status` | varchar(16) | `active` / `archived` |

> **注意与 `conflict_flags[].level` 区分**：`polarity` 是标签的正向/排除属性；`level` 是冲突提示的严重程度（`allergen` / `preference`）。两者是不同的轴。

### 3.3 `recipe_content_nutrient_dict`

`key` varchar(64) PK、`name_zh`、`unit`、`is_default` bool、`seq` int。

### 3.4 `recipe_content_release`（发布快照，不可变）

| 列 | 类型 | 说明 |
|---|---|---|
| `id` | uuid PK | |
| `version` | varchar(32) UNIQUE NOT NULL | `YYYY.MM.DD.N` |
| `recipes_json` | text NOT NULL | `recipes.json` **原文** |
| `labels_json` | text NOT NULL | `labels.json` 原文 |
| `nutrients_json` | text NOT NULL | `nutrients_zh.json` 原文 |
| `manifest_json` | text NOT NULL | `manifest.json` 原文 |
| `checksum` | varchar(64) NOT NULL | SHA-256(recipes+labels+nutrients 字节按序拼接) |
| `recipe_count` | int NOT NULL | |
| `min_app_version` | varchar(32) NOT NULL | |
| `note` | text | 发布说明 |
| `published_by` | uuid | |
| `published_at` | timestamptz | |

### 3.5 `recipe_submission`（社区投稿）

| 列 | 类型 | 说明 |
|---|---|---|
| `id` | uuid PK | |
| `app_user_id` | uuid NOT NULL | 投稿人 |
| `payload` | jsonb NOT NULL | 投稿的食谱文档（同 3.1 payload 结构） |
| `status` | varchar(16) NOT NULL DEFAULT 'pending' | `pending` / `approved` / `rejected` |
| `review_note` | text | 驳回理由 / 审核备注 |
| `reviewed_by` | uuid | |
| `reviewed_at` | timestamptz | |
| `target_recipe_id` | uuid | 审核通过后落成的内容行 |
| `created_at` / `updated_at` | timestamptz | |

## 4. API

### 4.1 鉴权

| 组 | 守卫 | 说明 |
|---|---|---|
| 管理端 | `RequireScope("full", "content")` | 写操作与投稿审核 |
| App 读取 | `@Public()` | 只读已发布快照 |
| 投稿 | `RequireScope("full", "community")` | 与 `skill-community` 同口径 |

### 4.2 管理端（前缀 `/recipe-content`）

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/recipes?status=&q=&page=&pageSize=` | 列表（`q` 匹配 `payload->>'name_zh'` / `->>'name_en'`） |
| GET | `/recipes/:id` | 详情 |
| POST | `/recipes` | 新增（服务端分配 `content_id`） |
| PUT | `/recipes/:id` | 更新 |
| DELETE | `/recipes/:id` | 删除（有 release 引用时改为 `archived`） |
| GET | `/labels` | 标签字典（含分类） |
| PUT | `/labels` | 整体替换标签字典（含分类，事务） |
| GET | `/nutrients` | 营养字典 |
| PUT | `/nutrients` | 整体替换营养字典（事务） |
| POST | `/releases` | 发布新版本（快照当前全部 `published` 食谱） |
| GET | `/releases` | 版本列表（不含 pack 正文） |
| GET | `/export` | 导出当前工作集为 JSON（recipes/labels/nutrients） |
| POST | `/import` | 导入 JSON（`mode=replace\|merge`，事务） |
| GET | `/submissions?status=&page=` | 投稿列表 |
| POST | `/submissions/:id/review` | 审核：`{action:"approve"\|"reject", note?, publish?}` |

### 4.3 App 读取（前缀 `/recipe-content/pack`，公开）

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/manifest` | 当前发布版本的 `manifest.json`（无发布版本 → 404 `no_release`） |
| GET | `/files/:name` | `name ∈ {recipes,labels,nutrients_zh}` → 对应 JSON 原文。**带不带 `.json` 都接受**（App 端实测是去掉扩展名再请求的，两种写法必须返回完全相同的字节） |

> App 侧同步协议：先取 `/manifest` 比 `version`；比本地新则依次下载三个文件，按 `checksum_covers` 顺序拼接字节算 SHA-256 与 `manifest.checksum` 比对，通过则落盘并切换 source。

## 5. 版本与校验

- 发布时 `version` = `YYYY.MM.DD.N`，同日多次发布 N 递增；
- `checksum` = SHA-256( `recipes_json` 字节 ++ `labels_json` 字节 ++ `nutrients_json` 字节 )；
- `manifest.checksum_covers` 固定为 `["recipes.json","labels.json","nutrients_zh.json"]`；
- `manifest.recipe_count` 必须等于 `recipes_json` 数组长度（App 端会校验，不符视为损坏）；
- `manifest.min_app_version` 默认取当前 App 版本下限，发布时可覆盖。
- `manifest.size_bytes` = 三份内容文件的总字节（**不含 manifest 自身**，避免「体积含 manifest、manifest 又含体积」的循环）。App 端关于页会读它；取不到就隐藏体积行，不编造数字。

## 6. App 端同步协议

1. App 启动，`RecipeLibrary.bootstrap()` 先用**内置资产**完成一次导入（保证离线可用，现状不变）；
2. 异步调 `GET /recipe-content/pack/manifest`；失败则静默（不打扰用户）；
3. 若 `manifest.version` 比本地已同步版本新，且满足 `min_app_version`，下载三文件到
   `<应用文档目录>/recipe_pack/<version>/`；
4. 校验 SHA-256 与 `recipe_count`；失败则删除该目录并重试一次，仍失败则放弃（保留旧内容）；
5. 成功后以 `RecipeAssetSource.directory(<该目录>)` 重建 `RecipeContentLoader` 并重新 `load()`；
6. 记录本地已同步版本；后续启动若版本未变则跳过下载（仍做一次 manifest 比对）。

## 7. 验收要点

- 发布快照的三文件原文与其 checksum 自洽（App 端校验必过）；
- 审核通过后发布，App 端能在下次启动同步到新食谱；
- 断网 / 服务端不可用时 App 仍可读到内容（内置种子或上次同步副本）；
- 管理端所有写操作需 `content` scope，缺失则 403；
- 投稿人只能看到自己的投稿，审核接口仅管理端可用。

## 8. 实现状态

### 8.1 服务端（已完成，2026-12-30）

| 文件 | 内容 |
|---|---|
| `services/api/src/database/entities/recipe-content.entity.ts` | 6 个实体 + `RecipePayload` 类型 |
| `services/api/src/database/migrations/1729100000000-AddRecipeContent.ts` | 6 张表 DDL（纯新增、无外键） |
| `services/api/src/modules/recipe-content/recipe-content.service.ts` | 内容 CRUD、字典、发布快照、导入导出、投稿审核、公开读取 |
| `.../recipe-content.admin.controller.ts` | 管理端 15 个端点（`RequireScope("full","content")`） |
| `.../recipe-content.pack.controller.ts` | App 读取 2 个端点（`@Public()`） |
| `.../recipe-submission.controller.ts` | 患者投稿 2 个端点（`community` scope） |
| `services/api/scripts/recipe-content-smoke.ts` | 9 组验收断言 |

验证：`pnpm --filter @ibd/api smoke:recipe-content` **9 项全过**；`tsc --noEmit` 通过；`pnpm lint` 0 error。
CI：`.github/workflows/ci.yml` 的 `api-smoke` job 新增 `Smoke recipe content (M-28)` 步骤。

### 8.2 实现过程中修正的契约偏差

1. **§3.2 标签字典字段位置写错**（已修）：`polarity` / `plainZh` / `inSourceFilter` 在**标签**上，不在分类上；分类只有 id / 名称 / 排序 / 状态。
2. **`polarity` 取值**：内容包里是 `positive` / `exclusion`，不是 `allergen` / `preference`。后者是 `conflict_flags[].level` 的取值——**两个不同的轴**，实现里已严格区分。
3. **`in_source_filter` 字段遗漏**（已补）：内容包 `labels.json` 有该布尔字段，实体与迁移已补。
4. **`ReviewInput.publish` 语义补全**：`publish: true` = 审核通过时内容行直接落 `published` 并**立刻打一个新版本**（返回里多一个 `release` 字段）；不传则只落 `draft`。
5. **`import` 的 body 必须含 `categories`**：`categories` 与 `labels` 同时存在才会替换标签字典。`GET /export` 的返回加上 `mode` 可直接 POST 回来。

### 8.3 服务端验证（2026-12-30，CI 全绿）

| 门禁 | 结果 |
|---|---|
| `smoke:recipe-content`（pg-mem） | **9 组全过** |
| `e2e-recipe-content.mjs`（**真 Postgres 16 + 真 HTTP**） | **12 组全过**（CI `CI-fullstack-e2e`） |
| `CI` 8 个 job | 全绿 |
| `tsc --noEmit` / `pnpm lint` / 格式门禁 | 通过 / 0 error / exit 0 |

e2e 里最关键的一条：**从 HTTP 响应拿到的原始字节**按 `checksum_covers` 顺序拼接算 SHA-256，等于 `manifest.checksum`——这正是 App 端会做的校验。

### 8.4 实现过程中修掉的、会导致线上故障的缺陷

1. **迁移列名与实体不一致**（CI 真 Postgres 抓到）：迁移写 `content_id`/`release_version`/`created_by`/`submission_id`，而 TypeORM 默认命名策略不按 snake_case 转换，实体期望 `contentId`/`releaseVersion`/`createdBy`/`submissionId` → 真 PG 上任何查询都报 `column ... does not exist`。
   **为什么测试没抓到**：pg-mem 冒烟用 `synchronize:true`（从实体建表），列名天然一致；迁移只验了「表建出来没有」，没验列名。已补「迁移列必须与实体元数据逐字一致」的检查，并做了阴性对照（改回 snake_case 立刻红）。
2. **`/files/:name` 路径写法不一致**：App 端按契约用 `recipes`（无扩展名），服务端只认 `recipes.json` → App 同步必然 404。已改为两种都接受，并断言两者返回完全相同的字节。
3. **`content_mode` 未校验**：App 端只接受 `full`/`excerpt`，传别的值会让**整个发布版本被拒收**。已在发布时提前拦成 400。

### 8.5 尚未验证（如实标注）

- **Web / App 未与真实服务端联调**：两端按本契约实现，Web 端用 mock wire 形状做过浏览器冒烟，App 端用本地 `HttpServer` 验过路径与字节；但「Web 页面 ↔ 真服务端」与「App ↔ 真服务端」的端到端未跑通。
- **未做鉴权的端到端验证**：`content` scope 的签发路径未实测（当前依赖既有 `full` scope 的登录）。
- **App 端未做真机/模拟器验证**：`flutter test` 跑在 `sqflite_common_ffi` 明文库上，真实 SQLCipher、真实 `getApplicationDocumentsDirectory()`、真实启动耗时未覆盖。
- **「默认仅 Wi-Fi」未实现**：项目无 `connectivity_plus`，无法判定网络类型；文案改为「请留意移动网络流量」，二次确认保留。要严格满足需求需新增依赖。