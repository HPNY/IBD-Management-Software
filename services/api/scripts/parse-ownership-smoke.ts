/**
 * B5 / P0-6：解析任务归属校验（防 IDOR）。
 * 运行: pnpm --filter @ibd/api smoke:parse-ownership
 *
 * 覆盖（B5-决策.md U1：复用 PatientService.resolveOwnedPatientId）：
 * 1) GET /parse/jobs?patientId=<他人>  → 404（修复前会返回他人任务列表）；
 * 2) POST /parse/jobs {patientId:<他人>} → 404 且不落库（修复前会以他人 patientId 建任务）；
 * 3) 本人 patientId / 不传 patientId → 正常；
 * 4) GET /parse/jobs/:id 跨用户 → 404（既有 getForUser 行为不回归）。
 */
import "reflect-metadata";
import { randomUUID } from "node:crypto";
import { newDb, DataType } from "pg-mem";
import { DataSource } from "typeorm";
import type { Queue } from "bullmq";
import { entities } from "../src/database/entities";
import { ParseService } from "../src/modules/parse/parse.service";
import { PatientService } from "../src/modules/patient/patient.service";

function assert(cond: unknown, message: string): asserts cond {
  if (!cond) throw new Error(message);
}

function statusOf(err: unknown): string {
  const e = err as { status?: number; message?: string };
  return String(e?.status ?? e?.message ?? "");
}

async function main() {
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

  const ds: DataSource = await db.adapters.createTypeormDataSource({
    type: "postgres",
    entities,
    synchronize: true,
  });
  await ds.initialize();

  const users = ds.getRepository(entities.find((e) => e.name === "UserEntity")!);
  const patients = ds.getRepository(entities.find((e) => e.name === "PatientEntity")!);
  const jobs = ds.getRepository(entities.find((e) => e.name === "ParseJobEntity")!);

  // pg-mem 会在多次 INSERT 间复用 uuid 默认值，测试侧显式补 id；生产路径仍由数据库生成。
  for (const repo of [users, patients, jobs]) {
    const rawCreate = repo.create.bind(repo);
    (repo as unknown as { create: typeof repo.create }).create = ((qb?: unknown) => {
      const entity = rawCreate(qb as never);
      if (!entity.id) entity.id = randomUUID();
      return entity;
    }) as typeof repo.create;
  }

  const patientService = new PatientService(patients);

  // 队列桩：enqueue 只关心是否被调用；不连真实 Redis。
  const added: unknown[] = [];
  const queueStub = {
    add: async (_name: string, payload: unknown) => {
      added.push(payload);
      return { id: randomUUID() };
    },
    getJob: async () => null,
  } as unknown as Queue;

  const noop = {
    upsertQueue: async () => ({ created: true, item: {} }),
    resolveByJob: async () => ({ resolved: 0 }),
  };
  const storageStub = { driver: "local", delete: async () => undefined };
  const skillStub = { getActiveSkillContent: async () => null };
  const labStub = { create: async () => ({ id: randomUUID() }) };

  const parse = new ParseService(
    queueStub,
    jobs,
    patientService,
    storageStub as never,
    skillStub as never,
    labStub as never,
    noop as never,
  );

  const userA = await users.save(users.create({ phone: "own-a" }));
  const userB = await users.save(users.create({ phone: "own-b" }));
  const patientA = await patientService.ensurePatientForUser(userA.id);
  const patientB = await patientService.ensurePatientForUser(userB.id);
  assert(patientA.id !== patientB.id, "two users must own two distinct patients");

  // 造一条属于 B 的解析任务（模拟攻击者已知的他人 jobId/patientId）。
  const jobOfB = await jobs.save(
    jobs.create({
      patientId: patientB.id,
      objectKey: "inline://victim",
      hospitalHint: null,
      reportType: null,
      status: "done",
    }),
  );

  // --- 1) list 传他人 patientId → 404（P0-6 IDOR 主路径） ---
  let listCross = "";
  try {
    await parse.list(userA.id, patientB.id);
  } catch (err) {
    listCross = statusOf(err);
  }
  assert(
    listCross === "404",
    "list() with a foreign patientId must be 404, got " + listCross,
  );

  // --- 2) enqueue 传他人 patientId → 404 且不落库 ---
  const beforeCount = await jobs.count();
  let enqueueCross = "";
  try {
    await parse.enqueue(userA.id, { patientId: patientB.id, text: "x" });
  } catch (err) {
    enqueueCross = statusOf(err);
  }
  assert(
    enqueueCross === "404",
    "enqueue() with a foreign patientId must be 404, got " + enqueueCross,
  );
  const afterCount = await jobs.count();
  assert(afterCount === beforeCount, "rejected enqueue must not persist a parse job");
  assert(added.length === 0, "rejected enqueue must not push to the queue");

  // --- 3) 本人 / 缺省 patientId 正常 ---
  const ownList = await parse.list(userA.id, patientA.id);
  assert(ownList.length === 0, "own list must be empty for a fresh user");
  const defaultList = await parse.list(userA.id);
  assert(defaultList.length === 0, "default list must resolve to the own patient");

  const created = await parse.enqueue(userA.id, { text: "本人文本解析" });
  assert(created.patientId === patientA.id, "enqueue must bind the own patient");
  const ownAfter = await parse.list(userA.id);
  assert(ownAfter.length === 1, "own list must show exactly the own job");
  assert(ownAfter[0].patientId === patientA.id, "own list leaked a foreign job");

  // --- 4) 跨用户按 id 取 → 404（既有行为不回归） ---
  let getCross = "";
  try {
    await parse.getForUser(userA.id, jobOfB.id);
  } catch (err) {
    getCross = statusOf(err);
  }
  assert(getCross === "404", "getForUser() cross-user must be 404, got " + getCross);

  await ds.destroy();
  process.stdout.write(
    JSON.stringify(
      {
        ok: true,
        listCrossUser: "404",
        enqueueCrossUser: "404",
        ownJobs: ownAfter.length,
        foreignJobHidden: true,
      },
      null,
      2,
    ) + "\n",
  );
}

main().catch((err) => {
  process.stderr.write(String((err as Error).stack ?? err) + "\n");
  process.exit(1);
});