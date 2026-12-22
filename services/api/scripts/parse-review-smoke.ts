/**
 * R14-15：解析核对队列 + 已处理 PDF 清单 服务端验收。
 * 运行: pnpm --filter @ibd/api smoke:parse-review
 *
 * 覆盖：
 * 1) 迁移 DDL 可在 pg-mem 执行（建两表/唯一索引/默认值），down() 可回滚；
 * 2) 队列：入队 created=true；同一 fileName 重复入队 created=false 且 failCount 累加、
 *    队列仍只有 1 行（PRD §2.1.6.1「同一文件重复失败合并计数」）；
 * 3) 队列状态：非法 status -> 400 且不落库；PATCH 转 manual_fixed / dismissed 生效；
 *    按 jobId 闭合（resolveByJob）只影响该 job 的 pending 行；
 * 4) 归属隔离：B 用户看不到 A 的队列/清单，越权 id 一律 404；
 * 5) 清单：入账 created=true；dedupeKey 重复 created=false 且不新增行（§2.1.6.3）；
 *    非法 kind/status/reportDate -> 400；kind 过滤生效。
 */
import "reflect-metadata";
import { randomUUID } from "node:crypto";
import { newDb, DataType } from "pg-mem";
import { DataSource } from "typeorm";
import {
  ParseReviewQueueEntity,
  ProcessedPdfLogEntity,
  entities,
} from "../src/database/entities";
import { AddParseReview1728200000000 } from "../src/database/migrations/1728200000000-AddParseReview";
import { ParseReviewService } from "../src/modules/parse-review/parse-review.service";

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
  const migration = new AddParseReview1728200000000();
  await migration.up(runner);

  const names = (
    (await runner.query(
      "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public'",
    )) as Array<{ table_name: string }>
  ).map((t) => t.table_name);
  for (const table of ["parse_review_queue", "processed_pdf_log"]) {
    assert(names.includes(table), "up() did not create " + table);
  }

  const indexProbes = [
    [
      "parse_review_queue",
      'CREATE UNIQUE INDEX "IDX_parse_review_user_file" ON "parse_review_queue" ("appUserId", "fileName")',
    ],
    [
      "processed_pdf_log",
      'CREATE UNIQUE INDEX "IDX_processed_pdf_user_dedupe" ON "processed_pdf_log" ("appUserId", "dedupeKey")',
    ],
  ];
  for (const [table, ddl] of indexProbes) {
    let rejected = "";
    try {
      await runner.query(ddl);
    } catch (err) {
      rejected = String((err as Error).message);
    }
    assert(rejected !== "", "unique index for " + table + " must already exist after up()");
  }

  // 默认值功能探针（pg-mem 的 information_schema 不填 column_default）。
  const queueProbeId = randomUUID();
  const queueUser = randomUUID();
  await runner.query(
    'INSERT INTO parse_review_queue (id, "appUserId", "fileName") VALUES ($1, $2, $3)',
    [queueProbeId, queueUser, "report.pdf"],
  );
  const queueProbe = (await runner.query(
    'SELECT status, "failCount" FROM parse_review_queue WHERE id = $1',
    [queueProbeId],
  )) as Array<{ status: string; failCount: number }>;
  assert(queueProbe.length === 1, "queue insert probe failed");
  assert(queueProbe[0].status === "pending", "queue status default must be pending");
  assert(Number(queueProbe[0].failCount) === 1, "queue failCount default must be 1");

  const logProbeId = randomUUID();
  await runner.query(
    'INSERT INTO processed_pdf_log (id, "appUserId", "fileName", "dedupeKey") VALUES ($1, $2, $3, $4)',
    [logProbeId, randomUUID(), "r.pdf", "2026-01-01|alt"],
  );
  const logProbe = (await runner.query(
    "SELECT kind, status FROM processed_pdf_log WHERE id = $1",
    [logProbeId],
  )) as Array<{ kind: string; status: string }>;
  assert(logProbe[0].kind === "lab", "kind default must be lab");
  assert(logProbe[0].status === "done", "status default must be done");

  await migration.down(runner);
  const afterDown = (
    (await runner.query(
      "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public'",
    )) as Array<{ table_name: string }>
  ).map((t) => t.table_name);
  for (const removed of ["parse_review_queue", "processed_pdf_log"]) {
    assert(!afterDown.includes(removed), "down() left " + removed + " behind");
  }

  await runner.release();
  await ds.destroy();
  return { tables: names.filter((n) => ["parse_review_queue", "processed_pdf_log"].includes(n)) };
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
  const queueRepo = ds.getRepository(ParseReviewQueueEntity);
  const processedRepo = ds.getRepository(ProcessedPdfLogEntity);

  // pg-mem 会在多次 INSERT 间复用 uuid 默认值，测试侧显式补 id；生产路径仍由数据库生成。
  for (const repo of [users, queueRepo, processedRepo]) {
    const rawCreate = repo.create.bind(repo);
    (repo as unknown as { create: typeof repo.create }).create = ((qb?: unknown) => {
      const entity = rawCreate(qb as never);
      if (!entity.id) entity.id = randomUUID();
      return entity;
    }) as typeof repo.create;
  }

  const svc = new ParseReviewService(queueRepo, processedRepo);
  const userA = await users.save(users.create({ phone: "pr-a" }));
  const userB = await users.save(users.create({ phone: "pr-b" }));
  const a = userA.id;
  const b = userB.id;

  // 1) 入队 + 合并计数
  const job1 = randomUUID();
  const first = await svc.upsertQueue(a, {
    fileName: " 报告A.pdf ",
    parseJobId: job1,
    missingFields: ["全部指标"],
    reason: "未解析出任何检验指标",
    pdfPath: "  /tmp/a.pdf  ",
  });
  assert(first.created === true, "first enqueue must create a row");
  assert(first.item.fileName === "报告A.pdf", "fileName not trimmed");
  assert(first.item.pdfPath === "/tmp/a.pdf", "pdfPath not trimmed");
  assert(first.item.failCount === 1, "first failCount must be 1");

  const second = await svc.upsertQueue(a, {
    fileName: "报告A.pdf",
    missingFields: ["解析结果"],
    reason: "解析失败：timeout",
  });
  assert(second.created === false, "same fileName must merge, not create");
  assert(second.item.failCount === 2, "failCount must accumulate, got " + second.item.failCount);
  assert(second.item.parseJobId === job1, "merged row must keep parseJobId");
  const afterMerge = await svc.listQueue(a);
  assert(afterMerge.length === 1, "merged queue must hold exactly 1 row, got " + afterMerge.length);

  // 2) 非法状态不落库
  let statusRejected = "";
  try {
    await svc.upsertQueue(a, { fileName: "坏状态.pdf", status: "ignored" });
  } catch (err) {
    statusRejected = String((err as Error).message);
  }
  assert(statusRejected.indexOf("status") >= 0, "unknown status must be rejected");
  const afterBad = await svc.listQueue(a);
  assert(afterBad.length === 1, "rejected status must not write a row");

  // 3) PATCH 状态 + resolveByJob
  const patched = await svc.updateQueue(a, first.item.id, {
    status: "dismissed",
    note: "用户明确忽略",
  });
  assert(patched.status === "dismissed", "patch status lost");
  assert(patched.note === "用户明确忽略", "patch note lost");
  assert((await svc.listQueue(a, "dismissed")).length === 1, "status filter failed");
  assert((await svc.listQueue(a, "pending")).length === 0, "pending filter failed");
  let patchRejected = "";
  try {
    await svc.updateQueue(a, first.item.id, { status: "nope" });
  } catch (err) {
    patchRejected = String((err as Error).message);
  }
  assert(patchRejected.indexOf("status") >= 0, "patch with unknown status must be rejected");

  const job2 = randomUUID();
  await svc.upsertQueue(a, { fileName: "报告B.pdf", parseJobId: job2 });
  await svc.upsertQueue(a, { fileName: "报告C.pdf" });
  const resolved = await svc.resolveByJob(a, job2);
  assert(resolved.resolved === 1, "resolveByJob must close exactly 1 row, got " + resolved.resolved);
  const bRow = await svc.getQueue(
    a,
    (await svc.listQueue(a, "manual_fixed"))[0].id,
  );
  assert(bRow.fileName === "报告B.pdf", "wrong row closed by resolveByJob");

  // 4) 归属隔离
  const listB = await svc.listQueue(b);
  assert(listB.length === 0, "user B must not see user A's queue");
  let crossGet = "";
  try {
    await svc.getQueue(b, first.item.id);
  } catch (err) {
    crossGet = String((err as Error).status ?? (err as Error).message);
  }
  assert(crossGet === "404", "cross-user get must be 404, got " + crossGet);
  let crossPatch = "";
  try {
    await svc.updateQueue(b, first.item.id, { status: "manual_fixed" });
  } catch (err) {
    crossPatch = String((err as Error).status ?? (err as Error).message);
  }
  assert(crossPatch === "404", "cross-user patch must be 404, got " + crossPatch);

  // 5) 已处理清单：幂等 + 校验 + 过滤
  const log1 = await svc.upsertProcessed(a, {
    fileName: "血常规.pdf",
    fileSize: "2048",
    reportDate: "2026-04-01",
    kind: "lab",
    dedupeKey: "2026-04-01|alt|crp",
    resultJson: { items: 3 },
    note: "  已解析  ",
  });
  assert(log1.created === true, "first processed log must create a row");
  assert(log1.item.fileSize === 2048, "fileSize not parsed, got " + String(log1.item.fileSize));
  assert(log1.item.reportDate === "2026-04-01", "reportDate lost");
  assert(log1.item.note === "已解析", "note not trimmed");

  const logDup = await svc.upsertProcessed(a, {
    fileName: "血常规(重复上传).pdf",
    reportDate: "2026-04-01",
    kind: "lab",
    dedupeKey: "2026-04-01|alt|crp",
  });
  assert(logDup.created === false, "duplicate dedupeKey must not create a row");
  assert(logDup.item.fileName === "血常规(重复上传).pdf", "duplicate must refresh fileName");
  const logs = await svc.listProcessed(a);
  assert(logs.length === 1, "duplicate dedupeKey must not add a row, got " + logs.length);

  const examLog = await svc.upsertProcessed(a, {
    fileName: "肠镜.pdf",
    kind: "exam",
    dedupeKey: "2026-04-02|colonoscopy",
    status: "skipped_duplicate",
  });
  assert(examLog.created === true, "exam log must create a row");
  const examOnly = await svc.listProcessed(a, { kind: "exam" });
  assert(examOnly.length === 1 && examOnly[0].kind === "exam", "kind filter failed");

  const badKind = await svc
    .upsertProcessed(a, { fileName: "x.pdf", dedupeKey: "k1", kind: "pathology" })
    .then(() => "")
    .catch((err: Error) => String(err.message));
  assert(badKind.indexOf("kind") >= 0, "unknown kind must be rejected");
  const badStatus = await svc
    .upsertProcessed(a, { fileName: "x.pdf", dedupeKey: "k2", status: "archived" })
    .then(() => "")
    .catch((err: Error) => String(err.message));
  assert(badStatus.indexOf("status") >= 0, "unknown processed status must be rejected");
  const badDate = await svc
    .upsertProcessed(a, { fileName: "x.pdf", dedupeKey: "k3", reportDate: "2026/04/01" })
    .then(() => "")
    .catch((err: Error) => String(err.message));
  assert(badDate.indexOf("reportDate") >= 0, "bad reportDate must be rejected");

  assert((await svc.countPending(a)) === 1, "pending count must be 1 (报告C)");
  assert((await svc.listProcessed(b)).length === 0, "user B must not see user A's logs");

  await ds.destroy();
  const summary = {
    ok: true,
    migration: migrationInfo,
    queueRowsForUserA: 3,
    processedRowsForUserA: 2,
    mergedFailCount: second.item.failCount,
    resolvedByJob: resolved.resolved,
    crossUser: "404",
  };
  process.stdout.write(JSON.stringify(summary, null, 2) + "\n");
}

main().catch((err) => {
  process.stderr.write(String((err as Error).stack ?? err) + "\n");
  process.exit(1);
});
