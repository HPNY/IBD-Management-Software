/**
 * R14-14：用药变更史（七类）+ 用药监测清单 服务端验收。
 * 运行: pnpm --filter @ibd/api smoke:medication-history
 *
 * 覆盖：
 * 1) 迁移 DDL 可在 pg-mem 执行（建表/索引/列默认值），down() 可回滚；
 * 2) 七类变更逐一创建成功且可区分（七键均 >= 1）；
 * 3) 非法 changeType / plannedFrequency -> 400；旧编码映射到七类并留档 legacyCode；
 * 4) 列表按 appUserId 隔离（B 用户读不到 A 的行，越权 id 一律 404）；
 * 5) 列表倒序 + drug/type 过滤；更新（PATCH 语义）落库并可回读。
 */
import "reflect-metadata";
import { randomUUID } from "node:crypto";
import { NotFoundException } from "@nestjs/common";
import { newDb, DataType } from "pg-mem";
import { DataSource } from "typeorm";
import { entities, MedicationChangeEntity, MonitoringItemEntity } from "../src/database/entities";
import { AddMedicationHistory1728000000000 } from "../src/database/migrations/1728000000000-AddMedicationHistory";
import { MedicationHistoryService } from "../src/modules/medication-history/medication-history.service";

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

/** 迁移 DDL 可执行 + 可回滚（与 smoke:migration 同口径，无 Docker 时的替代验收）。 */
async function verifyMigration() {
  const db = await newPgMem();
  const ds: DataSource = await db.adapters.createTypeormDataSource({
    type: "postgres",
    synchronize: false,
  });
  await ds.initialize();
  const runner = ds.createQueryRunner();
  const migration = new AddMedicationHistory1728000000000();
  await migration.up(runner);

  const tables = (await runner.query(
    "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public' ORDER BY table_name",
  )) as Array<{ table_name: string }>;
  const names = tables.map((t) => t.table_name);
  assert(names.includes("medication_changes"), "medication_changes table missing");
  assert(names.includes("monitoring_items"), "monitoring_items table missing");

  const freqCols = (await runner.query(
    "SELECT column_name FROM information_schema.columns WHERE table_name = 'monitoring_items'",
  )) as Array<{ column_name: string }>;
  const freqNames = freqCols.map((c) => c.column_name);
  for (const required of [
    "appUserId",
    "drug",
    "item",
    "plannedFrequency",
    "lastDate",
    "reviewed",
  ]) {
    assert(freqNames.includes(required), "monitoring_items." + required + " missing");
  }
  const changeCols = (await runner.query(
    "SELECT column_name FROM information_schema.columns WHERE table_name = 'medication_changes'",
  )) as Array<{ column_name: string }>;
  const changeColNames = changeCols.map((c) => c.column_name);
  for (const required of ["appUserId", "changeDate", "drug", "changeType", "legacyCode"]) {
    assert(changeColNames.includes(required), "medication_changes." + required + " missing");
  }
  // pg-mem 不支持 pg_indexes 视图，改用「重复建同名索引必须失败」做功能探针。
  const indexProbes: Array<[string, string]> = [
    [
      "medication_changes",
      'CREATE INDEX "IDX_medication_changes_drug" ON "medication_changes" ("drug")',
    ],
    [
      "monitoring_items",
      'CREATE INDEX "IDX_monitoring_items_user_drug" ON "monitoring_items" ("appUserId", "drug", "item")',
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
    'INSERT INTO medication_changes (id, "appUserId", "changeDate", drug, "changeType") VALUES ($1, $2, $3, $4, $5)',
    [probeId, randomUUID(), "2026-04-01", "阿达木单抗", "dose_change"],
  );
  const probe = (await runner.query(
    'SELECT drug, "changeType" FROM medication_changes WHERE id = $1',
    [probeId],
  )) as Array<{ drug: string; changeType: string }>;
  assert(probe.length === 1, "migration insert probe failed");
  assert(probe[0].changeType === "dose_change", "probe changeType lost");

  // 列默认值用功能探针校验（pg-mem 的 information_schema 不填 column_default）。
  const itemProbeId = randomUUID();
  const itemProbeUser = randomUUID();
  await runner.query(
    'INSERT INTO monitoring_items (id, "appUserId", drug, item) VALUES ($1, $2, $3, $4)',
    [itemProbeId, itemProbeUser, "阿达木单抗", "血常规"],
  );
  const itemProbe = (await runner.query(
    'SELECT "plannedFrequency", reviewed FROM monitoring_items WHERE id = $1',
    [itemProbeId],
  )) as Array<{ plannedFrequency: string; reviewed: boolean }>;
  assert(itemProbe.length === 1, "monitoring_items insert probe failed");
  assert(
    itemProbe[0].plannedFrequency === "as_directed",
    "plannedFrequency default must be as_directed, got " + String(itemProbe[0].plannedFrequency),
  );
  assert(itemProbe[0].reviewed === false, "reviewed default must be false");

  await migration.down(runner);
  const afterDown = (await runner.query(
    "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public'",
  )) as Array<{ table_name: string }>;
  const afterNames = afterDown.map((t) => t.table_name);
  assert(!afterNames.includes("medication_changes"), "down() left medication_changes behind");
  assert(!afterNames.includes("monitoring_items"), "down() left monitoring_items behind");

  await runner.release();
  await ds.destroy();
  return {
    tables: names.filter((n) => n.indexOf("medication") >= 0 || n.indexOf("monitoring") >= 0),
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
  const changes = ds.getRepository(MedicationChangeEntity);
  const items = ds.getRepository(MonitoringItemEntity);

  // pg-mem 会在多次 INSERT 间复用 uuid 默认值，测试侧显式补 id；生产路径仍由数据库生成。
  for (const repo of [users, changes, items]) {
    const rawCreate = repo.create.bind(repo);
    (repo as unknown as { create: typeof repo.create }).create = ((qb?: unknown) => {
      const entity = rawCreate(qb as never);
      if (!entity.id) entity.id = randomUUID();
      return entity;
    }) as typeof repo.create;
  }

  const svc = new MedicationHistoryService(changes, items);
  const userA = await users.save(users.create({ phone: "mh-a" }));
  const userB = await users.save(users.create({ phone: "mh-b" }));
  const a = userA.id;
  const b = userB.id;

  // 1) 七类逐一创建成功（七类可区分）
  const seven = [
    "start",
    "stop",
    "dose_change",
    "route_change",
    "frequency_change",
    "hold",
    "resume",
  ] as const;
  const created = [];
  for (let i = 0; i < seven.length; i += 1) {
    created.push(
      await svc.createChange(a, {
        changeDate: "2026-04-0" + String(i + 1),
        drug: i % 2 === 0 ? "阿达木单抗" : "乌帕替尼",
        changeType: seven[i],
        beforeText: i === 2 ? "40mg 每 2 周" : undefined,
        afterText: i === 2 ? "40mg 每周" : undefined,
        reason: i === 1 ? "不良反应" : undefined,
        source: "patient_record",
        note: " 变更 #" + String(i) + " ",
      }),
    );
  }
  const codes = new Set(created.map((c) => c.changeType));
  assert(codes.size === 7, "expected 7 distinct change types, got " + String(codes.size));
  assert(created[0].note === "变更 #0", "note not trimmed");
  assert(created[0].beforeText === null, "empty beforeText must be NULL");

  // 2) 非法枚举 -> 400（不落库）
  let typeRejected = "";
  try {
    await svc.createChange(a, {
      changeDate: "2026-04-09",
      drug: "阿达木单抗",
      changeType: "unknown",
    });
  } catch (err) {
    typeRejected = String((err as Error).message);
  }
  assert(typeRejected.indexOf("changeType") >= 0, "unknown changeType must be rejected");
  assert((await changes.count()) === 7, "rejected change must not be stored");
  let dateRejected = "";
  try {
    await svc.createChange(a, { changeDate: "2026/04/09", drug: "x", changeType: "start" });
  } catch (err) {
    dateRejected = String((err as Error).message);
  }
  assert(dateRejected.indexOf("changeDate") >= 0, "bad changeDate must be rejected");

  // 3) 旧编码映射到七类 + legacyCode 留档
  const legacy = await svc.createChange(a, {
    changeDate: "2026-04-10",
    drug: "阿达木单抗",
    changeType: "adjust",
  });
  assert(legacy.changeType === "dose_change", "legacy adjust must map to dose_change");
  assert(legacy.legacyCode === "adjust", "legacy code not preserved");

  // 4) 列表倒序 + type/drug 过滤
  const list = await svc.listChanges(a);
  assert(list.length === 8, "expected 8 changes, got " + String(list.length));
  assert(list[0].changeDate === "2026-04-10", "expected DESC order, got " + list[0].changeDate);
  const onlyStop = await svc.listChanges(a, { type: "stop" });
  assert(onlyStop.length === 1 && onlyStop[0].changeType === "stop", "type filter failed");
  const onlyDrug = await svc.listChanges(a, { drug: "乌帕替尼" });
  assert(onlyDrug.length === 3, "drug filter expected 3, got " + String(onlyDrug.length));
  let filterRejected = "";
  try {
    await svc.listChanges(a, { type: "bogus" });
  } catch (err) {
    filterRejected = String((err as Error).message);
  }
  assert(filterRejected.indexOf("changeType") >= 0, "bogus type filter must be rejected");

  // 5) 用户隔离：B 读不到 A 的行，越权 id 一律 404
  assert((await svc.listChanges(b)).length === 0, "user B must not see user A changes");
  const target = created[0];
  let crossGet = "";
  try {
    await svc.getChange(b, target.id);
  } catch (err) {
    crossGet = err instanceof NotFoundException ? "404" : String(err);
  }
  assert(crossGet === "404", "cross-user get must be 404, got " + crossGet);
  let crossPatch = "";
  try {
    await svc.updateChange(b, target.id, { note: "越权" });
  } catch (err) {
    crossPatch = err instanceof NotFoundException ? "404" : String(err);
  }
  assert(crossPatch === "404", "cross-user patch must be 404, got " + crossPatch);
  assert((await svc.getChange(a, target.id)).note === "变更 #0", "cross-user patch leaked");

  // 6) 更新（PATCH 语义）+ 回读
  const updated = await svc.updateChange(a, target.id, {
    reason: "医嘱调整",
    changeDate: "2026-05-01",
    afterText: "  60mg 每周  ",
  });
  assert(updated.reason === "医嘱调整", "reason not updated");
  assert(updated.changeDate === "2026-05-01", "changeDate not updated");
  assert(updated.afterText === "60mg 每周", "afterText not trimmed");
  assert(updated.appUserId === a, "appUserId must not change on update");
  const reread = await svc.getChange(a, target.id);
  assert(
    reread.reason === "医嘱调整" && reread.changeDate === "2026-05-01",
    "update not persisted",
  );
  const reordered = await svc.listChanges(a);
  assert(reordered[0].id === target.id, "updated changeDate must reorder the list");

  // 7) 监测清单：默认频率 / 归一 / 非法 400 / 隔离 / 更新
  const itemDefault = await svc.createItem(a, { drug: "阿达木单抗", item: "血常规" });
  assert(itemDefault.plannedFrequency === "as_directed", "default frequency must be as_directed");
  const itemP1m = await svc.createItem(a, {
    drug: "阿达木单抗",
    item: "肝功能",
    plannedFrequency: "p-1m",
    lastDate: "2026-03-01",
    lastResult: "ALT 32 U/L",
    note: "  稳定  ",
  });
  assert(itemP1m.plannedFrequency === "P1M", "p-1m must normalize to P1M");
  assert(itemP1m.note === "稳定", "note not trimmed");
  const itemPerInjection = await svc.createItem(a, {
    drug: "乌帕替尼",
    item: "粪钙卫蛋白",
    plannedFrequency: "per_injection",
  });
  assert(itemPerInjection.plannedFrequency === "per_injection", "per_injection lost");

  let freqRejected = "";
  try {
    await svc.createItem(a, { drug: "阿达木单抗", item: "肠镜", plannedFrequency: "P2M" });
  } catch (err) {
    freqRejected = String((err as Error).message);
  }
  assert(freqRejected.indexOf("plannedFrequency") >= 0, "P2M must be rejected as out-of-enum");
  assert((await items.count()) === 3, "rejected frequency must not be stored");
  let lastDateRejected = "";
  try {
    await svc.createItem(a, { drug: "x", item: "y", lastDate: "01/02/2026" });
  } catch (err) {
    lastDateRejected = String((err as Error).message);
  }
  assert(lastDateRejected.indexOf("lastDate") >= 0, "bad lastDate must be rejected");

  const itemList = await svc.listItems(a);
  assert(itemList.length === 3, "expected 3 items, got " + String(itemList.length));
  assert((await svc.listItems(a, { drug: "乌帕替尼" })).length === 1, "item drug filter failed");
  assert((await svc.listItems(b)).length === 0, "user B must not see user A items");
  let crossItem = "";
  try {
    await svc.updateItem(b, itemDefault.id, { lastResult: "越权" });
  } catch (err) {
    crossItem = err instanceof NotFoundException ? "404" : String(err);
  }
  assert(crossItem === "404", "cross-user item update must be 404, got " + crossItem);

  const itemUpdated = await svc.updateItem(a, itemDefault.id, {
    lastDate: "2026-04-02",
    lastResult: "Hb 128 g/L",
    reviewed: true,
    plannedFrequency: "P3M",
  });
  assert(itemUpdated.reviewed === true, "reviewed flag not updated");
  assert(itemUpdated.plannedFrequency === "P3M", "frequency not updated");
  assert(itemUpdated.lastDate === "2026-04-02", "lastDate not updated");
  const itemReread = await svc.getItem(a, itemDefault.id);
  assert(
    itemReread.lastResult === "Hb 128 g/L" && itemReread.reviewed === true,
    "item update lost",
  );

  console.log(
    JSON.stringify(
      {
        ok: true,
        migration: migrationInfo,
        changeTypes: Array.from(codes),
        changesForUserA: await changes.count(),
        changesForUserB: (await svc.listChanges(b)).length,
        itemsForUserA: await items.count(),
        itemsForUserB: (await svc.listItems(b)).length,
        legacyMapping: legacy.legacyCode + " -> " + legacy.changeType,
        invalidChangeType: typeRejected.slice(0, 60),
        invalidFrequency: freqRejected.slice(0, 60),
        crossUserGet: crossGet,
        crossUserPatch: crossPatch,
        crossUserItemUpdate: crossItem,
        firstItemId: itemDefault.id,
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
