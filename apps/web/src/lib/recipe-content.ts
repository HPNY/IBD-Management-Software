/**
 * M-28 食谱内容管理：**线上宽松形状 → @ibd/domain-types 领域类型**的归一层。
 *
 * 为什么需要这一层：契约 `docs/recipe-library/M28-内容服务端与Web维护-v1.md` §3/§4.2
 * 冻结的是数据模型与路由，**没有冻结 JSON 信封的键名大小写**（契约写 snake_case 列名，
 * 服务端实体是 camelCase），分页信封的字段名也未定义。因此这里做宽容解析：
 * 两种键名都认、信封里 items/data/list 都认，缺字段给安全默认值。
 *
 * 本文件是纯函数，不依赖 React；鉴权与 client 工厂在 ./recipe-content-auth.ts。
 */
import type {
  RecipeContentDeleteResult,
  RecipeContentExportBundle,
  RecipeContentImportMode,
  RecipeContentImportRecipe,
  RecipeContentImportResult,
  RecipeContentItem,
  RecipeContentPage,
  RecipeContentRelease,
  RecipeContentReviewResult,
  RecipeContentStatus,
  RecipeConflictFlag,
  RecipeConflictLevel,
  RecipeIngredient,
  RecipeLabel,
  RecipeLabelCategory,
  RecipeLabelDictionary,
  RecipeLabelPolarity,
  RecipeLabelStatus,
  RecipeNutrientDictItem,
  RecipeNutrientValue,
  RecipePayload,
  RecipeStep,
  RecipeSubmission,
  RecipeSubmissionStatus,
} from "@ibd/domain-types";

type Raw = Record<string, unknown>;

/** 只接受「非数组对象」，其余（null / 数组 / 原始值）一律当空对象。 */
export function asRaw(value: unknown): Raw | null {
  if (value && typeof value === "object" && !Array.isArray(value)) return value as Raw;
  return null;
}

/** 取第一个「存在且非 null」的键值（宽容 camelCase / snake_case）。 */
function pick(raw: Raw | null, ...keys: string[]): unknown {
  if (!raw) return undefined;
  for (const key of keys) {
    const value = raw[key];
    if (value !== undefined && value !== null) return value;
  }
  return undefined;
}

function pickString(raw: Raw | null, ...keys: string[]): string | null {
  const value = pick(raw, ...keys);
  if (typeof value === "string") return value;
  if (typeof value === "number") return String(value);
  return null;
}

function pickNumber(raw: Raw | null, ...keys: string[]): number | null {
  const value = pick(raw, ...keys);
  if (typeof value === "number" && Number.isFinite(value)) return value;
  if (typeof value === "string" && value.trim() !== "") {
    const n = Number(value);
    if (Number.isFinite(n)) return n;
  }
  return null;
}

function pickBool(raw: Raw | null, fallback: boolean, ...keys: string[]): boolean {
  const value = pick(raw, ...keys);
  if (typeof value === "boolean") return value;
  if (value === 0 || value === 1) return value === 1;
  if (typeof value === "string") return value === "true" || value === "1";
  return fallback;
}

function pickStringArray(raw: Raw | null, ...keys: string[]): string[] {
  const value = pick(raw, ...keys);
  if (!Array.isArray(value)) return [];
  return value.filter((v): v is string => typeof v === "string" && v.length > 0);
}

function firstArray(raw: Raw | null, keys: string[]): unknown[] {
  if (!raw) return [];
  for (const key of keys) {
    const value = raw[key];
    if (Array.isArray(value)) return value;
  }
  return [];
}

function oneOf<T extends string>(value: unknown, allowed: readonly T[], fallback: T): T {
  return typeof value === "string" && (allowed as readonly string[]).includes(value)
    ? (value as T)
    : fallback;
}

// ---------------------------------------------------------------------------
// payload（与内容包 recipes.json 元素同构，键名保持 snake_case）
// ---------------------------------------------------------------------------

export function toRecipeIngredient(raw: unknown): RecipeIngredient {
  const r = asRaw(raw);
  return {
    quantity: pickNumber(r, "quantity"),
    unit: pickString(r, "unit"),
    grams: pickNumber(r, "grams"),
    text: pickString(r, "text") ?? "",
    text_zh: pickString(r, "text_zh", "textZh") ?? "",
  };
}

