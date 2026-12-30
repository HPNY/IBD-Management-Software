import { BadRequestException, Injectable, NotFoundException } from "@nestjs/common";
import { InjectRepository } from "@nestjs/typeorm";
import { createHash, randomInt } from "node:crypto";
import {
  DataSource,
  EntityManager,
  EntityTarget,
  ObjectLiteral,
  Repository,
} from "typeorm";
import {
  RecipeContentLabelCategoryEntity,
  RecipeContentLabelEntity,
  RecipeContentNutrientDictEntity,
  RecipeContentRecipeEntity,
  RecipeContentReleaseEntity,
  RecipeSubmissionEntity,
} from "../../database/entities";
import type {
  RecipeContentStatusCode,
  RecipePayload,
  RecipeSubmissionStatusCode,
} from "../../database/entities";

/** 内容包三文件（与 `manifest.checksum_covers` 的顺序一致）。 */
export const PACK_FILE_NAMES = ["recipes.json", "labels.json", "nutrients_zh.json"] as const;
export type PackFileName = (typeof PACK_FILE_NAMES)[number];

/** 内容包元素的标准键序（保证多次发布同一内容产出逐字节相同的结果）。 */
const RECIPE_KEY_ORDER = [
  "id",
  "name_zh",
  "name_en",
  "slug",
  "source_url",
  "servings",
  "total_minutes",
  "image_url",
  "source_name",
  "provider",
  "notes_html",
  "notes_zh",
  "label_count",
  "label_ids",
  "conflict_flags",
  "ingredients",
  "steps",
  "nutrients",
  "content_version",
] as const;

/** 发布时允许覆盖的 manifest 元信息（默认值描述「社区维护内容」）。 */
const DEFAULT_MANIFEST_META = {
  content_mode: "full",
  source_name: "IBDers 社区维护食谱内容",
  source_url: "",
  provider: "IBDers",
  translation_note: "内容由社区维护，如有疑问请以原始来源为准",
} as const;

export interface ListQuery {
  status?: string;
  q?: string;
  page?: number;
  pageSize?: number;
}

export interface PublishInput {
  note?: string;
  minAppVersion?: string;
  publishedBy?: string | null;
  sourceName?: string;
  sourceUrl?: string;
  provider?: string;
  translationNote?: string;
  contentMode?: string;
}

export interface ReviewInput {
  action: "approve" | "reject";
  note?: string;
  /** 审核通过后是否立即发布新版本（默认 false：只落为草稿，由管理员另行发布）。 */
  publish?: boolean;
  reviewedBy?: string | null;
}

export interface LabelDictionaryInput {
  categories: Array<{
    id: string;
    nameZh: string;
    nameEn?: string | null;
    seq?: number;
    status?: string;
  }>;
  labels: Array<{
    id: string;
    categoryId: string;
    nameZh: string;
    nameEn?: string | null;
    polarity?: string;
    plainZh?: string | null;
    inSourceFilter?: boolean;
    seq?: number;
    status?: string;
  }>;
}

export interface NutrientDictionaryInput {
  items: Array<{
    key: string;
    nameZh: string;
    unit?: string | null;
    isDefault?: boolean;
    seq?: number;
  }>;
  /** 「每份」文案，写入 `nutrients_zh.json` 的 `per` 字段。 */
  per?: string;
}

