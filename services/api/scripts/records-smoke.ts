/**
 * R14-13：就诊 / 营养 / 疫苗与感染筛查 / 心理筛查 服务端验收。
 * 运行: pnpm --filter @ibd/api smoke:records
 *
 * 覆盖：
 * 1) 迁移 DDL 可在 pg-mem 执行（建四表/索引/列默认值），down() 可回滚；
 * 2) 四组记录逐一创建成功（三值就诊类型、两值类别、BMI 派生）；
 * 3) 非法枚举 / 越界数值 / 非法日期 -> 400 且不落库；
 * 4) 列表按 appUserId 隔离（B 用户读不到 A 的行，越权 id 一律 404）；
 * 5) 列表倒序 + type/category/from/to 过滤；更新（PATCH 语义）落库并可回读。
 */
import "reflect-metadata";
import { randomUUID } from "node:crypto";
import { NotFoundException } from "@nestjs/common";
import { newDb, DataType } from "pg-mem";
import { DataSource } from "typeorm";
import {
  EncounterEntity,
  ImmunizationEntity,
  NutritionRecordEntity,
  PsychCheckEntity,
  entities,
} from "../src/database/entities";
import { AddRecordModules1728100000000 } from "../src/database/migrations/1728100000000-AddRecordModules";
import { RecordsService } from "../src/modules/records/records.service";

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

async function columnsOf(runner: { query: (sql: string) => Promise<unknown> }, table: string) {
  const rows = (await runner.query(
    "SELECT column_name FROM information_schema.columns WHERE table_name = '" + table + "'",
  )) as Array<{ column_name: string }>;
  return rows.map((r) => r.column_name);
}