export function toRecipeStep(raw: unknown): RecipeStep {
  const r = asRaw(raw);
  return {
    text_zh: pickString(r, "text_zh", "textZh") ?? "",
    text_en: pickString(r, "text_en", "textEn") ?? "",
  };
}

/** nutrients: { 营养 key: { value, unit } }，只保留能解析出数值的项（实测 0 是真实值，保留）。 */
export function toRecipeNutrients(raw: unknown): Record<string, RecipeNutrientValue> {
  const r = asRaw(raw);
  const out: Record<string, RecipeNutrientValue> = {};
  if (!r) return out;
  for (const [key, value] of Object.entries(r)) {
    const item = asRaw(value);
    const num = pickNumber(item, "value");
    if (num === null) continue;
    out[key] = { value: num, unit: pickString(item, "unit") ?? "" };
  }
  return out;
}

export function toRecipeConflictFlags(raw: unknown): RecipeConflictFlag[] {
  if (!Array.isArray(raw)) return [];
  const out: RecipeConflictFlag[] = [];
  for (const row of raw) {
    const r = asRaw(row);
    const tagId = pickString(r, "tag_id", "tagId");
    if (!tagId) continue;
    out.push({
      tag_id: tagId,
      level: oneOf<RecipeConflictLevel>(pick(r, "level"), ["allergen", "preference"], "preference"),
      evidence: pickStringArray(r, "evidence"),
    });
  }
  return out;
}

/** 食谱文档归一：缺字段给安全默认值，绝不抛错（导入/投稿的 payload 形态不可信）。 */
export function toRecipePayload(raw: unknown): RecipePayload {
  const r = asRaw(raw) ?? {};
  const payload: RecipePayload = {
    id: pickString(r, "id", "contentId", "content_id") ?? "",
    name_zh: pickString(r, "name_zh", "nameZh") ?? "",
    name_en: pickString(r, "name_en", "nameEn") ?? "",
    servings: pickNumber(r, "servings"),
    total_minutes: pickNumber(r, "total_minutes", "totalMinutes"),
    image_url: pickString(r, "image_url", "imageUrl"),
    source_name: pickString(r, "source_name", "sourceName"),
    provider: pickString(r, "provider"),
    source_url: pickString(r, "source_url", "sourceUrl"),
    notes_zh: pickString(r, "notes_zh", "notesZh"),
    notes_html: pickString(r, "notes_html", "notesHtml"),
    ingredients: firstArray(r, ["ingredients"]).map(toRecipeIngredient),
    steps: firstArray(r, ["steps"]).map(toRecipeStep),
    nutrients: toRecipeNutrients(r["nutrients"]),
    conflict_flags: toRecipeConflictFlags(r["conflict_flags"] ?? r["conflictFlags"]),
    label_ids: pickStringArray(r, "label_ids", "labelIds"),
  };
  // 内容包同源字段：可选，原样保留（导入导出往返不丢）。
  const slug = pickString(r, "slug");
  if (slug !== null) payload.slug = slug;
  const labelCount = pickNumber(r, "label_count", "labelCount");
  if (labelCount !== null) payload.label_count = labelCount;
  const contentVersion = pickString(r, "content_version", "contentVersion");
  if (contentVersion !== null) payload.content_version = contentVersion;
  return payload;
}

/** 新建食谱的空白文档。 */
export function emptyRecipePayload(): RecipePayload {
  return {
    id: "",
    name_zh: "",
    name_en: "",
    servings: null,
    total_minutes: null,
    image_url: null,
    source_name: null,
    provider: null,
    source_url: null,
    notes_zh: null,
    notes_html: null,
    ingredients: [{ quantity: null, unit: null, grams: null, text: "", text_zh: "" }],
    steps: [{ text_zh: "", text_en: "" }],
    nutrients: {},
    conflict_flags: [],
    label_ids: [],
  };
}

// ---------------------------------------------------------------------------
// 信封与列表
// ---------------------------------------------------------------------------

const LIST_ROW_KEYS = ["items", "list", "records", "rows", "data", "results", "content"];