/** 把外部传入的食谱文档收敛成内容包同构的标准形状（缺字段补 null / 空数组）。 */
export function normalizeRecipePayload(
  raw: unknown,
  options: { contentId?: string; contentVersion?: string | null } = {},
): RecipePayload {
  if (raw === null || typeof raw !== "object" || Array.isArray(raw)) {
    throw new BadRequestException("payload 必须是对象");
  }
  const input = raw as Record<string, unknown>;
  const nameZh = typeof input.name_zh === "string" ? input.name_zh.trim() : "";
  if (!nameZh) throw new BadRequestException("name_zh 不能为空");

  const contentId =
    options.contentId ??
    (typeof input.id === "string" && input.id.trim() ? input.id.trim() : "");
  if (!contentId) throw new BadRequestException("缺少内容 id");

  const labelIds = Array.isArray(input.label_ids)
    ? input.label_ids.filter((v): v is string => typeof v === "string" && v.length > 0)
    : [];
  const ingredients = Array.isArray(input.ingredients) ? input.ingredients : [];
  const steps = Array.isArray(input.steps) ? input.steps : [];
  const conflictFlags = Array.isArray(input.conflict_flags) ? input.conflict_flags : [];
  const nutrients =
    input.nutrients !== null && typeof input.nutrients === "object" && !Array.isArray(input.nutrients)
      ? (input.nutrients as Record<string, unknown>)
      : {};

  const text = (v: unknown): string | null =>
    typeof v === "string" && v.trim() ? v : null;
  const num = (v: unknown): number | null =>
    typeof v === "number" && Number.isFinite(v) ? v : null;

  const payload: RecipePayload = {
    id: contentId,
    name_zh: nameZh,
    name_en: text(input.name_en),
    slug: text(input.slug),
    source_url: text(input.source_url),
    servings: num(input.servings),
    total_minutes: num(input.total_minutes),
    image_url: text(input.image_url),
    source_name: text(input.source_name),
    provider: text(input.provider),
    notes_html: text(input.notes_html),
    notes_zh: text(input.notes_zh),
    label_count: labelIds.length,
    label_ids: labelIds,
    conflict_flags: conflictFlags,
    ingredients,
    steps,
    nutrients,
    content_version: options.contentVersion ?? text(input.content_version),
  };
  return payload;
}

/** 按标准键序重排，保证同一内容多次发布产出逐字节相同的 JSON。 */
function orderByCanonicalKeys(payload: RecipePayload): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const key of RECIPE_KEY_ORDER) out[key] = payload[key] ?? null;
  return out;
}

/**
 * 清空一张表。刻意不用 `manager.clear()`（发 TRUNCATE）——
 * 冒烟测试跑在 pg-mem 上，DELETE 的行为更可控。
 */
async function clearTable(
  manager: EntityManager,
  target: EntityTarget<ObjectLiteral>,
): Promise<void> {
  await manager.createQueryBuilder().delete().from(target).execute();
}

/** 内容包 id 生成：12 位数字串（与内置包的纯数字 id 形态一致），冲突则重试。 */
function randomContentId(): string {
  let s = "";
  for (let i = 0; i < 12; i += 1) s += String(randomInt(0, 10));
  return s;
}

@Injectable()
export class RecipeContentService {
  constructor(
    @InjectRepository(RecipeContentRecipeEntity)
    private readonly recipes: Repository<RecipeContentRecipeEntity>,
    @InjectRepository(RecipeContentLabelCategoryEntity)
    private readonly labelCategories: Repository<RecipeContentLabelCategoryEntity>,
    @InjectRepository(RecipeContentLabelEntity)
    private readonly labels: Repository<RecipeContentLabelEntity>,
    @InjectRepository(RecipeContentNutrientDictEntity)
    private readonly nutrients: Repository<RecipeContentNutrientDictEntity>,
    @InjectRepository(RecipeContentReleaseEntity)
    private readonly releases: Repository<RecipeContentReleaseEntity>,
    @InjectRepository(RecipeSubmissionEntity)
    private readonly submissions: Repository<RecipeSubmissionEntity>,
    private readonly dataSource: DataSource,
  ) {}

  // ─────────────────────────────────────────────────────────────
  // 管理端：食谱
  // ─────────────────────────────────────────────────────────────

