# M-27.1 食谱图片缓存（A4）

> 需求来源：`docs/recipe-library/M27-食谱字典库需求模块-v3.1.md` §5.1（M-27.1，异常流表里关于图片的 4 行、字段规则「缓存上限 150 MB」）、§4.5（内容包图片策略）、§8 C-03（文字内置、图片按需缓存）。
> 约束来源：`docs/engineering-constraints.md`。

## 1. 它解决什么

535 道食谱的**文字随 App 内置**，**图片不进包**（C-03）。图片按需联网下载并落盘缓存；
断网时回落占位图 + 名称。图片链路的任何失败都**不得阻塞文字、筛选与搜索**。

## 2. 文件

| 文件 | 作用 |
|---|---|
| `recipe_image_cache.dart` | 主组件 `RecipeImageCache`：命中 / 下载 / 落盘 / 重试 / LRU 上限 / 清理；含结果类型与常量 |
| `recipe_image_fetcher.dart` | 网络 seam `RecipeImageFetcher` + 生产实现 `HttpRecipeImageFetcher`（`package:http`） |
| `recipe_image_file_system.dart` | 文件系统 seam `RecipeImageFileSystem` + 生产实现 `IoRecipeImageFileSystem`（`dart:io`） |
| `recipe_image_cache_factory.dart` | 生产入口 `createRecipeImageCache()`：解析应用缓存目录并组装真实依赖 |

## 3. 对外接口

```dart
// 生产入口（应用缓存目录/recipe_images）
Future<RecipeImageCache> createRecipeImageCache({
  RecipeImageFileSystem? fileSystem,
  RecipeImageFetcher? fetcher,
  DateTime Function()? now,
  String? cacheRootDir,
});

class RecipeImageCache {
  RecipeImageCache({
    required String cacheDir,
    required RecipeImageFileSystem fileSystem,
    required RecipeImageFetcher fetcher,
    DateTime Function()? now,                        // 时钟注入
    int maxCacheBytes = kRecipeImageCacheMaxBytes,    // 150 MB
    int minImageBytes = kRecipeImageMinBytes,         // 1 KB
    int maxDownloadAttempts = kRecipeImageMaxDownloadAttempts, // 2
    void Function(String message)? log,
  });

  /// 取一张食谱图片的本地文件；失败一律降级，**从不抛异常**。
  Future<RecipeImageResult> ensure(String? imageUrl);

  /// 当前占用（设置页展示）。
  Future<RecipeImageCacheStats> stats();

  /// 清理图片缓存：只删本模块派生的图片文件。
  Future<RecipeImageClearResult> clearCache();
}

// 纯函数：URL → 稳定文件名（同一 URL 永远同名同图）
String recipeImageFileName(String imageUrl);
String recipeImageExtension(String imageUrl);
bool isRecipeImageCacheFileName(String name);
```

`RecipeImageResult` 的判定字段：

| 字段 | 含义 |
|---|---|
| `status` | `ready`（有本地文件）/ `placeholder`（显示占位图 + 名称）/ `storageFull`（提示清理图片缓存） |
| `filePath` | 本地文件绝对路径，仅 `ready` 时非空 |
| `fromCache` | true = 命中本地，本次没有联网 |
| `failure` | `noUrl` / `offline` / `httpError` / `invalidUrl` / `tooSmall` / `tooLarge` / `writeFailed` / `storageFull` / `unexpected` |
| `attempts` | 本次实际发起的下载次数（断言重试上限用） |
| `needsCacheCleanup` | `status == storageFull` 的便捷判定，UI 据此提示清理 |

调用方只需要 `if (result.isReady) 用 result.filePath else 显示占位图 + 名称`；
占位图与名称由调用方（列表 / 详情页）自备，本组件不碰 UI。

## 4. 关键规则怎么实现的

### 4.1 文件名：由 URL 稳定派生

`SHA1(image_url.trim())` 的 40 位小写十六进制 + 小写扩展名（`.JPG` → `jpg`，认不出回落 `jpg`）。

- 与 URL 一一对应 → 同名同图，重复查看必然命中同一文件；
- 不含路径分隔符、不含 `..` → 天然免疫路径穿越与非法字符（有测试）；
- 与平台无关 → 同一份缓存索引在任何设备上语义一致。

### 4.2 「最近使用」= 文件修改时间，命中即刷新

LRU 的「最近使用时间」就是缓存文件的 `modifiedAt`：

1. 每次成功落盘时写入注入时钟的当前时刻；
2. **每次本地命中都 `touch(path, now)`** —— 命中即视为最近使用；
3. 淘汰时按 `modifiedAt` 升序（最久未用的在前）；时间相同按文件名排序，保证结果可复现。

用文件时间而不是额外的索引文件：没有第二份状态需要与磁盘对齐，不会被写坏。

