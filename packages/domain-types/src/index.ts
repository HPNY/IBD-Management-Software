/** 共享领域类型（MVP）。中文规范指标名以 PRD 2.1.3 为准。 */

export type IbdType = "crohns" | "uc";

export type LabSource = "skill" | "ai" | "manual";

export type MedStatus = "active" | "paused" | "stopped";

export type InjectionPhase = "induction" | "maintenance";

export type BristolType = 1 | 2 | 3 | 4 | 5 | 6 | 7;

export type FlareLevel = "green" | "yellow" | "red";

/** IBD 核心指标中文规范名 */
export const CORE_LAB_NAMES = [
  "超敏C反应蛋白",
  "血沉",
  "粪便钙卫蛋白",
  "淋巴细胞",
  "白蛋白",
  "血红蛋白",
  "尿酸",
] as const;

export type CoreLabName = (typeof CORE_LAB_NAMES)[number];

export interface PatientBasicInfo {
  name: string;
  sex: "male" | "female" | "other";
  birthDate: string;
  diagnosisDate: string;
  ibdType: IbdType;
}

export interface LabItem {
  nameNorm: string;
  nameRaw: string;
  value: number;
  unit?: string;
  refMin?: number;
  refMax?: number;
  flag?: "high" | "low" | null;
}

export interface LabResult {
  id: string;
  patientId: string;
  date: string;
  hospital?: string;
  items: LabItem[];
  source: LabSource;
  hlc: string;
  deviceId: string;
}

export interface Medication {
  id: string;
  patientId: string;
  drugName: string;
  brandName?: string;
  category?: string;
  dosage: string;
  frequency: string;
  route: "oral" | "sc" | "iv";
  startDate: string;
  endDate?: string;
  status: MedStatus;
  reason?: string;
}

export interface Injection {
  id: string;
  patientId: string;
  drug: string;
  plannedDate: string;
  actualDate?: string;
  phase: InjectionPhase;
  dose: string;
  route: "sc" | "iv";
  weekNumber: number;
  notes?: string;
}

export interface SymptomDiary {
  id: string;
  patientId: string;
  date: string;
  painLevel?: number;
  diarrheaCount?: number;
  stoolType?: BristolType;
  bloodyStool?: "none" | "trace" | "obvious";
  bloating?: number;
  fatigue?: number;
  nausea?: boolean;
  overallFeeling?: "better" | "same" | "worse";
  /** 排便细表字段并入打卡，避免重复填写 */
  urgency?: boolean;
  mucus?: boolean;
  bowelCount?: number;
  /** G2 日记补全 */
  oralUlcer?: boolean;
  jointPain?: boolean;
  /** 部位，逗号分隔（膝/踝/手/背/其他） */
  jointPainSite?: string;
  /** 自定义关注项 JSON：[{label,value}] */
  customItems?: string;
  /** G4 睡眠/压力每日打卡 */
  sleepHours?: number;
  sleepQuality?: number;
  sleepInsomnia?: boolean;
  nightWakes?: number;
  stressLevel?: number;
  stressSource?: string;
}

export interface BathroomRecord {
  id: string;
  patientId?: string;
  dateTime: string;
  dailyCount?: number;
  stoolType?: BristolType;
  urgency?: boolean;
  /** 0=无 1=擦拭有 2=明显 */
  blood?: 0 | 1 | 2;
  mucus?: boolean;
  diarrheaCount?: number;
  /** manual=细表手记 checkin=打卡同步 */
  source?: "manual" | "checkin";
  notes?: string;
}

export interface ParseSkillItemRule {
  name: string;
  alias?: string;
  pattern: string;
  multiline?: boolean;
  unit?: string;
  refRange?: [number, number];
}

export interface ParseSkill {
  hospital: string;
  reportType: string;
  version: string;
  dateExtraction: { primary: string; fallback?: string };
  items: ParseSkillItemRule[];
}

// ---------------------------------------------------------------------------
// M-28 食谱内容（Web 后台维护 + 社区投稿审核 + 发布快照）
//
// 契约：docs/recipe-library/M28-内容服务端与Web维护-v1.md §3（数据模型）、§4.2（管理端 API）。
//
// 命名口径（与契约 §3.1 一致）：
// - `RecipePayload` 是「一条食谱的完整文档」，结构与内容包 recipes.json 元素**同构**，
//   键名保持内容包的 **snake_case**（App 端 loader 直接读这个形状，不能改）；
// - 外围信封字段（id / status / releaseVersion …）用 **camelCase**，与服务端实体一致。
// ---------------------------------------------------------------------------