/**
 * 从各种可能的分页信封里取出「行数组」与「元信息」。
 * 支持：裸数组、{items|list|records|rows|data|results: []}、以及 data 再套一层的形态。
 */
export function unwrapListEnvelope(
  raw: unknown,
  depth = 0,
): { rows: unknown[]; meta: Raw } {
  if (Array.isArray(raw)) return { rows: raw, meta: {} };
  const r = asRaw(raw);
  if (!r) return { rows: [], meta: {} };
  if (depth < 3) {
    for (const key of LIST_ROW_KEYS) {
      const value = r[key];
      if (Array.isArray(value)) return { rows: value, meta: r };
      if (asRaw(value)) {
        const inner = unwrapListEnvelope(value, depth + 1);
        if (inner.rows.length > 0) return { rows: inner.rows, meta: { ...inner.meta, ...r } };
      }
    }
  }
  return { rows: [], meta: r };
}

/** 分页列表归一：契约没冻结信封字段名，这里统一成 RecipeContentPage。 */
export function toRecipeContentPage<T>(
  raw: unknown,
  mapRow: (row: unknown) => T,
): RecipeContentPage<T> {
  const { rows, meta } = unwrapListEnvelope(raw);
  const items = rows.map(mapRow);
  return {
    items,
    total: pickNumber(meta, "total", "count", "totalCount", "total_count") ?? items.length,
    page: pickNumber(meta, "page", "pageIndex", "page_index") ?? 1,
    pageSize: pickNumber(meta, "pageSize", "page_size", "size", "limit") ?? items.length,
  };
}

// ---------------------------------------------------------------------------
// 食谱内容行 / 标签字典 / 营养字典 / 发布版本 / 投稿
// ---------------------------------------------------------------------------

const RECIPE_STATUSES = ["draft", "published", "archived"] as const;
const LABEL_STATUSES = ["active", "archived"] as const;
const LABEL_POLARITIES = ["positive", "exclusion"] as const;
const SUBMISSION_STATUSES = ["pending", "approved", "rejected"] as const;

export function toRecipeContentItem(raw: unknown): RecipeContentItem {
  const r = asRaw(raw) ?? {};
  const payload = toRecipePayload(r["payload"] ?? r);
  const contentId =
    pickString(r, "contentId", "content_id", "content_id_") ?? payload.id;
  return {
    id: pickString(r, "id") ?? contentId,
    contentId,
    status: oneOf<RecipeContentStatus>(pick(r, "status"), RECIPE_STATUSES, "draft"),
    payload: { ...payload, id: payload.id || contentId },
    releaseVersion: pickString(r, "releaseVersion", "release_version"),
    submissionId: pickString(r, "submissionId", "submission_id"),
    createdAt: pickString(r, "createdAt", "created_at"),
    updatedAt: pickString(r, "updatedAt", "updated_at"),
  };
}

/** DELETE 结果：archived=true 表示「已被发布版本引用，转为归档而不是物理删除」。 */
export function toRecipeContentDeleteResult(raw: unknown): RecipeContentDeleteResult {
  const r = asRaw(raw) ?? {};
  return {
    id: pickString(r, "id") ?? "",
    deleted: pickBool(r, false, "deleted"),
    archived: pickBool(r, false, "archived"),
  };
}

/** POST /import 的结果（{mode, created, updated, total}）。 */
export function toRecipeContentImportResult(raw: unknown): RecipeContentImportResult {
  const r = asRaw(raw) ?? {};
  return {
    mode: pickString(r, "mode") === "merge" ? "merge" : "replace",
    created: pickNumber(r, "created") ?? 0,
    updated: pickNumber(r, "updated") ?? 0,
    total: pickNumber(r, "total") ?? 0,
  };
}

/** POST /submissions/:id/review 的结果（publish=true 时带 release）。 */
export function toRecipeContentReviewResult(raw: unknown): RecipeContentReviewResult {
  const r = asRaw(raw) ?? {};
  const recipeRaw = r["recipe"];
  const releaseRaw = r["release"];
  return {
    submission: toRecipeSubmission(r["submission"] ?? r),
    recipe: asRaw(recipeRaw) ? toRecipeContentItem(recipeRaw) : null,
    release: asRaw(releaseRaw) ? toRecipeContentRelease(releaseRaw) : null,
  };
}