### 4.3 小于 1 KB：删除重下，最多 2 次

两条路径，同一套上限：

- **落盘文件**小于 1 KB（历史残留 / 被截断）→ 先删掉，再走下载；
- **下载内容**小于 1 KB → 不写盘，计入一次尝试，继续重下；
  尝试次数用满 `maxDownloadAttempts`（默认 2，含首次）→ 回落占位图，`failure = tooSmall`。

只有「内容过小」会重试；网络失败**不自动重试**（立即占位图，UI 可提供用户主动重试）。
落盘用「先写 `<name>.tmp` 再改名」的原子写入，避免崩溃留下看起来有效的截断文件。

### 4.4 缓存上限 150 MB + LRU 淘汰

写盘后统计缓存目录占用，超过 `maxCacheBytes`（默认 150 MB）时按 LRU 逐个删除，直到不超上限。

- **只删** `isRecipeImageCacheFileName` 命中的文件（本模块自己派生的 40 位哈希名，含 `.tmp`）；
- 缓存目录里的其他文件、以及目录外的**文字数据（内容包 / 加密库）** 永远不删；
- 单张图片自身就超过上限 → 不写盘、回落占位图（`tooLarge`），已有缓存原样保留。

### 4.5 失败如何降级（不阻断 UI）

| 情况 | 结果 |
|---|---|
| 无网 / DNS 失败 / 超时 / 网络层抛异常 | `placeholder` + `offline` |
| HTTP 非 2xx | `placeholder` + `httpError` |
| URL 非法 | `placeholder` + `invalidUrl` |
| 内容小于 1 KB 且重试用尽 | `placeholder` + `tooSmall` |
| 写入失败（非存储不足） | `placeholder` + `writeFailed` |
| **存储不足（磁盘满 / 配额用尽）** | **`storageFull` + `needsCacheCleanup == true`** |
| 单张图超过缓存上限 | `placeholder` + `tooLarge` |
| 任何未预期异常 | `placeholder` + `unexpected`（`ensure` 最外层兜底） |

`ensure()` 内部对所有 seam 调用都做了 try/catch，并在最外层再兜一层，因此**永远不会抛异常**。
存储不足单独成状态（不混进 `placeholder`），是因为调用方要提示的是「清理图片缓存」而不是「网络问题」；
清理能力见 `clearCache()`，文字数据不受影响。

## 5. 测试

`apps/mobile/test/recipe_image_cache/`（假网络 + 内存假文件系统 + 假时钟，全程离线）：

| 文件 | 覆盖 |
|---|---|
| `recipe_image_cache_test.dart` | 首次下载落盘、二次命中本地（断言下载次数）、文件名派生与路径穿越、命中刷新最近使用时间、小于 1 KB 两条路径（断言尝试次数正好 2）、无网 / 抛异常 / HTTP 404 / URL 非法 / 无 image_url 降级、存储不足、清理缓存 |
| `recipe_image_lru_test.dart` | 真实 150 MB 上限下的 LRU 淘汰（稀疏假文件，无需分配 150 MB）、命中改变淘汰顺序、逐个淘汰、未超限不淘汰、淘汰只删图片、单张超上限不缓存 |
| `fake_recipe_image_io.dart` / `harness.dart` | 假文件系统、假网络、夹具 |

```powershell
$env:http_proxy=$null; $env:https_proxy=$null; $env:HTTP_PROXY=$null; $env:HTTPS_PROXY=$null
flutter test test/recipe_image_cache
```

## 6. 未验证（诚实标注）

- **真实网络下载未验证**：测试全部走假网络，未对 `du0u9cfj2xmhk.cloudfront.net` 发过任何请求。
  上线门槛 Q-09（抽样 50 条、HTTP 200 且 > 1 KB 的可缓存率 ≥ 99%）仍需实测。
- **真机存储不足未验证**：`storageFull` 由注入的 `RecipeImageStorageFullException` 触发；
  真实磁盘满时 `dart:io` 的 errno 识别（ENOSPC 28 / EDQUOT 122 / Windows 39、112）未在真机验证。
- **`path_provider` 实际路径未验证**：`createRecipeImageCache()` 未在真机/模拟器调用过。
- **150 MB 的真实磁盘占用未实测**：LRU 测试用稀疏文件验证算法，不是真实写盘 150 MB。
- 本组件**没有**接入任何 UI / 数据层（`lib/features/**`、`lib/core/recipe/` 其他文件不在本任务范围）。

## 7. 回滚

本任务只新增 `lib/core/recipe/images/**` 与 `test/recipe_image_cache/**`，未修改任何既有文件；
回滚 = 删除这两个目录，无数据迁移、无配置变更、无依赖变更（只用了既有的 `http` / `path` / `crypto` / `path_provider`）。