/**
 * M-28：食谱内容服务端化（Web 后台维护 + 社区投稿审核 + 发布快照）。
 *
 * 设计契约见 `docs/recipe-library/M28-内容服务端与Web维护-v1.md`。
 *
 * 三条硬约束（改动前先读）：
 *
 * 1. **一条食谱一行，完整文档存 `payload jsonb`**。App 消费的是整包而不是单条查询，
 *    服务端不需要复杂检索；用「结构化列 + JSON」双份真相只会漂移。
 * 2. **发布 = 不可变快照，pack 三文件原文存 `text`**。校验和覆盖的字节必须与
 *    实际下发的字节完全一致；若存 `jsonb`，Postgres 会重排键序与空白，
 *    导致 App 端按下载内容算出的 SHA-256 与服务端记录的对不上。
 * 3. **`content_id` 是内容包内的稳定 id**（如 `938169178`），App 侧 `recipe.id` 即此值；
 *    服务端主键 `id`（uuid）只用于管理端路由，不进入内容包。
 */
import {
  Column,
  CreateDateColumn,
  Entity,
  Index,
  PrimaryColumn,
  PrimaryGeneratedColumn,
  UpdateDateColumn,
} from "typeorm";

/** 食谱内容状态：草稿（后台可见、不进发布包）/ 已发布 / 已归档（下架但保留行）。 */
export const RECIPE_CONTENT_STATUSES = ["draft", "published", "archived"] as const;
export type RecipeContentStatusCode = (typeof RECIPE_CONTENT_STATUSES)[number];

/**
 * 标签极性（与内容包 `labels.json` 的 `polarity` 字段同源）：
 * - `positive`：正向标签（如「早餐」「汤」），命中即相关；
 * - `exclusion`：排除类标签（如「无乳制品」），命中表示「不含某物」。
 *
 * **注意与 `conflict_flags[].level` 区分**：后者是 `allergen` / `preference`，
 * 描述的是「这条冲突提示的严重程度」，与标签极性是两个不同的轴。
 */
export const RECIPE_LABEL_POLARITIES = ["positive", "exclusion"] as const;
export type RecipeLabelPolarityCode = (typeof RECIPE_LABEL_POLARITIES)[number];

/** 投稿审核状态。 */
export const RECIPE_SUBMISSION_STATUSES = ["pending", "approved", "rejected"] as const;
export type RecipeSubmissionStatusCode =
  (typeof RECIPE_SUBMISSION_STATUSES)[number];

/** 食谱文档（与内容包 `recipes.json` 元素同构；`payload` 的唯一真相）。 */
export interface RecipePayload {
  id: string;
  name_zh: string;
  name_en?: string | null;
  /** 英文 slug（内容包字段，可为空）。 */
  slug?: string | null;
  /** 标签数（内容包字段，发布时按 label_ids 重算）。 */
  label_count?: number;
  /** 内容版本标记（内容包字段）。 */
  content_version?: string | null;
  servings?: number | null;
  total_minutes?: number | null;
  image_url?: string | null;
  source_name?: string | null;
  source_url?: string | null;
  provider?: string | null;
  notes_zh?: string | null;
  notes_html?: string | null;
  ingredients?: unknown[];
  steps?: unknown[];
  nutrients?: Record<string, unknown>;
  conflict_flags?: unknown[];
  label_ids?: string[];
  [key: string]: unknown;
}

/** 内容包三文件的原文（发布快照的一部分）。 */
export interface RecipePackFiles {
  recipes: string;
  labels: string;
  nutrients: string;
}

@Entity("recipe_content_recipe")
@Index("IDX_recipe_content_status", ["status"])
export class RecipeContentRecipeEntity {
  @PrimaryGeneratedColumn("uuid")
  id: string;

  /** 内容包内的稳定 id（App 侧 recipe.id）。 */
  @Index("UQ_recipe_content_content_id", { unique: true })
  @Column({ type: "varchar", length: 64 })
  contentId: string;

  @Column({ type: "varchar", length: 16, default: "draft" })
  status: RecipeContentStatusCode;

  /** 完整食谱文档（唯一真相）。 */
  @Column({ type: "jsonb" })
  payload: RecipePayload;

  /** 最近一次包含它的发布版本（未发布过为 NULL）。 */
  @Column({ type: "varchar", length: 32, nullable: true })
  releaseVersion: string | null;

  /** 创建者：管理端用户或投稿人。 */
  @Column({ type: "uuid", nullable: true })
  createdBy: string | null;

  /** 来源投稿（后台直接录入为 NULL）。 */
  @Column({ type: "uuid", nullable: true })
  submissionId: string | null;

  @CreateDateColumn()
  createdAt: Date;