/** 食谱内容状态：draft 草稿（不进发布包）/ published 已发布 / archived 已归档（下架但保留行）。 */
export type RecipeContentStatus = "draft" | "published" | "archived";

export const RECIPE_CONTENT_STATUSES = ["draft", "published", "archived"] as const;

export const RECIPE_CONTENT_STATUS_LABELS: Record<RecipeContentStatus, string> = {
  draft: "草稿",
  published: "已发布",
  archived: "已归档",
};

/**
 * 标签极性（内容包 labels.json 的 polarity）：
 * positive 正向标签（命中即相关）/ exclusion 排除成分（命中表示「不含某物」）。
 * 注意与 RecipeConflictFlag.level 区分：后者是冲突提示的严重程度，两个不同的轴。
 */
export type RecipeLabelPolarity = "positive" | "exclusion";

export const RECIPE_LABEL_POLARITIES = ["positive", "exclusion"] as const;

export const RECIPE_LABEL_POLARITY_LABELS: Record<RecipeLabelPolarity, string> = {
  positive: "正向标签",
  exclusion: "排除成分",
};

/** 冲突角标等级（M-27.11）：allergen 过敏原型 / preference 偏好类。 */
export type RecipeConflictLevel = "allergen" | "preference";

/** 标签与分类的启用状态：active 在用 / archived 归档（不再出现在筛选里）。 */
export type RecipeLabelStatus = "active" | "archived";

export const RECIPE_LABEL_STATUSES = ["active", "archived"] as const;

export const RECIPE_LABEL_STATUS_LABELS: Record<RecipeLabelStatus, string> = {
  active: "在用",
  archived: "已归档",
};

/** 配料行：照录原文，不做单位归一（M27 契约 §3）。 */
export interface RecipeIngredient {
  /** 数量，缺失为 null（原文只有「适量」这类描述时）。 */
  quantity: number | null;
  unit: string | null;
  /** 估算克数，缺失为 null。 */
  grams: number | null;
  /** 英文原文（内容包 text）。 */
  text: string;
  /** 中文译文（内容包 text_zh）。 */
  text_zh: string;
}

/** 步骤：中英一一对应（内容包 steps 等长已校验）。 */
export interface RecipeStep {
  text_zh: string;
  text_en: string;
}

/** 营养项：只存该食谱真实存在的键，实测 0 是真实数值而不是缺失。 */
export interface RecipeNutrientValue {
  value: number;
  unit: string;
}

/** 冲突角标：打包阶段离线算好，Web 端只读展示、不重算。 */
export interface RecipeConflictFlag {
  tag_id: string;
  level: RecipeConflictLevel;
  evidence: string[];
}

/**
 * 食谱文档（payload 的唯一真相）。与内容包 recipes.json 元素同构。
 * 可选字段（slug / label_count / content_version）是内容包同源字段，导入导出时原样保留。
 */
export interface RecipePayload {
  /** 内容包内的稳定 id（App 侧 recipe.id）。 */
  id: string;
  name_zh: string;
  name_en: string;
  servings: number | null;
  total_minutes: number | null;
  image_url: string | null;
  source_name: string | null;
  provider: string | null;
  source_url: string | null;
  notes_zh: string | null;
  notes_html: string | null;
  ingredients: RecipeIngredient[];
  steps: RecipeStep[];
  nutrients: Record<string, RecipeNutrientValue>;
  conflict_flags: RecipeConflictFlag[];
  label_ids: string[];
  slug?: string | null;
  label_count?: number | null;
  content_version?: string | null;
}

/** 食谱内容行（recipe_content_recipe）。 */
export interface RecipeContentItem {
  /** 服务端主键（uuid），只用于管理端路由。 */
  id: string;
  /** 内容包内的稳定 id，App 侧 recipe.id 即此值。 */
  contentId: string;
  status: RecipeContentStatus;
  payload: RecipePayload;
  /** 最近一次包含它的发布版本；从未发布过为 null。 */
  releaseVersion: string | null;
  /** 来源投稿（后台直接录入为 null）。 */
  submissionId: string | null;
  createdAt: string | null;
  updatedAt: string | null;
}