export function toRecipeLabelCategory(raw: unknown): RecipeLabelCategory {
  const r = asRaw(raw) ?? {};
  return {
    id: pickString(r, "id", "categoryId", "category_id") ?? "",
    nameZh: pickString(r, "nameZh", "name_zh", "zh", "name") ?? "",
    nameEn: pickString(r, "nameEn", "name_en", "en"),
    seq: pickNumber(r, "seq", "sortOrder", "sort_order", "sort") ?? 0,
    status: oneOf<RecipeLabelStatus>(pick(r, "status"), LABEL_STATUSES, "active"),
  };
}

export function toRecipeLabel(raw: unknown): RecipeLabel {
  const r = asRaw(raw) ?? {};
  return {
    id: pickString(r, "id", "tagId", "tag_id") ?? "",
    categoryId: pickString(r, "categoryId", "category_id") ?? "",
    nameZh: pickString(r, "nameZh", "name_zh", "zh", "name") ?? "",
    nameEn: pickString(r, "nameEn", "name_en", "en"),
    polarity: oneOf<RecipeLabelPolarity>(pick(r, "polarity", "kind"), LABEL_POLARITIES, "positive"),
    plainZh: pickString(r, "plainZh", "plain_zh", "explainerZh", "explainer_zh"),
    inSourceFilter: pickBool(r, true, "inSourceFilter", "in_source_filter"),
    seq: pickNumber(r, "seq", "sortOrder", "sort_order", "sort") ?? 0,
    status: oneOf<RecipeLabelStatus>(pick(r, "status"), LABEL_STATUSES, "active"),
  };
}

/** 标签字典：接受 {categories, labels}、{tags}，也接受裸标签数组（分类留空）。 */
export function toRecipeLabelDictionary(raw: unknown): RecipeLabelDictionary {
  if (Array.isArray(raw)) {
    return { categories: [], labels: raw.map(toRecipeLabel) };
  }
  const r = asRaw(raw) ?? {};
  const categories = firstArray(r, ["categories", "labelCategories", "label_categories"]).map(
    toRecipeLabelCategory,
  );
  const labels = firstArray(r, ["labels", "tags", "items"]).map(toRecipeLabel);
  return { categories, labels };
}

export function toRecipeNutrientDictItem(raw: unknown): RecipeNutrientDictItem {
  const r = asRaw(raw) ?? {};
  return {
    key: pickString(r, "key", "id") ?? "",
    nameZh: pickString(r, "nameZh", "name_zh", "zh", "name") ?? "",
    unit: pickString(r, "unit"),
    isDefault: pickBool(r, false, "isDefault", "is_default", "default"),
    seq: pickNumber(r, "seq", "sortOrder", "sort_order", "sort") ?? 0,
  };
}

export function toRecipeNutrientDict(raw: unknown): RecipeNutrientDictItem[] {
  const { rows } = unwrapListEnvelope(raw);
  return rows.map(toRecipeNutrientDictItem);
}

export function toRecipeContentRelease(raw: unknown): RecipeContentRelease {
  const r = asRaw(raw) ?? {};
  return {
    id: pickString(r, "id") ?? "",
    version: pickString(r, "version") ?? "",
    recipeCount: pickNumber(r, "recipeCount", "recipe_count") ?? 0,
    minAppVersion: pickString(r, "minAppVersion", "min_app_version") ?? "",
    checksum: pickString(r, "checksum") ?? "",
    note: pickString(r, "note"),
    publishedAt: pickString(r, "publishedAt", "published_at"),
  };
}

export function toRecipeContentReleases(raw: unknown): RecipeContentRelease[] {
  const { rows } = unwrapListEnvelope(raw);
  return rows.map(toRecipeContentRelease);
}

