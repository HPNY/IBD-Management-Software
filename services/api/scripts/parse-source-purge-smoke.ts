/**
 * B4 / P0-5 验收：解析原件兜底 sweep 的行为矩阵。
 * 运行：pnpm --filter @ibd/api smoke:parse-source-purge
 *
 * 覆盖（对应 B4-决策.md 裁定 2/6）：
 * 1) 只扫 done/failed —— queued / running / awaiting_review 一律不动（裁定 6：删排队中的
 *    原件会让补跑必然 FileNotFoundError）；
 * 2) 跳过 retainSource=true（用户明确要求永久保留）；
 * 3) 未超保留期（updatedAt >= now-24h）不动；
 * 4) sourceDeleted 已 true 的不重复扫（幂等）；
 * 5) inline:// 无云端对象：不调用 storage.delete，但 sourceDeleted 置 true；
 * 6) 删除失败：failed+1 且 sourceDeleted 保持 false（否则 sweep 永远跳过、原件残留），
 *    修好存储后下一轮能补删；
 * 7) 防重入：上一轮未结束时第二轮直接返回全 0。
 */
import "reflect-metadata";
import { randomUUID } from "node:crypto";
import { newDb, DataType } from "pg-mem";
import { DataSource } from "typeorm";
import { ParseJobEntity, entities } from "../src/database/entities";
import { ParseSourceSweepService } from "../src/modules/parse/parse-source-sweep.service";
import type { StorageService } from "../src/storage/storage.service";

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

const NOW = new Date("2026-12-22T12:00:00.000Z");
const OLD = new Date(NOW.getTime() - 25 * 3_600_000); // 超 24h 保留期
const FRESH = new Date(NOW.getTime() - 1 * 3_600_000); // 未超期

