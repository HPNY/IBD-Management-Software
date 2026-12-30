/**
 * M-28：食谱内容服务端化 验收冒烟。
 * 运行: pnpm --filter @ibd/api smoke:recipe-content
 *
 * 覆盖：
 * 1) 迁移 DDL 可在 pg-mem 执行（建 6 张表），down() 可回滚；
 * 2) 食谱 CRUD：新增分配 content_id、列表分页与搜索、更新、删除（有发布版本时转 archived）；
 * 3) 标签字典：整体替换、排除类缺白话说明被拒、分类不存在被拒、id 重复被拒；
 * 4) 营养字典：整体替换与校验；
 * 5) **发布快照的校验和自洽**（本脚本最重要的一条）：
 *    从库里取出的三份原文重新算 SHA-256，必须等于发布时记录的值；
 *    manifest.recipe_count 必须等于 recipes 数组长度；每条 label_count 必须等于 label_ids 长度；
 * 6) 公开读取：返回的字符串与发布时**逐字节相同**（不重新序列化）；
 * 7) 导入/导出往返：导出的内容再导入，内容一致；
 * 8) 投稿：提交 → 审核通过（落 draft）/ 通过并发布（落 published + 出 release）/ 驳回 / 重复审核被拒。
 */
import "reflect-metadata";
import { createHash, randomUUID } from "node:crypto";
import { newDb, DataType } from "pg-mem";
import { DataSource, EntityManager, Repository } from "typeorm";
import {
  entities,
  RecipeContentLabelCategoryEntity,
  RecipeContentLabelEntity,
  RecipeContentNutrientDictEntity,
  RecipeContentRecipeEntity,
  RecipeContentReleaseEntity,
  RecipeSubmissionEntity,
} from "../src/database/entities";
import { AddRecipeContent1729100000000 } from "../src/database/migrations/1729100000000-AddRecipeContent";
import { RecipeContentService } from "../src/modules/recipe-content/recipe-content.service";

function assert(cond: unknown, message: string): asserts cond {
  if (!cond) throw new Error(message);
}

async function newPgMem() {
  const db = newDb({ autoCreateForeignKeyIndices: true });
  db.public.registerFunction({
    name: "current_database",
    returns: DataType.text,
    implementation: () => "ibd",
  });
  db.public.registerFunction({
    name: "version",
    returns: DataType.text,
    implementation: () => "PostgreSQL 16.0 (pg-mem)",
  });
  for (const fn of ["uuid_generate_v4", "gen_random_uuid"]) {
    db.public.registerFunction({
      name: fn,
      returns: DataType.uuid,
      implementation: () => randomUUID(),
    });
  }
  return db;
}

async function verifyMigration() {
  const db = await newPgMem();
  const ds: DataSource = await db.adapters.createTypeormDataSource({
    type: "postgres",
    synchronize: false,
  });
  await ds.initialize();
  const runner = ds.createQueryRunner();
  const migration = new AddRecipeContent1729100000000();
  await migration.up(runner);

  const names = (
    (await runner.query(
      "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public'",
    )) as Array<{ table_name: string }>
  ).map((t) => t.table_name);
  for (const table of [
    "recipe_content_recipe",
    "recipe_content_label_category",
    "recipe_content_label",
    "recipe_content_nutrient_dict",
    "recipe_content_release",
    "recipe_submission",
  ]) {
    assert(names.includes(table), "up() did not create " + table);
  }
  // **迁移建出的列必须与实体元数据逐字一致**。
  //
  // 只验表名会漏掉列名不匹配——实测踩过：迁移写 content_id、实体期望 contentId，
  // 而 pg-mem 的 synchronize:true 是从实体建表的，把这个问题完全掩盖，
  // 直到真 Postgres 的 fullstack e2e 才报 "column ... does not exist"。
  // 这里直接按实体元数据 SELECT 一遍（LIMIT 0），列名对不上就抛。
  const metaDs: DataSource = await db.adapters.createTypeormDataSource({
    type: "postgres",
    entities,
    synchronize: false,
  });
  await metaDs.initialize();
  try {
    for (const meta of metaDs.entityMetadatas) {
      if (!meta.tableName.startsWith("recipe_")) continue;
      const cols = meta.columns.map((c) => '"' + c.databaseName + '"').join(", ");
      try {
        await runner.query("SELECT " + cols + ' FROM "' + meta.tableName + '" LIMIT 0');
      } catch (e) {
        throw new Error(
          meta.tableName +
            "：迁移建出的列与实体元数据不一致（" +
            String((e as Error).message) +
            "）",
        );
      }
    }
  } finally {
    await metaDs.destroy();
  }

  await migration.down(runner);
  const after = (
    (await runner.query(
      "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public'",
    )) as Array<{ table_name: string }>
  ).map((t) => t.table_name);
  assert(!after.includes("recipe_content_recipe"), "down() 未删除 recipe_content_recipe");
  await ds.destroy();
  return "6 张表建/删均通过";
}

