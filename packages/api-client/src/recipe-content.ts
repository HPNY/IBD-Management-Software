/**
 * M-28 食谱内容管理端的**线上传输形状**（wire types）。
 *
 * 契约：docs/recipe-library/M28-内容服务端与Web维护-v1.md §4.2（管理端 API）。
 *
 * 为什么这里用宽松的 unknown 字段 + 两种键名并存：
 * 契约 §3 冻结的是**数据模型与路由**，没有冻结 JSON 信封的键名大小写，
 * 而 payload 内部又被 D1 强制要求与内容包 recipes.json 同构（snake_case）。
 * 因此本模块只声明「服务端大概会返回什么」，**权威的形状归一在调用方**
 * （apps/web/src/lib/recipe-content.ts → @ibd/domain-types 的领域类型）。
 *
 * 与 index.ts 里其它 DTO 一样，本包不依赖 @ibd/domain-types（保持纯类型包、不动 lockfile）。
 */

/** 管理端 API 前缀（契约 §4.2；与既有 /api/v1 前缀拼接）。 */
export const RECIPE_CONTENT_API_PREFIX = "/api/v1/recipe-content";

/** 通用宽松信封：分页列表、字典、导出包都可能落在里面。 */
export interface RecipeContentEnvelope {
  [key: string]: unknown;
}

/** 食谱内容行（recipe_content_recipe）。 */
export interface RecipeContentRecipeWire {
  id?: unknown;
  contentId?: unknown;
  content_id?: unknown;
  status?: unknown;
  payload?: unknown;
  releaseVersion?: unknown;
  release_version?: unknown;
  createdBy?: unknown;
  created_by?: unknown;
  submissionId?: unknown;
  submission_id?: unknown;
  createdAt?: unknown;
  created_at?: unknown;
  updatedAt?: unknown;
  updated_at?: unknown;
  [key: string]: unknown;
}

/** 标签分类（recipe_content_label_category）。 */
export interface RecipeContentLabelCategoryWire {
  id?: unknown;
  nameZh?: unknown;
  name_zh?: unknown;
  zh?: unknown;
  nameEn?: unknown;
  name_en?: unknown;
  en?: unknown;
  kind?: unknown;
  plainZh?: unknown;
  plain_zh?: unknown;
  seq?: unknown;
  sortOrder?: unknown;
  sort_order?: unknown;
  status?: unknown;
  [key: string]: unknown;
}

/** 标签（recipe_content_label）。 */
export interface RecipeContentLabelWire {
  id?: unknown;
  tagId?: unknown;
  tag_id?: unknown;
  categoryId?: unknown;
  category_id?: unknown;
  nameZh?: unknown;
  name_zh?: unknown;
  zh?: unknown;
  nameEn?: unknown;
  name_en?: unknown;
  en?: unknown;
  polarity?: unknown;
  plainZh?: unknown;
  plain_zh?: unknown;
  explainerZh?: unknown;
  explainer_zh?: unknown;
  inSourceFilter?: unknown;
  in_source_filter?: unknown;
  recipeCount?: unknown;
  recipe_count?: unknown;
  seq?: unknown;
  sortOrder?: unknown;
  sort_order?: unknown;
  status?: unknown;
  [key: string]: unknown;
}

/** 标签字典（含分类）。 */
export interface RecipeContentLabelDictWire {
  categories?: unknown;
  labels?: unknown;
  [key: string]: unknown;
}

/** 营养字典项（recipe_content_nutrient_dict）。 */
export interface RecipeContentNutrientWire {
  key?: unknown;
  nameZh?: unknown;
  name_zh?: unknown;
  zh?: unknown;
  unit?: unknown;
  isDefault?: unknown;
  is_default?: unknown;
  default?: unknown;
  seq?: unknown;
  [key: string]: unknown;
}

/** 发布快照（不含 pack 正文）。 */
export interface RecipeContentReleaseWire {
  id?: unknown;
  version?: unknown;
  recipeCount?: unknown;
  recipe_count?: unknown;
  minAppVersion?: unknown;
  min_app_version?: unknown;
  checksum?: unknown;
  note?: unknown;
  publishedBy?: unknown;
  published_by?: unknown;
  publishedAt?: unknown;
  published_at?: unknown;
  [key: string]: unknown;
}

/** 社区投稿（recipe_submission）。 */
export interface RecipeContentSubmissionWire {
  id?: unknown;
  appUserId?: unknown;
  app_user_id?: unknown;
  payload?: unknown;
  status?: unknown;
  reviewNote?: unknown;
  review_note?: unknown;
  reviewedBy?: unknown;
  reviewed_by?: unknown;
  reviewedAt?: unknown;
  reviewed_at?: unknown;
  targetRecipeId?: unknown;
  target_recipe_id?: unknown;
  createdAt?: unknown;
  created_at?: unknown;
  updatedAt?: unknown;
  updated_at?: unknown;
  [key: string]: unknown;
}

/** DELETE /recipe-content/recipes/:id 的结果。 */
export interface RecipeContentDeleteWire {
  id?: unknown;
  deleted?: unknown;
  archived?: unknown;
  [key: string]: unknown;
}

/** POST /recipe-content/import 的结果。 */
export interface RecipeContentImportResultWire {
  mode?: unknown;
  created?: unknown;
  updated?: unknown;
  total?: unknown;
  [key: string]: unknown;
}

/** POST /recipe-content/submissions/:id/review 的结果。 */
export interface RecipeContentReviewWire {
  submission?: unknown;
  recipe?: unknown;
  release?: unknown;
  [key: string]: unknown;
}

/** 发布时可覆盖的 manifest 元信息（全部可选）。 */
export interface RecipeContentPublishInput {
  note?: string;
  minAppVersion?: string;
  sourceName?: string;
  sourceUrl?: string;
  provider?: string;
  translationNote?: string;
  contentMode?: string;
}

/** 列表查询参数（契约 §4.2）。 */
export interface RecipeContentListParams {
  status?: string;
  /** 关键词，匹配 payload->>'name_zh' / ->>'name_en'。 */
  q?: string;
  page?: number;
  pageSize?: number;
}

/** 把查询参数拼成 query string（空值一律省略，避免 ?status=&q=）。 */
export function recipeContentQuery(params: Record<string, unknown>): string {
  const parts: string[] = [];
  for (const [key, value] of Object.entries(params)) {
    if (value === undefined || value === null || value === "") continue;
    parts.push(`${encodeURIComponent(key)}=${encodeURIComponent(String(value))}`);
  }
  return parts.length > 0 ? `?${parts.join("&")}` : "";
}