  async listRecipes(query: ListQuery) {
    const page = Math.max(1, Math.trunc(query.page ?? 1));
    const pageSize = Math.min(200, Math.max(1, Math.trunc(query.pageSize ?? 20)));
    const status = query.status?.trim();
    const q = query.q?.trim().toLowerCase();

    // 全量取出后在内存里过滤/排序/分页：内容字典规模是「百到千级」，
    // 这样既避免 jsonb 运算符在 pg-mem 与真库之间的行为差异，也省掉一层查询构造。
    const all = await this.recipes.find({
      where: status && status !== "all" ? { status: status as RecipeContentStatusCode } : {},
    });
    const filtered = q
      ? all.filter((r) => {
          const zh = String(r.payload?.name_zh ?? "").toLowerCase();
          const en = String(r.payload?.name_en ?? "").toLowerCase();
          return zh.includes(q) || en.includes(q);
        })
      : all;
    filtered.sort((a, b) => {
      const az = String(a.payload?.name_zh ?? "");
      const bz = String(b.payload?.name_zh ?? "");
      if (az !== bz) return az < bz ? -1 : 1;
      return a.contentId < b.contentId ? -1 : a.contentId > b.contentId ? 1 : 0;
    });

    const total = filtered.length;
    const items = filtered.slice((page - 1) * pageSize, page * pageSize);
    return { total, page, pageSize, items: items.map((r) => this.toRecipeView(r)) };
  }

  async getRecipe(id: string) {
    const row = await this.recipes.findOne({ where: { id } });
    if (!row) throw new NotFoundException("食谱不存在");
    return this.toRecipeView(row);
  }

  async createRecipe(payload: unknown, createdBy: string | null) {
    const contentId = await this.allocateContentId();
    const normalized = normalizeRecipePayload(payload, { contentId });
    const row = this.recipes.create({
      contentId,
      status: "draft",
      payload: normalized,
      createdBy: createdBy ?? null,
      releaseVersion: null,
      submissionId: null,
    });
    return this.toRecipeView(await this.recipes.save(row));
  }

  async updateRecipe(id: string, payload: unknown) {
    const row = await this.recipes.findOne({ where: { id } });
    if (!row) throw new NotFoundException("食谱不存在");
    const normalized = normalizeRecipePayload(payload, {
      contentId: row.contentId,
      contentVersion: row.payload?.content_version ?? null,
    });
    row.payload = normalized;
    if (typeof (payload as Record<string, unknown>)?.status === "string") {
      const next = String((payload as Record<string, unknown>).status);
      if (!["draft", "published", "archived"].includes(next)) {
        throw new BadRequestException(`非法 status: ${next}`);
      }
      row.status = next as RecipeContentStatusCode;
    }
    return this.toRecipeView(await this.recipes.save(row));
  }

  /**
   * 删除食谱。已被某个发布版本引用过时改为 `archived`（保留行，避免历史版本指向空），
   * 否则物理删除。
   */
  async deleteRecipe(id: string) {
    const row = await this.recipes.findOne({ where: { id } });
    if (!row) throw new NotFoundException("食谱不存在");
    if (row.releaseVersion) {
      row.status = "archived";
      await this.recipes.save(row);
      return { id, deleted: false, archived: true };
    }
    await this.recipes.remove(row);
    return { id, deleted: true, archived: false };
  }

  private async allocateContentId(): Promise<string> {
    for (let attempt = 0; attempt < 8; attempt += 1) {
      const candidate = randomContentId();
      const exists = await this.recipes.findOne({ where: { contentId: candidate } });
      if (!exists) return candidate;
    }
    throw new BadRequestException("无法分配内容 id，请重试");
  }

  private toRecipeView(row: RecipeContentRecipeEntity) {
    return {
      id: row.id,
      contentId: row.contentId,
      status: row.status,
      releaseVersion: row.releaseVersion,
      submissionId: row.submissionId,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
      payload: row.payload,
    };
  }

  // ─────────────────────────────────────────────────────────────
  // 管理端：标签字典
  // ─────────────────────────────────────────────────────────────

  async getLabels() {
    const [categories, labels] = await Promise.all([
      this.labelCategories.find({ order: { seq: "ASC" } }),
      this.labels.find({ order: { seq: "ASC" } }),
    ]);
    return { categories, labels };
  }