export function toRecipeSubmission(raw: unknown): RecipeSubmission {
  const r = asRaw(raw) ?? {};
  return {
    id: pickString(r, "id") ?? "",
    appUserId: pickString(r, "appUserId", "app_user_id") ?? "",
    payload: toRecipePayload(r["payload"] ?? r),
    status: oneOf<RecipeSubmissionStatus>(pick(r, "status"), SUBMISSION_STATUSES, "pending"),
    reviewNote: pickString(r, "reviewNote", "review_note"),
    reviewedAt: pickString(r, "reviewedAt", "reviewed_at"),
    targetRecipeId: pickString(r, "targetRecipeId", "target_recipe_id"),
    createdAt: pickString(r, "createdAt", "created_at"),
  };
}

export function toRecipeSubmissionsPage(raw: unknown): RecipeContentPage<RecipeSubmission> {
  return toRecipeContentPage(raw, toRecipeSubmission);
}

/**
 * 导出包归一（GET /recipe-content/export）。
 *
 * 服务端的 recipes 是**平铺的 payload + status**（不是 RecipeContentItem 信封）；
 * 这里也容忍「内容行信封」形态，便于拿别的来源的 JSON 直接导入。
 */
export function toRecipeContentExportBundle(raw: unknown): RecipeContentExportBundle {
  const r = asRaw(raw) ?? {};
  const recipeRows = firstArray(r, ["recipes", "items", "data"]);
  const recipes: RecipeContentImportRecipe[] = recipeRows.map((row) => {
    const rowRaw = asRaw(row) ?? {};
    const payload =
      rowRaw["payload"] !== undefined ? toRecipePayload(rowRaw["payload"]) : toRecipePayload(row);
    const status = oneOf<RecipeContentStatus>(
      rowRaw["status"],
      RECIPE_STATUSES,
      "draft",
    );
    return { ...payload, status };
  });
  return {
    exportedAt: pickString(r, "exportedAt", "exported_at"),
    recipes,
    categories: firstArray(r, ["categories", "labelCategories", "label_categories"]).map(
      toRecipeLabelCategory,
    ),
    labels: firstArray(r, ["labels", "tags"]).map(toRecipeLabel),
    nutrients: toRecipeNutrientDict(r["nutrients"]),
  };
}

/**
 * 组装 POST /recipe-content/import 的 body：**导出结果 + mode**。
 * 服务端要求 categories 与 labels 同时存在才会替换标签字典，所以这里原样带上。
 */
export function toImportRequestBody(
  bundle: RecipeContentExportBundle,
  mode: RecipeContentImportMode,
): {
  mode: RecipeContentImportMode;
  recipes: RecipeContentImportRecipe[];
  categories: RecipeLabelCategory[];
  labels: RecipeLabel[];
  nutrients: RecipeNutrientDictItem[];
} {
  return {
    mode,
    recipes: bundle.recipes,
    categories: bundle.categories,
    labels: bundle.labels,
    nutrients: bundle.nutrients,
  };
}

// ---------------------------------------------------------------------------
// 校验（前端预检；服务端仍是权威）
// ---------------------------------------------------------------------------

/** 数字输入框 → number | null（空串/非法都当 null）。 */
export function numOrNull(text: string): number | null {
  const trimmed = text.trim();
  if (trimmed === "") return null;
  const n = Number(trimmed);
  return Number.isFinite(n) ? n : null;
}

export function numOrEmptyText(value: number | null): string {
  return value === null ? "" : String(value);
}

/** 食谱文档必填校验：返回中文错误列表（空数组 = 通过）。 */
export function validateRecipePayload(payload: RecipePayload): string[] {
  const errors: string[] = [];
  if (!payload.name_zh.trim()) errors.push("中文名（name_zh）不能为空");
  if (payload.servings !== null && (!Number.isInteger(payload.servings) || payload.servings < 1)) {
    errors.push("份数（servings）必须是 ≥1 的整数，或留空");
  }
  if (payload.total_minutes !== null && (!Number.isInteger(payload.total_minutes) || payload.total_minutes < 0)) {
    errors.push("时长（total_minutes）必须是 ≥0 的整数分钟，或留空");
  }
  payload.ingredients.forEach((it, i) => {
    if (!it.text.trim() && !it.text_zh.trim()) {
      errors.push(`第 ${i + 1} 条配料：英文原文与中文译名不能都为空`);
    }
    for (const [label, value] of [
      ["数量", it.quantity],
      ["克数", it.grams],
    ] as const) {
      if (value !== null && value < 0) errors.push(`第 ${i + 1} 条配料：${label}不能为负数`);
    }
  });
  payload.steps.forEach((st, i) => {
    if (!st.text_zh.trim() && !st.text_en.trim()) {
      errors.push(`第 ${i + 1} 步：中文与英文不能都为空`);
    }
  });
  for (const [key, value] of Object.entries(payload.nutrients)) {
    if (!Number.isFinite(value.value)) errors.push(`营养项 ${key}：value 必须是数字`);
  }
  const dup = payload.label_ids.filter((id, i) => payload.label_ids.indexOf(id) !== i);
  if (dup.length > 0) errors.push(`标签重复：${Array.from(new Set(dup)).join("、")}`);
  return errors;
}

