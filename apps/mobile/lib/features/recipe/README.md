# features/recipe · M-27 食谱字典库 UI

离线只读食谱字典的页面层。需求与契约见 [`docs/recipe-library/`](../../../../docs/recipe-library/)，
**单一事实源是 `M27-内容包契约-v1.md`**。

## 文件

| 文件 | 职责 |
|---|---|
| `recipe_page.dart` | 列表 + 搜索 + 筛选入口 + 排序（`ListView.builder` 虚拟化） |
| `recipe_browse_page.dart` | 分类浏览（6 类目录，默认展开前 3 类） |
| `recipe_filter_sheet.dart` | 筛选面板（底部抽屉）：类内 OR / 类间 AND / 全局 OR / 放宽建议 |
| `recipe_detail_page.dart` | 详情：标签分组、配料、步骤、营养 12+15、备注白名单、来源、相关食谱 |
| `recipe_about_page.dart` | 内容与存储：版本、来源/提供方分布、图片缓存清理、损坏修复、更新提示 |
| `recipe_card_sheet.dart` | 可打印食谱卡：预览 + 分享 + 复制 |
| `recipe_widgets.dart` | 卡片、图片（带重试）、冲突角标、密度自适应 |
| `recipe_notes_html.dart` | 备注富文本白名单解析（script/style 连内容丢弃） |
| `recipe_card.dart` | 纯文本食谱卡生成（纯函数） |
| `recipe_disclaimer.dart` | **M-27 自己的**免责文案（需求 6.1），与三边界页脚不是一套 |

## 两条容易踩的约定

1. **免责声明不要用 `core/ui/disclaimer.dart` 的 `DisclaimerFooter`**。
   那个只挂在 `copy_policy.dart::kInterpretationPages` 的 6 个解读页上，由 `boundary_copy_test` 守护
   「挂载集合 == 清单」。M-27 用的是需求 6.1 自己的一套文案（见 `recipe_disclaimer.dart`）。
2. **密度按尺寸自适应，不要写死「一屏几条」**。`recipeCardDensity()` 按宽度 + 字号缩放返回
   `compact` / `normal` / `wide`；需求 5.3 原本写的「一屏 8–12 条」已按裁定废弃。

## 测试

```bash
cd apps/mobile && flutter test test/recipe_
```

测试用**真实内容包**（`assets/recipe/`，535 道），不是精简夹具——只有真实数据才能暴露
空串、null、单位占位符、冲突角标这类真实形态的问题。