  /** 整体替换标签字典（分类 + 标签），单事务。 */
  async replaceLabels(input: LabelDictionaryInput) {
    if (!Array.isArray(input?.categories) || !Array.isArray(input?.labels)) {
      throw new BadRequestException("categories 与 labels 都必须是数组");
    }
    const categoryIds = new Set<string>();
    for (const c of input.categories) {
      if (!c?.id || !String(c.nameZh ?? "").trim()) {
        throw new BadRequestException("分类必须有 id 与 nameZh");
      }
      if (categoryIds.has(c.id)) throw new BadRequestException(`分类 id 重复: ${c.id}`);
      categoryIds.add(c.id);
    }
    const labelIds = new Set<string>();
    for (const l of input.labels) {
      if (!l?.id || !String(l.nameZh ?? "").trim()) {
        throw new BadRequestException("标签必须有 id 与 nameZh");
      }
      if (labelIds.has(l.id)) throw new BadRequestException(`标签 id 重复: ${l.id}`);
      labelIds.add(l.id);
      if (!categoryIds.has(l.categoryId)) {
        throw new BadRequestException(`标签 ${l.id} 指向不存在的分类 ${l.categoryId}`);
      }
      if (l.polarity && !["positive", "exclusion"].includes(l.polarity)) {
        throw new BadRequestException(`标签 ${l.id} 的 polarity 非法: ${l.polarity}`);
      }
      // 需求 M-27.2：排除类标签的白话说明必填。
      if (l.polarity === "exclusion" && !String(l.plainZh ?? "").trim()) {
        throw new BadRequestException(`排除类标签 ${l.id} 必须填写白话说明`);
      }
    }

    await this.dataSource.transaction(async (manager) => {
      await clearTable(manager, RecipeContentLabelEntity);
      await clearTable(manager, RecipeContentLabelCategoryEntity);
      await manager.save(
        manager.create(RecipeContentLabelCategoryEntity,
          input.categories.map((c) => ({
            id: c.id,
            nameZh: String(c.nameZh).trim(),
            nameEn: c.nameEn ?? null,
            seq: Math.trunc(c.seq ?? 0),
            status: c.status ?? "active",
          })),
        ),
      );
      await manager.save(
        manager.create(RecipeContentLabelEntity,
          input.labels.map((l) => ({
            id: l.id,
            categoryId: l.categoryId,
            nameZh: String(l.nameZh).trim(),
            nameEn: l.nameEn ?? null,
            polarity: (l.polarity as "positive" | "exclusion") ?? "positive",
            plainZh: l.plainZh ?? null,
            inSourceFilter: l.inSourceFilter !== false,
            seq: Math.trunc(l.seq ?? 0),
            status: l.status ?? "active",
          })),
        ),
      );
    });
    return this.getLabels();
  }

  // ─────────────────────────────────────────────────────────────
  // 管理端：营养字典
  // ─────────────────────────────────────────────────────────────

  async getNutrients() {
    const items = await this.nutrients.find({ order: { seq: "ASC" } });
    return { items };
  }

  async replaceNutrients(input: NutrientDictionaryInput) {
    if (!Array.isArray(input?.items)) throw new BadRequestException("items 必须是数组");
    const seen = new Set<string>();
    for (const item of input.items) {
      if (!item?.key || !String(item.nameZh ?? "").trim()) {
        throw new BadRequestException("营养项必须有 key 与 nameZh");
      }
      if (seen.has(item.key)) throw new BadRequestException(`营养 key 重复: ${item.key}`);
      seen.add(item.key);
    }
    await this.dataSource.transaction(async (manager) => {
      await clearTable(manager, RecipeContentNutrientDictEntity);
      if (input.items.length > 0) {
        await manager.save(
          manager.create(RecipeContentNutrientDictEntity,
            input.items.map((item) => ({
              key: item.key,
              nameZh: String(item.nameZh).trim(),
              unit: item.unit ?? null,
              isDefault: item.isDefault === true,
              seq: Math.trunc(item.seq ?? 0),
            })),
          ),
        );
      }
    });
    return this.getNutrients();
  }

  // ─────────────────────────────────────────────────────────────
  // 发布：生成不可变快照
  // ─────────────────────────────────────────────────────────────

  async listReleases() {
    const rows = await this.releases.find({ order: { publishedAt: "DESC" } });
    return {
      items: rows.map((r) => ({
        id: r.id,
        version: r.version,
        checksum: r.checksum,
        recipeCount: r.recipeCount,
        minAppVersion: r.minAppVersion,
        note: r.note,
        publishedAt: r.publishedAt,
      })),
    };
  }