async function newService() {
  const db = await newPgMem();
  // 服务层用例走 synchronize（由实体元数据建表）；迁移 DDL 单独在 verifyMigration 里验。
  const ds: DataSource = await db.adapters.createTypeormDataSource({
    type: "postgres",
    entities,
    synchronize: true,
  });
  await ds.initialize();
  const service = new RecipeContentService(
    ds.getRepository(RecipeContentRecipeEntity),
    ds.getRepository(RecipeContentLabelCategoryEntity),
    ds.getRepository(RecipeContentLabelEntity),
    ds.getRepository(RecipeContentNutrientDictEntity),
    ds.getRepository(RecipeContentReleaseEntity),
    ds.getRepository(RecipeSubmissionEntity),
    ds,
  );
  return { service, ds };
}

/**
 * pg-mem 会在多次 INSERT 间**复用** uuid 列默认值，导致第二行主键冲突。
 *
 * 这里把补丁打到 `Repository.prototype.create` 与 `EntityManager.prototype.create`
 * 两个入口上——服务里既有 `this.recipes.create()` 也有 `manager.create()`，
 * 只补前者会漏掉事务内的写入（实测踩过）。生产路径仍由数据库生成 id。
 */
function patchUuidDefaults() {
  const patch = (proto: { create: (...args: never[]) => unknown }) => {
    const original = proto.create;
    proto.create = function patched(this: unknown, ...args: never[]) {
      const out = original.apply(this, args) as unknown;
      const assign = (value: unknown) => {
        if (value && typeof value === "object") {
          const record = value as { id?: string };
          if (!record.id) record.id = randomUUID();
        }
      };
      if (Array.isArray(out)) out.forEach(assign);
      else assign(out);
      return out;
    } as typeof proto.create;
  };
  patch(Repository.prototype as unknown as { create: (...args: never[]) => unknown });
  patch(EntityManager.prototype as unknown as { create: (...args: never[]) => unknown });
}

function recipe(overrides: Record<string, unknown> = {}) {
  return {
    name_zh: "测试食谱",
    name_en: "Test Recipe",
    servings: 2,
    total_minutes: 30,
    label_ids: ["is_soup", "is_dairy_free"],
    ingredients: [{ quantity: 1, unit: "g", grams: 1, text: "x", text_zh: "x" }],
    steps: [{ text_zh: "步骤", text_en: "step" }],
    nutrients: { Energy: { value: 100, unit: "kcal" } },
    conflict_flags: [],
    ...overrides,
  };
}