/** 迁移 DDL 可执行 + 可回滚（与 smoke:migration 同口径，无 Docker 时的替代验收）。 */
async function verifyMigration() {
  const db = await newPgMem();
  const ds: DataSource = await db.adapters.createTypeormDataSource({
    type: "postgres",
    synchronize: false,
  });
  await ds.initialize();
  const runner = ds.createQueryRunner();
  const migration = new AddRecordModules1728100000000();
  await migration.up(runner);

  const tables = (await runner.query(
    "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public' ORDER BY table_name",
  )) as Array<{ table_name: string }>;
  const names = tables.map((t) => t.table_name);
  for (const required of ["encounters", "immunizations", "nutrition_records", "psych_checks"]) {
    assert(names.includes(required), required + " table missing");
  }

  const expectedColumns: Record<string, string[]> = {
    encounters: [
      "appUserId",
      "visitDate",
      "encounterType",
      "facility",
      "chiefComplaint",
      "management",
      "admittedAt",
      "dischargedAt",
      "dischargeSummaryPath",
    ],
    immunizations: ["appUserId", "recordDate", "category", "item", "doseNo", "result"],
    nutrition_records: [
      "appUserId",
      "recordDate",
      "weightKg",
      "heightCm",
      "bmi",
      "specialDiet",
      "dietStart",
      "dietEnd",
    ],
    psych_checks: ["appUserId", "checkDate", "phq2", "gad2", "workAffectedDays"],
  };
  for (const [table, required] of Object.entries(expectedColumns)) {
    const actual = await columnsOf(runner, table);
    for (const column of required) {
      assert(actual.includes(column), table + "." + column + " missing");
    }
  }

  // pg-mem 不支持 pg_indexes 视图，改用「重复建同名索引必须失败」做功能探针。
  const indexProbes: Array<[string, string]> = [
    [
      "encounters",
      'CREATE INDEX "IDX_encounters_user_visit" ON "encounters" ("appUserId", "visitDate")',
    ],
    [
      "immunizations",
      'CREATE INDEX "IDX_immunizations_user_category" ON "immunizations" ("appUserId", "category")',
    ],
    [
      "nutrition_records",
      'CREATE INDEX "IDX_nutrition_records_user_date" ON "nutrition_records" ("appUserId", "recordDate")',
    ],
    [
      "psych_checks",
      'CREATE INDEX "IDX_psych_checks_user_date" ON "psych_checks" ("appUserId", "checkDate")',
    ],
  ];
  for (const [table, ddl] of indexProbes) {
    let rejected = "";
    try {
      await runner.query(ddl);
    } catch (err) {
      rejected = String((err as Error).message);
    }
    assert(rejected !== "", "index for " + table + " must already exist after up()");
  }

  // 显式 id 插入（pg-mem 的 uuid 默认值在多次 INSERT 间会复用）。
  const probeId = randomUUID();
  await runner.query(
    'INSERT INTO encounters (id, "appUserId", "visitDate", "encounterType", "chiefComplaint") VALUES ($1, $2, $3, $4, $5)',
    [probeId, randomUUID(), "2026-04-01", "outpatient", "腹痛"],
  );
  const probe = (await runner.query(
    'SELECT "encounterType", "chiefComplaint" FROM encounters WHERE id = $1',
    [probeId],
  )) as Array<{ encounterType: string; chiefComplaint: string }>;
  assert(probe.length === 1, "migration insert probe failed");
  assert(probe[0].encounterType === "outpatient", "probe encounterType lost");

  // 列默认值用功能探针校验（pg-mem 的 information_schema 不填 column_default）。
  const itemProbeId = randomUUID();
  const itemProbeUser = randomUUID();
  await runner.query(
    'INSERT INTO immunizations (id, "appUserId", "recordDate", item) VALUES ($1, $2, $3, $4)',
    [itemProbeId, itemProbeUser, "2026-04-02", "HBV"],
  );
  const itemProbe = (await runner.query("SELECT category FROM immunizations WHERE id = $1", [
    itemProbeId,
  ])) as Array<{ category: string }>;
  assert(itemProbe.length === 1, "immunizations insert probe failed");
  assert(
    itemProbe[0].category === "vaccine",
    "category default must be vaccine, got " + String(itemProbe[0].category),
  );

  await migration.down(runner);
  const afterDown = (await runner.query(
    "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public'",
  )) as Array<{ table_name: string }>;
  const afterNames = afterDown.map((t) => t.table_name);
  for (const removed of ["encounters", "immunizations", "nutrition_records", "psych_checks"]) {
    assert(!afterNames.includes(removed), "down() left " + removed + " behind");
  }

  await runner.release();
  await ds.destroy();
  const recordTables = ["encounters", "immunizations", "nutrition_records", "psych_checks"];
  return {
    tables: names.filter((n) => recordTables.includes(n)),
    indexProbes: indexProbes.length,
  };
}