async function main() {
  const db = await newPgMem();
  const ds: DataSource = await db.adapters.createTypeormDataSource({
    type: "postgres",
    entities,
    synchronize: true,
  });
  await ds.initialize();

  const users = ds.getRepository(entities.find((e) => e.name === "UserEntity")!);
  const patients = ds.getRepository(entities.find((e) => e.name === "PatientEntity")!);
  const jobs = ds.getRepository(ParseJobEntity);

  // pg-mem 会在多次 INSERT 间复用 uuid 默认值，测试侧显式补 id；生产路径仍由数据库生成。
  for (const repo of [users, patients, jobs]) {
    const rawCreate = repo.create.bind(repo);
    (repo as unknown as { create: typeof repo.create }).create = ((qb?: unknown) => {
      const entity = rawCreate(qb as never);
      if (!entity.id) entity.id = randomUUID();
      return entity;
    }) as typeof repo.create;
  }

  const user = await users.save(users.create({ phone: "sweep-1" }));
  const patient = await patients.save(
    patients.create({
      userId: user.id,
      name: "Sweep Patient",
      sex: "male",
      birthDate: "1980-01-01",
      diagnosisDate: "2020-01-01",
      ibdType: "crohns",
      caseNumber: null,
    }),
  );

  // 存储桩：记录被删的 key，可指定某些 key 必失败。
  const deleted: string[] = [];
  const failKeys = new Set<string>();
  const storage = {
    async delete(objectKey: string): Promise<void> {
      if (failKeys.has(objectKey)) throw new Error("delete boom: " + objectKey);
      deleted.push(objectKey);
    },
  } as unknown as StorageService;

  const svc = new ParseSourceSweepService(jobs, storage);

  const cases: Array<{
    key: string;
    objectKey?: string;
    status: ParseJobEntity["status"];
    sourceDeleted?: boolean;
    retainSource?: boolean;
    updatedAt: Date;
  }> = [
    { key: "old-done", status: "done", updatedAt: OLD },
    { key: "old-failed", status: "failed", updatedAt: OLD },
    { key: "old-queued", status: "queued", updatedAt: OLD },
    { key: "old-running", status: "running", updatedAt: OLD },
    { key: "old-awaiting", status: "awaiting_review", updatedAt: OLD },
    { key: "old-retained", status: "done", retainSource: true, updatedAt: OLD },
    { key: "old-inline", objectKey: "inline://" + randomUUID(), status: "done", updatedAt: OLD },
    { key: "fresh-done", status: "done", updatedAt: FRESH },
    { key: "already-deleted", status: "done", sourceDeleted: true, updatedAt: OLD },
    { key: "failing", objectKey: "boom-key", status: "done", updatedAt: OLD },
  ];

  const seeded: Record<string, ParseJobEntity> = {};
  for (const c of cases) {
    const objectKey = c.objectKey ?? "parse/" + c.key + ".pdf";
    const row = await jobs.save(
      jobs.create({
        patientId: patient.id,
        objectKey,
        hospitalHint: null,
        reportType: null,
        reportDate: null,
        status: c.status,
        skillVersionId: null,
        engine: null,
        items: null,
        confirmedItems: null,
        confirmedAt: null,
        labResultId: null,
        error: null,
        sourceDeleted: c.sourceDeleted ?? false,
        retainSource: c.retainSource ?? false,
        createdAt: OLD,
        updatedAt: c.updatedAt,
      }),
    );
    seeded[c.key] = row;
  }
  failKeys.add("boom-key");

  const round1 = await svc.sweepOnce(NOW);

  // 1) 只有 old-done / old-failed / old-inline 该被删
  const expectDeleted = [seeded["old-done"].objectKey, seeded["old-failed"].objectKey];
  for (const key of expectDeleted) {
    assert(deleted.includes(key), "sweep must delete " + key);
  }
  assert(round1.deleted === 3, "round1 deleted must be 3, got " + round1.deleted);
  assert(round1.failed === 1, "round1 failed must be 1, got " + round1.failed);
  assert(round1.scanned === 4, "round1 scanned must be 4, got " + round1.scanned);

  // 2) queued / running / awaiting_review 绝不删（裁定 6）
  for (const key of ["old-queued", "old-running", "old-awaiting"]) {
    assert(!deleted.includes(seeded[key].objectKey), "sweep must not delete " + key);
    const row = await jobs.findOne({ where: { id: seeded[key].id } });
    assert(row!.sourceDeleted === false, key + " sourceDeleted must stay false");
  }

  // 3) retainSource=true 永不删（裁定 2）
  assert(!deleted.includes(seeded["old-retained"].objectKey), "retainSource must never be swept");
  assert(
    (await jobs.findOne({ where: { id: seeded["old-retained"].id } }))!.sourceDeleted === false,
    "retainSource sourceDeleted must stay false",
  );

  // 4) 未超保留期不动
  assert(!deleted.includes(seeded["fresh-done"].objectKey), "fresh job must not be swept");
  assert(
    (await jobs.findOne({ where: { id: seeded["fresh-done"].id } }))!.sourceDeleted === false,
    "fresh job sourceDeleted must stay false",
  );

  // 5) inline:// 不调 storage.delete，但 sourceDeleted 置 true
  assert(
    !deleted.includes(seeded["old-inline"].objectKey),
    "inline:// must not hit storage.delete",
  );
  assert(
    (await jobs.findOne({ where: { id: seeded["old-inline"].id } }))!.sourceDeleted === true,
    "inline:// job sourceDeleted must become true",
  );

  // 6) 已删过的不重复扫
  assert(
    !deleted.includes(seeded["already-deleted"].objectKey),
    "sourceDeleted=true must not be re-swept",
  );

  // 7) 删除失败：sourceDeleted 保持 false（否则 sweep 永远跳过）
  const failedRow = await jobs.findOne({ where: { id: seeded["failing"].id } });
  assert(failedRow!.sourceDeleted === false, "purge failure must keep sourceDeleted=false");

  // 8) 幂等 + 失败可补删：第二轮只剩 failing 一条（已修好存储）
  failKeys.clear();
  const round2 = await svc.sweepOnce(NOW);
  assert(round2.scanned === 1, "round2 scanned must be 1, got " + round2.scanned);
  assert(round2.deleted === 1, "round2 deleted must be 1, got " + round2.deleted);
  assert(round2.failed === 0, "round2 failed must be 0, got " + round2.failed);
  assert(
    (await jobs.findOne({ where: { id: seeded["failing"].id } }))!.sourceDeleted === true,
    "failing job must be swept on the retry round",
  );

  // 9) 防重入：上一轮没跑完时第二轮直接返回全 0
  let release: () => void = () => {};
  const gate = new Promise<void>((resolve) => {
    release = resolve;
  });
  const blocking = {
    async delete(objectKey: string): Promise<void> {
      await gate;
      deleted.push(objectKey);
    },
  } as unknown as StorageService;
  const reentrant = new ParseSourceSweepService(jobs, blocking);
  // 造一条超期数据，让第一轮真的进入 await
  await jobs.save(
    jobs.create({
      patientId: patient.id,
      objectKey: "parse/reentrant.pdf",
      hospitalHint: null,
      reportType: null,
      reportDate: null,
      status: "done",
      skillVersionId: null,
      engine: null,
      items: null,
      confirmedItems: null,
      confirmedAt: null,
      labResultId: null,
      error: null,
      sourceDeleted: false,
      retainSource: false,
      createdAt: OLD,
      updatedAt: OLD,
    }),
  );
  const first = reentrant.sweepOnce(NOW);
  await new Promise((r) => setTimeout(r, 20));
  const second = await reentrant.sweepOnce(NOW);
  assert(
    second.scanned === 0 && second.deleted === 0 && second.failed === 0,
    "re-entrant sweep must be a no-op, got " + JSON.stringify(second),
  );
  release();
  const firstResult = await first;
  assert(firstResult.scanned === 1, "first blocked sweep must scan 1, got " + firstResult.scanned);

  await ds.destroy();
  console.log("PARSE_SOURCE_PURGE_SMOKE PASS");
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