/** DELETE /recipe-content/recipes/:id 的结果：被发布版本引用过时转为 archived 而非物理删除。 */
export interface RecipeContentDeleteResult {
  id: string;
  deleted: boolean;
  archived: boolean;
}

/** 通用分页信封（契约未冻结字段名，Web 端做宽容解析后统一成这个形状）。 */
export interface RecipeContentPage<T> {
  items: T[];
  total: number;
  page: number;
  pageSize: number;
}

/** 标签分类（recipe_content_label_category）。 */
export interface RecipeLabelCategory {
  /** 如 meal / dietary。 */
  id: string;
  nameZh: string;
  nameEn: string | null;
  seq: number;
  status: RecipeLabelStatus;
}

/** 标签（recipe_content_label）。 */
export interface RecipeLabel {
  /** 内容包里的 tag_id，如 is_breakfast。 */
  id: string;
  categoryId: string;
  nameZh: string;
  nameEn: string | null;
  polarity: RecipeLabelPolarity;
  /** 白话说明（内容包 explainer_zh）；排除类必填。 */
  plainZh: string | null;
  /** 是否出现在来源筛选里（内容包 in_source_filter）。 */
  inSourceFilter: boolean;
  seq: number;
  status: RecipeLabelStatus;
}

/** 标签字典 = 分类 + 标签（PUT /recipe-content/labels 整体替换）。 */
export interface RecipeLabelDictionary {
  categories: RecipeLabelCategory[];
  labels: RecipeLabel[];
}

/** 营养字典项（recipe_content_nutrient_dict）。 */
export interface RecipeNutrientDictItem {
  /** 内容包里的营养 key，如 Energy。 */
  key: string;
  nameZh: string;
  unit: string | null;
  /** 是否在详情页默认展示（M-27.6：12 项默认 + 15 项折叠）。 */
  isDefault: boolean;
  seq: number;
}

/** 发布快照（recipe_content_release，不可变；不含 pack 正文）。 */
export interface RecipeContentRelease {
  id: string;
  /** 形如 2026.12.30.1。 */
  version: string;
  recipeCount: number;
  minAppVersion: string;
  checksum: string;
  note: string | null;
  publishedAt: string | null;
}

/** 投稿审核状态。 */
export type RecipeSubmissionStatus = "pending" | "approved" | "rejected";

export const RECIPE_SUBMISSION_STATUSES = ["pending", "approved", "rejected"] as const;

export const RECIPE_SUBMISSION_STATUS_LABELS: Record<RecipeSubmissionStatus, string> = {
  pending: "待审",
  approved: "已通过",
  rejected: "已驳回",
};

/** 社区投稿（recipe_submission）。payload 与 RecipePayload 同构。 */
export interface RecipeSubmission {
  id: string;
  appUserId: string;
  payload: RecipePayload;
  status: RecipeSubmissionStatus;
  reviewNote: string | null;
  reviewedAt: string | null;
  /** 审核通过后落成的内容行。 */
  targetRecipeId: string | null;
  createdAt: string | null;
}

/**
 * 工作集里的食谱行：payload 平铺 + status。
 * 服务端 export 与 import 用的都是这个形状（不是 RecipeContentItem 信封）。
 */
export type RecipeContentImportRecipe = RecipePayload & { status: RecipeContentStatus };

/**
 * 导出/导入的工作集。
 * GET /recipe-content/export 返回它；POST /recipe-content/import 的 body 是它再加一个 mode。
 */
export interface RecipeContentExportBundle {
  exportedAt?: string | null;
  recipes: RecipeContentImportRecipe[];
  categories: RecipeLabelCategory[];
  labels: RecipeLabel[];
  nutrients: RecipeNutrientDictItem[];
}

/** 导入模式：replace 清空后整体替换 / merge 按 content_id 覆盖或新增。 */
export type RecipeContentImportMode = "replace" | "merge";

/** POST /recipe-content/import 的结果。 */
export interface RecipeContentImportResult {
  mode: RecipeContentImportMode;
  created: number;
  updated: number;
  total: number;
}

/** POST /recipe-content/submissions/:id/review 的结果（publish=true 时带 release）。 */
export interface RecipeContentReviewResult {
  submission: RecipeSubmission;
  recipe: RecipeContentItem | null;
  release: RecipeContentRelease | null;
}