async function main() {
  const migrationInfo = await verifyMigration();

  const db = await newPgMem();
  const ds: DataSource = await db.adapters.createTypeormDataSource({
    type: "postgres",
    entities,
    synchronize: true,
  });
  await ds.initialize();

  const users = ds.getRepository(entities.find((e) => e.name === "UserEntity")!);
  const encounters = ds.getRepository(EncounterEntity);
  const immunizations = ds.getRepository(ImmunizationEntity);
  const nutrition = ds.getRepository(NutritionRecordEntity);
  const psych = ds.getRepository(PsychCheckEntity);

  // pg-mem 会在多次 INSERT 间复用 uuid 默认值，测试侧显式补 id；生产路径仍由数据库生成。
  for (const repo of [users, encounters, immunizations, nutrition, psych]) {
    const rawCreate = repo.create.bind(repo);
    (repo as unknown as { create: typeof repo.create }).create = ((qb?: unknown) => {
      const entity = rawCreate(qb as never);
      if (!entity.id) entity.id = randomUUID();
      return entity;
    }) as typeof repo.create;
  }

  const svc = new RecordsService(encounters, immunizations, nutrition, psych);
  const userA = await users.save(users.create({ phone: "rec-a" }));
  const userB = await users.save(users.create({ phone: "rec-b" }));
  const a = userA.id;
  const b = userB.id;

  // 1) 就诊：三值均可创建；空壳（无主诉且无处理）拒绝
  const visitTypes = ["outpatient", "inpatient", "emergency"] as const;
  const visits = [];
  for (let i = 0; i < visitTypes.length; i += 1) {
    visits.push(
      await svc.createEncounter(a, {
        visitDate: "2026-04-0" + String(i + 1),
        encounterType: visitTypes[i],
        facility: " 市一院 ",
        department: "消化内科",
        doctor: "张医生",
        chiefComplaint: i === 0 ? "腹痛 3 天" : undefined,
        management: i === 0 ? undefined : "收住院",
        admittedAt: visitTypes[i] === "inpatient" ? "2026-04-02" : undefined,
        dischargedAt: visitTypes[i] === "inpatient" ? "2026-04-06" : undefined,
        admissionNo: visitTypes[i] === "inpatient" ? "ZY20260402" : undefined,
        dischargeSummaryPath: visitTypes[i] === "inpatient" ? "/tmp/discharge.pdf" : undefined,
        note: "  复诊  ",
      }),
    );
  }
  assert(
    new Set(visits.map((v) => v.encounterType)).size === 3,
    "three visit types must be distinct",
  );
  assert(visits[0].facility === "市一院", "facility not trimmed");
  assert(visits[0].management === null, "empty management must be NULL");
  assert(visits[1].admittedAt === "2026-04-02", "admittedAt lost");
  let shellRejected = "";
  try {
    await svc.createEncounter(a, { visitDate: "2026-04-09", encounterType: "outpatient" });
  } catch (err) {
    shellRejected = String((err as Error).message);
  }
  assert(shellRejected.indexOf("chiefComplaint") >= 0, "empty encounter must be rejected");
  let typeRejected = "";
  try {
    await svc.createEncounter(a, {
      visitDate: "2026-04-09",
      encounterType: "telehealth",
      chiefComplaint: "x",
    });
  } catch (err) {
    typeRejected = String((err as Error).message);
  }
  assert(typeRejected.indexOf("encounterType") >= 0, "unknown encounterType must be rejected");
  assert((await encounters.count()) === 3, "rejected encounter must not be stored");
  let visitDateRejected = "";
  try {
    await svc.createEncounter(a, {
      visitDate: "2026/04/09",
      encounterType: "outpatient",
      chiefComplaint: "x",
    });
  } catch (err) {
    visitDateRejected = String((err as Error).message);
  }
  assert(visitDateRejected.indexOf("visitDate") >= 0, "bad visitDate must be rejected");

  // 2) 就诊：倒序 + type/from/to 过滤
  const visitList = await svc.listEncounters(a);
  assert(visitList.length === 3, "expected 3 encounters, got " + String(visitList.length));
  assert(
    visitList[0].visitDate === "2026-04-03",
    "expected DESC order, got " + visitList[0].visitDate,
  );
  assert((await svc.listEncounters(a, { type: "inpatient" })).length === 1, "type filter failed");
  assert(
    (await svc.listEncounters(a, { from: "2026-04-02", to: "2026-04-03" })).length === 2,
    "from/to filter failed",
  );
  let filterRejected = "";
  try {
    await svc.listEncounters(a, { type: "bogus" });
  } catch (err) {
    filterRejected = String((err as Error).message);
  }
  assert(filterRejected.indexOf("encounterType") >= 0, "bogus type filter must be rejected");
  let rangeRejected = "";
  try {
    await svc.listEncounters(a, { from: "2026-04-05", to: "2026-04-01" });
  } catch (err) {
    rangeRejected = String((err as Error).message);
  }
  assert(rangeRejected.indexOf("from") >= 0, "inverted range must be rejected");

  // 3) 疫苗 / 感染筛查：两值 + 默认值 + item 必填
  const hbv = await svc.createImmunization(a, {
    recordDate: "2026-03-01",
    item: "HBV 表面抗体",
    result: "阳性",
  });
  assert(hbv.category === "vaccine", "default category must be vaccine");
  const igra = await svc.createImmunization(a, {
    recordDate: "2026-03-05",
    category: "screening",
    item: "结核 IGRA",
    result: "阴性",
    note: "  术前筛查  ",
  });
  assert(igra.category === "screening", "screening category lost");
  assert(igra.note === "术前筛查", "note not trimmed");
  const flu = await svc.createImmunization(a, {
    recordDate: "2026-03-02",
    category: "vaccine",
    item: "流感疫苗",
    doseNo: 1,
  });
  assert(flu.doseNo === 1, "doseNo lost");
  assert(hbv.doseNo === null, "missing doseNo must be NULL, not 0");
  let categoryRejected = "";
  try {
    await svc.createImmunization(a, { recordDate: "2026-03-09", item: "x", category: "booster" });
  } catch (err) {
    categoryRejected = String((err as Error).message);
  }
  assert(categoryRejected.indexOf("category") >= 0, "unknown category must be rejected");
  assert((await immunizations.count()) === 3, "rejected immunization must not be stored");
  let itemRejected = "";
  try {
    await svc.createImmunization(a, { recordDate: "2026-03-09", item: "   " });
  } catch (err) {
    itemRejected = String((err as Error).message);
  }
  assert(itemRejected.indexOf("item") >= 0, "empty item must be rejected");
  let doseRejected = "";
  try {
    await svc.createImmunization(a, { recordDate: "2026-03-09", item: "x", doseNo: 0 });
  } catch (err) {
    doseRejected = String((err as Error).message);
  }
  assert(doseRejected.indexOf("doseNo") >= 0, "doseNo 0 must be rejected");

  const immunizationList = await svc.listImmunizations(a);
  assert(
    immunizationList.length === 3 && immunizationList[0].recordDate === "2026-03-05",
    "immunization list order failed",
  );
  assert(
    (await svc.listImmunizations(a, { category: "screening" })).length === 1,
    "category filter failed",
  );
  let catFilterRejected = "";
  try {
    await svc.listImmunizations(a, { category: "bogus" });
  } catch (err) {
    catFilterRejected = String((err as Error).message);
  }
  assert(catFilterRejected.indexOf("category") >= 0, "bogus category filter must be rejected");

  // 4) 营养：BMI 派生 / 缺身高留空 / 区间校验 / dietEnd 不得早于 dietStart
  const withHeight = await svc.createNutritionRecord(a, {
    recordDate: "2026-02-01",
    weightKg: 60,
    heightCm: 170,
    specialDiet: "低渣饮食",
    dietStart: "2026-02-01",
    note: "  起始  ",
  });
  assert(withHeight.bmi === 20.76, "BMI must be derived, got " + String(withHeight.bmi));
  assert(withHeight.note === "起始", "note not trimmed");
  const noHeight = await svc.createNutritionRecord(a, {
    recordDate: "2026-02-10",
    weightKg: 58.5,
    specialDiet: "  ",
  });
  assert(noHeight.bmi === null, "BMI must stay NULL without height");
  assert(noHeight.specialDiet === null, "blank specialDiet must be NULL");
  const explicitBmi = await svc.createNutritionRecord(a, {
    recordDate: "2026-02-15",
    bmi: 22.4,
  });
  assert(explicitBmi.bmi === 22.4, "explicit bmi lost");
  let weightRejected = "";
  try {
    await svc.createNutritionRecord(a, { recordDate: "2026-02-20", weightKg: 501 });
  } catch (err) {
    weightRejected = String((err as Error).message);
  }
  assert(weightRejected.indexOf("weightKg") >= 0, "weightKg 501 must be rejected");
  let heightRejected = "";
  try {
    await svc.createNutritionRecord(a, { recordDate: "2026-02-20", heightCm: 49 });
  } catch (err) {
    heightRejected = String((err as Error).message);
  }
  assert(heightRejected.indexOf("heightCm") >= 0, "heightCm 49 must be rejected");
  let dietRejected = "";
  try {
    await svc.createNutritionRecord(a, {
      recordDate: "2026-02-20",
      dietStart: "2026-03-01",
      dietEnd: "2026-02-01",
    });
  } catch (err) {
    dietRejected = String((err as Error).message);
  }
  assert(dietRejected.indexOf("dietEnd") >= 0, "dietEnd before dietStart must be rejected");
  assert((await nutrition.count()) === 3, "rejected nutrition record must not be stored");
  const nutritionList = await svc.listNutritionRecords(a, { from: "2026-02-05" });
  assert(nutritionList.length === 2, "from filter failed, got " + String(nutritionList.length));
  assert(nutritionList[0].recordDate === "2026-02-15", "nutrition list must be DESC by recordDate");

  // 5) 心理：量程 0-6 / 0-31，越界 400，三项全空 400
  const psychRow = await svc.createPsychCheck(a, {
    checkDate: "2026-01-10",
    phq2: 4,
    gad2: 2,
    workAffectedDays: 5,
    note: "  复评  ",
  });
  assert(psychRow.phq2 === 4 && psychRow.gad2 === 2, "psych scores lost");
  assert(psychRow.workAffectedDays === 5, "workAffectedDays lost");
  assert(psychRow.note === "复评", "note not trimmed");
  const psychOnlyDays = await svc.createPsychCheck(a, {
    checkDate: "2026-01-20",
    workAffectedDays: 31,
  });
  assert(psychOnlyDays.phq2 === null, "missing phq2 must be NULL");
  const psychZero = await svc.createPsychCheck(a, { checkDate: "2026-01-25", phq2: 0, gad2: 0 });
  assert(psychZero.phq2 === 0, "zero score must be stored, not treated as empty");
  let phqRejected = "";
  try {
    await svc.createPsychCheck(a, { checkDate: "2026-01-30", phq2: 7 });
  } catch (err) {
    phqRejected = String((err as Error).message);
  }
  assert(phqRejected.indexOf("phq2") >= 0, "phq2 7 must be rejected");
  let daysRejected = "";
  try {
    await svc.createPsychCheck(a, { checkDate: "2026-01-30", workAffectedDays: 32 });
  } catch (err) {
    daysRejected = String((err as Error).message);
  }
  assert(daysRejected.indexOf("workAffectedDays") >= 0, "workAffectedDays 32 must be rejected");
  let emptyRejected = "";
  try {
    await svc.createPsychCheck(a, { checkDate: "2026-01-30" });
  } catch (err) {
    emptyRejected = String((err as Error).message);
  }
  assert(emptyRejected.indexOf("phq2") >= 0, "all-empty psych check must be rejected");
  assert((await psych.count()) === 3, "rejected psych check must not be stored");
  const psychList = await svc.listPsychChecks(a);
  assert(psychList.length === 3 && psychList[0].checkDate === "2026-01-25", "psych order failed");

  // 6) 用户隔离：B 读不到 A 的行，越权 get/patch 一律 404
  assert((await svc.listEncounters(b)).length === 0, "user B must not see user A encounters");
  assert((await svc.listImmunizations(b)).length === 0, "user B must not see user A immunizations");
  assert((await svc.listNutritionRecords(b)).length === 0, "user B must not see user A nutrition");
  assert((await svc.listPsychChecks(b)).length === 0, "user B must not see user A psych checks");

  const crossChecks: Array<[string, () => Promise<unknown>]> = [
    ["encounterGet", () => svc.getEncounter(b, visits[0].id)],
    ["encounterPatch", () => svc.updateEncounter(b, visits[0].id, { note: "越权" })],
    ["immunizationGet", () => svc.getImmunization(b, hbv.id)],
    ["immunizationPatch", () => svc.updateImmunization(b, hbv.id, { note: "越权" })],
    ["nutritionGet", () => svc.getNutritionRecord(b, withHeight.id)],
    ["nutritionPatch", () => svc.updateNutritionRecord(b, withHeight.id, { note: "越权" })],
    ["psychGet", () => svc.getPsychCheck(b, psychRow.id)],
    ["psychPatch", () => svc.updatePsychCheck(b, psychRow.id, { note: "越权" })],
  ];
  const crossResults: Record<string, string> = {};
  for (const [label, run] of crossChecks) {
    let outcome = "ok";
    try {
      await run();
    } catch (err) {
      outcome = err instanceof NotFoundException ? "404" : String(err);
    }
    crossResults[label] = outcome;
    assert(outcome === "404", "cross-user " + label + " must be 404, got " + outcome);
  }
  assert((await svc.getEncounter(a, visits[0].id)).note === "复诊", "cross-user patch leaked");
  assert(
    (await svc.getPsychCheck(a, psychRow.id)).note === "复评",
    "cross-user psych patch leaked",
  );

  // 7) 更新（PATCH 语义）+ 回读
  const updatedVisit = await svc.updateEncounter(a, visits[0].id, {
    visitDate: "2026-05-01",
    encounterType: "emergency",
    management: " 留观  ",
    note: "",
  });
  assert(updatedVisit.encounterType === "emergency", "encounterType not updated");
  assert(updatedVisit.visitDate === "2026-05-01", "visitDate not updated");
  assert(updatedVisit.management === "留观", "management not trimmed");
  assert(updatedVisit.note === null, "empty note must become NULL");
  assert(updatedVisit.appUserId === a, "appUserId must not change on update");
  const rereadVisit = await svc.getEncounter(a, visits[0].id);
  assert(rereadVisit.encounterType === "emergency", "visit update not persisted");
  assert(
    (await svc.listEncounters(a))[0].id === visits[0].id,
    "updated visitDate must reorder the list",
  );
  let badPatch = "";
  try {
    await svc.updateEncounter(a, visits[0].id, { encounterType: "telehealth" });
  } catch (err) {
    badPatch = String((err as Error).message);
  }
  assert(badPatch.indexOf("encounterType") >= 0, "invalid patch value must be rejected");
  assert(
    (await svc.getEncounter(a, visits[0].id)).encounterType === "emergency",
    "rejected patch must not be stored",
  );

  const updatedNutrition = await svc.updateNutritionRecord(a, withHeight.id, { weightKg: 62 });
  assert(updatedNutrition.weightKg === 62, "weightKg not updated");
  assert(
    updatedNutrition.bmi === 21.45,
    "BMI must be re-derived on weight change, got " + String(updatedNutrition.bmi),
  );
  const updatedPsych = await svc.updatePsychCheck(a, psychRow.id, { workAffectedDays: 0 });
  assert(updatedPsych.workAffectedDays === 0, "workAffectedDays 0 must be stored");

  console.log(
    JSON.stringify(
      {
        ok: true,
        migration: migrationInfo,
        visitTypes: Array.from(new Set(visits.map((v) => v.encounterType))),
        encountersForUserA: await encounters.count(),
        immunizationsForUserA: await immunizations.count(),
        nutritionForUserA: await nutrition.count(),
        psychForUserA: await psych.count(),
        userBVisible: {
          encounters: (await svc.listEncounters(b)).length,
          immunizations: (await svc.listImmunizations(b)).length,
          nutrition: (await svc.listNutritionRecords(b)).length,
          psych: (await svc.listPsychChecks(b)).length,
        },
        derivedBmi: { withHeight: withHeight.bmi, withoutHeight: noHeight.bmi },
        invalidEncounterType: typeRejected.slice(0, 60),
        invalidCategory: categoryRejected.slice(0, 60),
        invalidPhq2: phqRejected.slice(0, 60),
        invalidWorkAffectedDays: daysRejected.slice(0, 60),
        invalidWeightKg: weightRejected.slice(0, 60),
        crossUser: crossResults,
      },
      null,
      2,
    ),
  );
  await ds.destroy();
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