  /**
   * 发布新版本：把当前所有 `published` 食谱打成不可变快照。
   *
   * 三份 JSON 先序列化成字符串、再据其**字节**算 SHA-256，随后原样存库。
   * 这样「校验和覆盖的字节」与「实际下发的字节」必然一致。
   */
  async publishRelease(input: PublishInput = {}) {
    const published = await this.recipes.find({ where: { status: "published" } });
    if (published.length === 0) {
      throw new BadRequestException("没有已发布的食谱，无法发布新版本");
    }
    const [categories, labels, nutrientItems] = await Promise.all([
      this.labelCategories.find({ order: { seq: "ASC" } }),
      this.labels.find({ order: { seq: "ASC" } }),
      this.nutrients.find({ order: { seq: "ASC" } }),
    ]);
    const version = await this.nextVersion();

    // 标签覆盖数按「已发布食谱」实时统计（App 端会复核，不符只告警但这里必须算准）。
    const labelCount = new Map<string, number>();
    const nutrientCount = new Map<string, number>();
    for (const row of published) {
      for (const id of row.payload?.label_ids ?? []) {
        labelCount.set(id, (labelCount.get(id) ?? 0) + 1);
      }
      for (const key of Object.keys(row.payload?.nutrients ?? {})) {
        nutrientCount.set(key, (nutrientCount.get(key) ?? 0) + 1);
      }
    }

    const recipesJson = JSON.stringify(
      published
        .slice()
        .sort((a, b) => (a.contentId < b.contentId ? -1 : a.contentId > b.contentId ? 1 : 0))
        .map((row) =>
          orderByCanonicalKeys({
            ...row.payload,
            id: row.contentId,
            label_count: (row.payload?.label_ids ?? []).length,
            content_version: version,
          }),
        ),
    );

    const labelsJson = JSON.stringify({
      version,
      categories: categories.map((c) => ({
        id: c.id,
        zh: c.nameZh,
        en: c.nameEn,
        sort_order: c.seq,
      })),
      labels: labels.map((l) => ({
        tag_id: l.id,
        category_id: l.categoryId,
        zh: l.nameZh,
        en: l.nameEn,
        explainer_zh: l.plainZh,
        polarity: l.polarity,
        recipe_count: labelCount.get(l.id) ?? 0,
        sort_order: l.seq,
        in_source_filter: l.inSourceFilter,
      })),
    });

    const total = published.length;
    const nutrientsJson = JSON.stringify({
      version,
      per: "每份",
      default_keys: nutrientItems.filter((n) => n.isDefault).map((n) => n.key),
      items: nutrientItems.map((n) => {
        const count = nutrientCount.get(n.key) ?? 0;
        return {
          key: n.key,
          zh: n.nameZh,
          unit: n.unit,
          coverage: total > 0 ? Math.round((count / total) * 10000) / 10000 : 0,
          count,
          default: n.isDefault,
        };
      }),
    });

    // 与 App 端 `RecipeAssetSource.sha256Of` 完全一致的拼接顺序。
    const checksum = createHash("sha256")
      .update(recipesJson, "utf8")
      .update(labelsJson, "utf8")
      .update(nutrientsJson, "utf8")
      .digest("hex");

    // App 端 `RecipeBundleManifest.parse` 只接受 full / excerpt，传别的值会让整个包被拒收
    // （判为 manifestInvalid）。这里提前拦，避免产出一个 App 加载不了的发布版本。
    const contentMode = input.contentMode?.trim() || DEFAULT_MANIFEST_META.content_mode;
    if (contentMode !== "full" && contentMode !== "excerpt") {
      throw new BadRequestException(
        `content_mode 必须是 full 或 excerpt，实际 ${contentMode}`,
      );
    }

    const manifest = {
      version,
      checksum,
      checksum_algorithm: "sha256",
      checksum_covers: [...PACK_FILE_NAMES],
      recipe_count: published.length,
      label_count: labels.length,
      label_category_count: categories.length,
      nutrient_count: nutrientItems.length,
      min_app_version: input.minAppVersion?.trim() || "0.3.0",
      content_mode: contentMode,
      published_at: new Date().toISOString().slice(0, 10),
      source_name: input.sourceName?.trim() || DEFAULT_MANIFEST_META.source_name,
      source_url: input.sourceUrl?.trim() ?? DEFAULT_MANIFEST_META.source_url,
      provider: input.provider?.trim() || DEFAULT_MANIFEST_META.provider,
      translation_note:
        input.translationNote?.trim() || DEFAULT_MANIFEST_META.translation_note,
    };
    // 体积只统计三份内容文件（不含 manifest 自身），避免「manifest 里写体积、体积又含 manifest」的循环。
    // App 端关于页会读这个字段；取不到就隐藏体积行（不编造数字）。
    const sizeBytes =
      Buffer.byteLength(recipesJson, "utf8") +
      Buffer.byteLength(labelsJson, "utf8") +
      Buffer.byteLength(nutrientsJson, "utf8");
    const manifestJson = JSON.stringify({ ...manifest, size_bytes: sizeBytes });

    const release = await this.dataSource.transaction(async (manager) => {
      const saved = await manager.save(
        manager.create(RecipeContentReleaseEntity, {
          version,
          recipesJson,
          labelsJson,
          nutrientsJson,
          manifestJson,
          checksum,
          recipeCount: published.length,
          minAppVersion: manifest.min_app_version,
          note: input.note?.trim() || null,
          publishedBy: input.publishedBy ?? null,
        }),
      );
      await manager.update(
        RecipeContentRecipeEntity,
        published.map((r) => r.id),
        { releaseVersion: version },
      );
      return saved;
    });

    return {
      id: release.id,
      version: release.version,
      checksum: release.checksum,
      recipeCount: release.recipeCount,
      minAppVersion: release.minAppVersion,
      note: release.note,
      publishedAt: release.publishedAt,
    };
  }