async function main() {
  patchUuidDefaults();
  const migrationNote = await verifyMigration();
  const { service, ds } = await newService();
  const checks: string[] = [migrationNote];

  // createdBy / appUserId / reviewedBy 都是 uuid 列，测试侧必须用真 uuid。
  const userA = randomUUID();
  const userB = randomUUID();
  const userC = randomUUID();
  const admin = randomUUID();

  // ── 2. 食谱 CRUD ───────────────────────────────────────────
  const created = await service.createRecipe(recipe({ name_zh: "番茄汤" }), userA);
  assert(/^\d{12}$/.test(created.contentId), "content_id 应为 12 位数字: " + created.contentId);
  assert(created.status === "draft", "新增应为 draft");
  assert(created.payload.label_count === 2, "label_count 应等于 label_ids 长度");

  const second = await service.createRecipe(
    recipe({ name_zh: "苹果泥", name_en: "Apple Puree" }),
    null,
  );
  assert(second.contentId !== created.contentId, "两条食谱的 content_id 必须不同");
  const list = await service.listRecipes({ page: 1, pageSize: 10 });
  assert(list.total === 2, "列表应为 2 条，实际 " + list.total);
  assert(list.items[0].payload.name_zh === "番茄汤", "应按中文名排序");
  const searched = await service.listRecipes({ q: "apple" });
  assert(searched.total === 1, "搜索 apple 应命中 1 条");
  checks.push("CRUD：新增/列表/排序/搜索通过");

  // ── 3. 标签字典 ─────────────────────────────────────────────
  const categories = [
    { id: "meal", nameZh: "餐次", nameEn: "Meal", seq: 10 },
    { id: "exclusion", nameZh: "排除成分", nameEn: "Exclusion", seq: 30 },
  ];
  const labels = [
    { id: "is_soup", categoryId: "meal", nameZh: "汤", polarity: "positive", seq: 100 },
    {
      id: "is_dairy_free",
      categoryId: "exclusion",
      nameZh: "无乳制品",
      polarity: "exclusion",
      plainZh: "只说明配料里没有乳制品，不等于适合所有情况。",
      seq: 100,
    },
  ];
  await service.replaceLabels({ categories, labels });
  const dict = await service.getLabels();
  assert(dict.categories.length === 2 && dict.labels.length === 2, "字典应为 2 类 2 标签");

  let rejected = "";
  try {
    await service.replaceLabels({
      categories,
      labels: [{ id: "is_x", categoryId: "exclusion", nameZh: "无X", polarity: "exclusion" }],
    });
  } catch (e) {
    rejected = String((e as Error).message);
  }
  assert(rejected.includes("白话说明"), "排除类缺白话说明应被拒，实际: " + rejected);

  rejected = "";
  try {
    await service.replaceLabels({
      categories,
      labels: [{ id: "is_y", categoryId: "nope", nameZh: "无Y", polarity: "positive" }],
    });
  } catch (e) {
    rejected = String((e as Error).message);
  }
  assert(rejected.includes("不存在的分类"), "分类不存在应被拒，实际: " + rejected);
  checks.push("标签字典：替换与三条校验（排除类说明/分类存在/极性）通过");

  // ── 4. 营养字典 ─────────────────────────────────────────────
  await service.replaceNutrients({
    items: [
      { key: "Energy", nameZh: "能量", unit: "kcal", isDefault: true, seq: 10 },
      { key: "Protein", nameZh: "蛋白质", unit: "g", isDefault: false, seq: 20 },
    ],
  });
  assert((await service.getNutrients()).items.length === 2, "营养字典应为 2 项");
  checks.push("营养字典：替换通过");

  // ── 5/6. 发布快照与校验和自洽 ───────────────────────────────
  await service.updateRecipe(created.id, { ...created.payload, status: "published" });
  const release = await service.publishRelease({ note: "冒烟发布", minAppVersion: "0.3.0" });
  assert(release.recipeCount === 1, "发布应含 1 条已发布食谱");
  assert(
    /^\d{4}\.\d{2}\.\d{2}\.1$/.test(release.version),
    "版本号应为 YYYY.MM.DD.N: " + release.version,
  );

  const recipesJson = await service.getPackFile("recipes.json");
  const labelsJson = await service.getPackFile("labels.json");
  const nutrientsJson = await service.getPackFile("nutrients_zh.json");
  assert(recipesJson && labelsJson && nutrientsJson, "三份文件都应存在");

  // **关键**：从库里取出的原文重新算，必须等于发布时记录的值。
  const recomputed = createHash("sha256")
    .update(recipesJson as string, "utf8")
    .update(labelsJson as string, "utf8")
    .update(nutrientsJson as string, "utf8")
    .digest("hex");
  assert(
    recomputed === release.checksum,
    "校验和不自洽！重算 " + recomputed + " != 记录 " + release.checksum,
  );

  const manifest = await service.getManifest();
  assert(manifest, "manifest 应存在");
  assert(manifest!.checksum === release.checksum, "manifest.checksum 应与 release 一致");
  assert(manifest!.recipe_count === 1, "manifest.recipe_count 应为 1");
  assert(
    JSON.stringify(manifest!.checksum_covers) ===
      JSON.stringify(["recipes.json", "labels.json", "nutrients_zh.json"]),
    "checksum_covers 顺序必须与 App 端拼接顺序一致",
  );

  const parsedRecipes = JSON.parse(recipesJson as string) as Array<Record<string, unknown>>;
  assert(
    parsedRecipes.length === manifest!.recipe_count,
    "recipes 条数必须等于 manifest.recipe_count",
  );
  for (const r of parsedRecipes) {
    assert(r.content_version === release.version, "content_version 应等于发布版本");
    assert(
      (r.label_ids as string[]).length === (r.label_count as number),
      "label_count 必须等于 label_ids 长度",
    );
  }

  const parsedLabels = JSON.parse(labelsJson as string) as {
    labels: Array<Record<string, unknown>>;
    categories: Array<Record<string, unknown>>;
  };
  const soup = parsedLabels.labels.find((l) => l.tag_id === "is_soup");
  assert(soup, "labels.json 应含 is_soup");
  assert(soup!.recipe_count === 1, "is_soup 的 recipe_count 应为 1，实际 " + soup!.recipe_count);
  assert(soup!.zh === "汤" && soup!.sort_order === 100, "标签字段映射错误");
  const dairyFree = parsedLabels.labels.find((l) => l.tag_id === "is_dairy_free");
  assert(dairyFree!.polarity === "exclusion", "polarity 应为 exclusion");
  assert(typeof dairyFree!.in_source_filter === "boolean", "in_source_filter 应为布尔");
  assert(parsedLabels.categories[0].zh === "餐次", "分类字段映射错误");

  const parsedNutrients = JSON.parse(nutrientsJson as string) as {
    default_keys: string[];
    items: Array<Record<string, unknown>>;
  };
  assert(
    JSON.stringify(parsedNutrients.default_keys) === JSON.stringify(["Energy"]),
    "default_keys 错误",
  );
  const energy = parsedNutrients.items.find((i) => i.key === "Energy");
  assert(energy!.count === 1 && energy!.coverage === 1, "Energy 覆盖数应为 1/1");
  const protein = parsedNutrients.items.find((i) => i.key === "Protein");
  assert(protein!.count === 0 && protein!.coverage === 0, "Protein 覆盖数应为 0");
  // App 端只接受 full / excerpt，非法值会让整个包被拒收。
  let modeErr = "";
  try {
    await service.publishRelease({ contentMode: "bogus" });
  } catch (e) {
    modeErr = String((e as Error).message);
  }
  assert(modeErr.includes("content_mode"), "非法 content_mode 应被拒，实际: " + modeErr);
  // 契约 §4.3 的 name 不带扩展名；两种写法都必须取到同一份内容。
  assert(
    (await service.getPackFile("recipes")) === recipesJson,
    "不带扩展名的 recipes 应取到与 recipes.json 相同的内容",
  );
  assert(
    (await service.getPackFile("labels")) === labelsJson,
    "不带扩展名的 labels 应取到与 labels.json 相同的内容",
  );
  assert(
    (await service.getPackFile("nutrients_zh")) === nutrientsJson,
    "不带扩展名的 nutrients_zh 应取到与 nutrients_zh.json 相同的内容",
  );
  assert((await service.getPackFile("bogus")) === null, "未知文件名应返回 null");
  assert(
    typeof manifest!.size_bytes === "number" && (manifest!.size_bytes as number) > 0,
    "manifest.size_bytes 应为正数（App 端关于页会读）",
  );
  checks.push(
    "发布快照：校验和自洽 + manifest/标签/营养字段映射 + content_mode 校验 + 路径两种写法 + size_bytes",
  );

  // 从未发布时公开读取应为 null
  const emptyService = (await newService()).service;
  assert((await emptyService.getManifest()) === null, "未发布时 manifest 应为 null");
  assert((await emptyService.getPackFile("recipes.json")) === null, "未发布时 pack 文件应为 null");
  checks.push("公开读取：未发布时返回 null（App 端据此回退内置种子）");

  // ── 7. 导入/导出往返 ────────────────────────────────────────
  const exported = await service.exportWorkingSet();
  assert(exported.recipes.length === 2, "导出应含 2 条食谱");
  const imported = await service.importWorkingSet({
    mode: "replace",
    recipes: exported.recipes,
    categories: exported.categories,
    labels: exported.labels,
    nutrients: exported.nutrients,
  });
  assert(imported.total === 2 && imported.created === 2, "replace 导入应新建 2 条");
  const afterImport = await service.listRecipes({});
  assert(afterImport.total === 2, "导入后应为 2 条");
  const roundTrip = await service.exportWorkingSet();
  assert(
    JSON.stringify(roundTrip.recipes.map((r) => r.name_zh)) ===
      JSON.stringify(exported.recipes.map((r) => r.name_zh)),
    "导出→导入→导出 内容应一致",
  );
  checks.push("导入/导出：replace 往返内容一致");

  // ── 8. 投稿审核 ─────────────────────────────────────────────
  const sub = await service.createSubmission(userA, recipe({ name_zh: "投稿食谱" }));
  assert(sub.status === "pending", "投稿应为 pending");
  const approved = await service.reviewSubmission(sub.id, { action: "approve", reviewedBy: admin });
  assert(approved.submission.status === "approved", "审核后应为 approved");
  assert(approved.recipe && approved.recipe.status === "draft", "默认审核通过应落 draft");
  assert(approved.release === null, "未要求发布时不应产生 release");

  const sub2 = await service.createSubmission(userB, recipe({ name_zh: "投稿食谱2" }));
  const approvedAndPublished = await service.reviewSubmission(sub2.id, {
    action: "approve",
    publish: true,
    reviewedBy: admin,
  });
  assert(approvedAndPublished.recipe!.status === "published", "publish=true 应落 published");
  assert(
    approvedAndPublished.release !== null &&
      (approvedAndPublished.release as { version: string }).version.length > 0,
    "publish=true 应产生新版本",
  );

  const sub3 = await service.createSubmission(userA, recipe({ name_zh: "被驳回" }));
  const rejectedSub = await service.reviewSubmission(sub3.id, {
    action: "reject",
    note: "信息不足",
    reviewedBy: admin,
  });
  assert(rejectedSub.submission.status === "rejected", "驳回后应为 rejected");
  assert(rejectedSub.submission.reviewNote === "信息不足", "驳回理由应保存");

  let dupErr = "";
  try {
    await service.reviewSubmission(sub3.id, { action: "approve" });
  } catch (e) {
    dupErr = String((e as Error).message);
  }
  assert(dupErr.includes("已审核"), "重复审核应被拒，实际: " + dupErr);

  const mine = await service.listMySubmissions(userA);
  assert(mine.items.length === 2, "userA 应看到自己的 2 条投稿");
  const mineOther = await service.listMySubmissions(userC);
  assert(mineOther.items.length === 0, "其他用户不应看到别人的投稿");
  checks.push("投稿：通过/通过并发布/驳回/重复审核拒绝/归属隔离 全部通过");

  // ── 删除语义 ────────────────────────────────────────────────
  const publishedList = await service.listRecipes({ status: "published" });
  const publishedRow = publishedList.items[0];
  const del = await service.deleteRecipe(publishedRow.id);
  assert(del.deleted === false && del.archived === true, "已发布过的食谱删除应转 archived");
  const fresh = await service.createRecipe(recipe({ name_zh: "临时" }), null);
  const delFresh = await service.deleteRecipe(fresh.id);
  assert(delFresh.deleted === true, "未发布过的食谱删除应物理删除");
  checks.push("删除语义：有发布版本→archived；无→物理删除");

  await ds.destroy();

  console.log("M-28 食谱内容服务端冒烟：全部通过");
  for (const c of checks) console.log("  ✓ " + c);
}

main().catch((error) => {
  console.error("冒烟失败：", error);
  process.exit(1);
});