  @UpdateDateColumn()
  updatedAt: Date;
}

@Entity("recipe_content_label_category")
export class RecipeContentLabelCategoryEntity {
  @PrimaryColumn({ type: "varchar", length: 64 })
  id: string;

  @Column({ type: "varchar", length: 128 })
  nameZh: string;

  @Column({ type: "varchar", length: 128, nullable: true })
  nameEn: string | null;

  @Column({ type: "int", default: 0 })
  seq: number;

  @Column({ type: "varchar", length: 16, default: "active" })
  status: string;
}

@Entity("recipe_content_label")
@Index("IDX_recipe_content_label_category", ["categoryId"])
export class RecipeContentLabelEntity {
  @PrimaryColumn({ type: "varchar", length: 64 })
  id: string;

  @Column({ type: "varchar", length: 64 })
  categoryId: string;

  @Column({ type: "varchar", length: 128 })
  nameZh: string;

  @Column({ type: "varchar", length: 128, nullable: true })
  nameEn: string | null;

  /** 标签极性（positive / exclusion），对应内容包的 `polarity`。 */
  @Column({ type: "varchar", length: 32, default: "positive" })
  polarity: RecipeLabelPolarityCode;

  /** 白话说明（需求 M-27.2：排除类说明必填），对应内容包的 `explainer_zh`。 */
  @Column({ type: "text", nullable: true })
  plainZh: string | null;

  /** 是否出现在来源筛选里，对应内容包的 `in_source_filter`。 */
  @Column({ type: "boolean", default: true })
  inSourceFilter: boolean;

  @Column({ type: "int", default: 0 })
  seq: number;

  @Column({ type: "varchar", length: 16, default: "active" })
  status: string;
}

@Entity("recipe_content_nutrient_dict")
export class RecipeContentNutrientDictEntity {
  @PrimaryColumn({ type: "varchar", length: 64 })
  key: string;

  @Column({ type: "varchar", length: 128 })
  nameZh: string;

  @Column({ type: "varchar", length: 32, nullable: true })
  unit: string | null;

  /** 是否在详情页默认展示（需求 M-27.6：12 项默认 + 15 项折叠）。 */
  @Column({ type: "boolean", default: false })
  isDefault: boolean;

  @Column({ type: "int", default: 0 })
  seq: number;
}

@Entity("recipe_content_release")
@Index("UQ_recipe_content_release_version", ["version"], { unique: true })
export class RecipeContentReleaseEntity {
  @PrimaryGeneratedColumn("uuid")
  id: string;

  /** 形如 `2026.12.30.1`（与 App 端 compareAppVersions 的点分数字比较兼容）。 */
  @Column({ type: "varchar", length: 32 })
  version: string;

  /** `recipes.json` 原文（**必须是原文**，见文件头约束 2）。 */
  @Column({ type: "text" })
  recipesJson: string;

  @Column({ type: "text" })
  labelsJson: string;

  @Column({ type: "text" })
  nutrientsJson: string;

  @Column({ type: "text" })
  manifestJson: string;

  /** SHA-256(recipes ++ labels ++ nutrients 的字节按序拼接)。 */
  @Column({ type: "varchar", length: 64 })
  checksum: string;

  @Column({ type: "int" })
  recipeCount: number;

  @Column({ type: "varchar", length: 32 })
  minAppVersion: string;

  @Column({ type: "text", nullable: true })
  note: string | null;

  @Column({ type: "uuid", nullable: true })
  publishedBy: string | null;

  @Column({ type: "timestamptz", default: () => "now()" })
  publishedAt: Date;
}

@Entity("recipe_submission")
@Index("IDX_recipe_submission_status", ["status"])
@Index("IDX_recipe_submission_user", ["appUserId"])
export class RecipeSubmissionEntity {
  @PrimaryGeneratedColumn("uuid")
  id: string;

  @Column({ type: "uuid" })
  appUserId: string;

  /** 投稿的食谱文档（同 RecipePayload 结构）。 */
  @Column({ type: "jsonb" })
  payload: RecipePayload;

  @Column({ type: "varchar", length: 16, default: "pending" })
  status: RecipeSubmissionStatusCode;

  /** 驳回理由 / 审核备注。 */
  @Column({ type: "text", nullable: true })
  reviewNote: string | null;

  @Column({ type: "uuid", nullable: true })
  reviewedBy: string | null;

  @Column({ type: "timestamptz", nullable: true })
  reviewedAt: Date | null;

  /** 审核通过后落成的内容行。 */
  @Column({ type: "uuid", nullable: true })
  targetRecipeId: string | null;

  @CreateDateColumn()
  createdAt: Date;

  @UpdateDateColumn()
  updatedAt: Date;
}