  /** 版本号 `YYYY.MM.DD.N`：同一天多次发布时 N 递增。 */
  private async nextVersion(): Promise<string> {
    const day = new Date().toISOString().slice(0, 10).replace(/-/g, ".");
    const rows = await this.releases.find();
    let max = 0;
    for (const row of rows) {
      const parts = String(row.version).split(".");
      if (parts.length === 4 && parts.slice(0, 3).join(".") === day) {
        max = Math.max(max, Number(parts[3]) || 0);
      }
    }
    return `${day}.${max + 1}`;
  }

  // ─────────────────────────────────────────────────────────────
  // 导入 / 导出
  // ─────────────────────────────────────────────────────────────

  /** 导出当前工作集（全部状态），可直接喂回 `importWorkingSet`。 */
  async exportWorkingSet() {
    const [recipes, labels] = await Promise.all([this.recipes.find(), this.getLabels()]);
    const nutrientItems = await this.nutrients.find({ order: { seq: "ASC" } });
    return {
      exportedAt: new Date().toISOString(),
      recipes: recipes.map((r) => ({ ...r.payload, status: r.status })),
      categories: labels.categories.map((c) => ({
        id: c.id,
        nameZh: c.nameZh,
        nameEn: c.nameEn,
        seq: c.seq,
        status: c.status,
      })),
      labels: labels.labels.map((l) => ({
        id: l.id,
        categoryId: l.categoryId,
        nameZh: l.nameZh,
        nameEn: l.nameEn,
        polarity: l.polarity,
        plainZh: l.plainZh,
        inSourceFilter: l.inSourceFilter,
        seq: l.seq,
        status: l.status,
      })),
      nutrients: nutrientItems.map((n) => ({
        key: n.key,
        nameZh: n.nameZh,
        unit: n.unit,
        isDefault: n.isDefault,
        seq: n.seq,
      })),
    };
  }