/** 标签字典校验：id 唯一、名称必填、category_id 必须存在、排除类必须写白话说明。 */
export function validateLabelDictionary(dict: RecipeLabelDictionary): string[] {
  const errors: string[] = [];
  const catIds = new Set<string>();
  dict.categories.forEach((c, i) => {
    if (!c.id.trim()) errors.push(`第 ${i + 1} 个分类：id 不能为空`);
    else if (catIds.has(c.id.trim())) errors.push(`分类 id 重复：${c.id}`);
    else catIds.add(c.id.trim());
    if (!c.nameZh.trim()) errors.push(`分类 ${c.id || `(第 ${i + 1} 个)`}：中文名不能为空`);
  });
  const labelIds = new Set<string>();
  dict.labels.forEach((l, i) => {
    const who = l.id || `(第 ${i + 1} 个标签)`;
    if (!l.id.trim()) errors.push(`${who}：id（tag_id）不能为空`);
    else if (labelIds.has(l.id.trim())) errors.push(`标签 id 重复：${l.id}`);
    else labelIds.add(l.id.trim());
    if (!l.nameZh.trim()) errors.push(`${who}：中文名不能为空`);
    if (!l.categoryId.trim()) errors.push(`${who}：必须选择所属分类`);
    else if (!catIds.has(l.categoryId.trim())) errors.push(`${who}：分类 ${l.categoryId} 不存在`);
    if (l.polarity === "exclusion" && !(l.plainZh ?? "").trim()) {
      errors.push(`${who}：排除成分的标签必须填写白话说明（M-27.2）`);
    }
  });
  return errors;
}

export function validateNutrientDict(items: RecipeNutrientDictItem[]): string[] {
  const errors: string[] = [];
  const keys = new Set<string>();
  items.forEach((it, i) => {
    if (!it.key.trim()) errors.push(`第 ${i + 1} 项营养：key 不能为空`);
    else if (keys.has(it.key.trim())) errors.push(`营养 key 重复：${it.key}`);
    else keys.add(it.key.trim());
    if (!it.nameZh.trim()) errors.push(`${it.key || `(第 ${i + 1} 项)`}：中文名不能为空`);
  });
  return errors;
}

/** 从导出的 JSON 文本解析工作集；格式不对时返回可读原因而不是抛错。 */
export function parseExportBundleText(
  text: string,
): { ok: true; bundle: RecipeContentExportBundle } | { ok: false; reason: string } {
  let raw: unknown;
  try {
    raw = JSON.parse(text);
  } catch (e) {
    return { ok: false, reason: `不是合法 JSON：${e instanceof Error ? e.message : String(e)}` };
  }
  const r = asRaw(raw);
  if (!r) return { ok: false, reason: "JSON 顶层必须是对象（含 recipes / labels / nutrients）" };
  const hasRecipes = Array.isArray(r["recipes"]);
  const hasLabels = r["labels"] !== undefined || r["categories"] !== undefined;
  const hasNutrients = r["nutrients"] !== undefined;
  if (!hasRecipes && !hasLabels && !hasNutrients) {
    return {
      ok: false,
      reason: "缺少 recipes / categories / labels / nutrients 任一字段，不像导出的工作集",
    };
  }
  const bundle = toRecipeContentExportBundle(r);
  if (!hasRecipes && bundle.recipes.length === 0) {
    return { ok: false, reason: "JSON 里没有 recipes 数组，无法导入食谱" };
  }
  return { ok: true, bundle };
}