  /**
   * 导入工作集。`mode=replace` 清空后整体替换；`mode=merge` 按 content_id 覆盖/新增。
   */
  async importWorkingSet(input: {
    recipes?: unknown[];
    categories?: unknown[];
    labels?: unknown[];
    nutrients?: unknown[];
    mode?: "replace" | "merge";
  }) {
    const mode = input?.mode === "merge" ? "merge" : "replace";
    const recipeList = Array.isArray(input?.recipes) ? input.recipes : [];
    const normalized = recipeList.map((raw) => {
      const record = (raw ?? {}) as Record<string, unknown>;
      const status = String(record.status ?? "draft");
      if (!["draft", "published", "archived"].includes(status)) {
        throw new BadRequestException(`非法 status: ${status}`);
      }
      return { status: status as RecipeContentStatusCode, payload: raw };
    });
    // 先校验全部 payload，避免导入一半失败。
    const prepared = normalized.map(({ status, payload }) => {
      const record = payload as Record<string, unknown>;
      const contentId =
        typeof record.id === "string" && record.id.trim()
          ? record.id.trim()
          : randomContentId();
      return { status, payload: normalizeRecipePayload(payload, { contentId }) };
    });
    const idSet = new Set<string>();
    for (const item of prepared) {
      if (idSet.has(item.payload.id)) {
        throw new BadRequestException(`导入数据里内容 id 重复: ${item.payload.id}`);
      }
      idSet.add(item.payload.id);
    }

    const result = await this.dataSource.transaction(async (manager) => {
      if (mode === "replace") {
        await clearTable(manager, RecipeContentRecipeEntity);
      }
      const existing = new Map(
        (await manager.find(RecipeContentRecipeEntity)).map((r) => [r.contentId, r] as const),
      );
      let created = 0;
      let updated = 0;
      for (const item of prepared) {
        const hit = existing.get(item.payload.id);
        if (hit) {
          hit.payload = item.payload;
          hit.status = item.status;
          await manager.save(hit);
          updated += 1;
        } else {
          await manager.save(
            manager.create(RecipeContentRecipeEntity, {
              contentId: item.payload.id,
              status: item.status,
              payload: item.payload,
              createdBy: null,
              releaseVersion: null,
              submissionId: null,
            }),
          );
          created += 1;
        }
      }
      return { created, updated };
    });

    // 字典部分可选：给了就整体替换。
    if (Array.isArray(input?.categories) && Array.isArray(input?.labels)) {
      await this.replaceLabels({
        categories: input.categories as LabelDictionaryInput["categories"],
        labels: input.labels as LabelDictionaryInput["labels"],
      });
    }
    if (Array.isArray(input?.nutrients)) {
      await this.replaceNutrients({
        items: input.nutrients as NutrientDictionaryInput["items"],
      });
    }
    return { mode, ...result, total: prepared.length };
  }

  // ─────────────────────────────────────────────────────────────
  // 社区投稿
  // ─────────────────────────────────────────────────────────────

  async createSubmission(appUserId: string, payload: unknown) {
    const normalized = normalizeRecipePayload(payload, { contentId: randomContentId() });
    const row = await this.submissions.save(
      this.submissions.create({
        appUserId,
        payload: normalized,
        status: "pending",
        reviewNote: null,
        reviewedBy: null,
        reviewedAt: null,
        targetRecipeId: null,
      }),
    );
    return this.toSubmissionView(row);
  }

  /** 投稿人只看自己的。 */
  async listMySubmissions(appUserId: string) {
    const rows = await this.submissions.find({
      where: { appUserId },
      order: { createdAt: "DESC" },
    });
    return { items: rows.map((r) => this.toSubmissionView(r)) };
  }

  async listSubmissions(query: ListQuery) {
    const page = Math.max(1, Math.trunc(query.page ?? 1));
    const pageSize = Math.min(200, Math.max(1, Math.trunc(query.pageSize ?? 20)));
    const status = query.status?.trim();
    const where =
      status && status !== "all"
        ? { status: status as RecipeSubmissionStatusCode }
        : {};
    const [rows, total] = await this.submissions.findAndCount({
      where,
      order: { createdAt: "DESC" },
      skip: (page - 1) * pageSize,
      take: pageSize,
    });
    return { total, page, pageSize, items: rows.map((r) => this.toSubmissionView(r)) };
  }

  /**
   * 审核投稿。通过后落为一条内容行（`draft`，除非同时要求发布）。
   *
   * 幂等：已审核过的投稿再次审核会被拒绝，避免重放产生重复内容。
   */
  async reviewSubmission(id: string, input: ReviewInput) {
    if (!["approve", "reject"].includes(input?.action)) {
      throw new BadRequestException("action 必须是 approve 或 reject");
    }
    const row = await this.submissions.findOne({ where: { id } });
    if (!row) throw new NotFoundException("投稿不存在");
    if (row.status !== "pending") {
      throw new BadRequestException(`该投稿已审核（当前状态 ${row.status}）`);
    }

    const result = await this.dataSource.transaction(async (manager) => {
      if (input.action === "reject") {
        row.status = "rejected";
        row.reviewNote = input.note?.trim() || null;
        row.reviewedBy = input.reviewedBy ?? null;
        row.reviewedAt = new Date();
        await manager.save(row);
        return { submission: row, recipe: null };
      }

      const contentId = await this.allocateContentId();
      // `publish: true` = 「审核通过并立即对 App 可见」：内容行直接落 published，
      // 事务提交后再打一个新版本。否则只落 draft，由管理员另行编辑与发布。
      const recipe = await manager.save(
        manager.create(RecipeContentRecipeEntity, {
          contentId,
          status: input.publish === true ? "published" : "draft",
          payload: normalizeRecipePayload(row.payload, { contentId }),
          createdBy: row.appUserId,
          releaseVersion: null,
          submissionId: row.id,
        }),
      );
      row.status = "approved";
      row.reviewNote = input.note?.trim() || null;
      row.reviewedBy = input.reviewedBy ?? null;
      row.reviewedAt = new Date();
      row.targetRecipeId = recipe.id;
      await manager.save(row);
      return { submission: row, recipe };
    });

    // 审核通过且要求发布：立刻打一个新版本（事务已提交，这里失败不会留下半条内容）。
    let release: unknown = null;
    if (input.action === "approve" && input.publish === true) {
      release = await this.publishRelease({
        note: input.note?.trim() || "审核通过投稿后自动发布",
        publishedBy: input.reviewedBy ?? null,
      });
    }

    return {
      submission: this.toSubmissionView(result.submission),
      recipe: result.recipe ? this.toRecipeView(result.recipe) : null,
      release,
    };
  }

  private toSubmissionView(row: RecipeSubmissionEntity) {
    return {
      id: row.id,
      appUserId: row.appUserId,
      status: row.status,
      reviewNote: row.reviewNote,
      reviewedAt: row.reviewedAt,
      targetRecipeId: row.targetRecipeId,
      createdAt: row.createdAt,
      payload: row.payload,
    };
  }

  // ─────────────────────────────────────────────────────────────
  // 公开：App 读取
  // ─────────────────────────────────────────────────────────────

  /** 最新发布版本；从未发布过返回 null（App 端据此回退内置种子）。 */
  async latestRelease(): Promise<RecipeContentReleaseEntity | null> {
    const rows = await this.releases.find({ order: { publishedAt: "DESC" }, take: 1 });
    return rows[0] ?? null;
  }

  async getManifest(): Promise<Record<string, unknown> | null> {
    const release = await this.latestRelease();
    if (!release) return null;
    return JSON.parse(release.manifestJson) as Record<string, unknown>;
  }

  /**
   * 取内容包文件原文。**必须原样返回存库的字符串**——
   * 若重新序列化，字节会变，App 端算出的 SHA-256 就对不上了。
   */
  async getPackFile(name: string): Promise<string | null> {
    const release = await this.latestRelease();
    if (!release) return null;
    // 契约 §4.3 的 `name` **不带扩展名**（`recipes` / `labels` / `nutrients_zh`），
    // 但调用方也可能直接传 `recipes.json`。两种都接受——路径写法不同就 404 是最没必要
    // 的失败方式（App 端实测就是去掉 `.json` 再请求的）。
    const normalized = name.endsWith(".json") ? name : `${name}.json`;
    switch (normalized) {
      case "recipes.json":
        return release.recipesJson;
      case "labels.json":
        return release.labelsJson;
      case "nutrients_zh.json":
        return release.nutrientsJson;
      default:
        return null;
    }
  }
}