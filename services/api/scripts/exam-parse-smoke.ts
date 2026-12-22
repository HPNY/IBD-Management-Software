/**
 * R14-16：检查解析服务端管线（文字型 + 图片型 OCR）验收。
 * 运行: pnpm --filter @ibd/api smoke:exams-parse
 *
 * 覆盖 PRD §2.1.5 验收点：
 * 1) 文字型报告 → 六值类型 + 五层日期 + 字段摘录 → 写 exams（含 SES-CD 三拆）；
 * 2) 同一份报告重复上传 → 不新增 exams 行、返回 duplicate=true、清单记 skipped_duplicate；
 * 3) 关键结论缺失 → 入待核对队列（missingFields 含「关键结论」）+ 清单记 failed；
 *    同一文件重复失败 → failCount 累加、队列仍 1 行；
 * 4) 日期缺失 → 同样入队（missingFields 含「日期」）；
 * 5) 图片型 + OCR 引擎不可用 → 入队而不是静默丢弃，返回 ocr.ok=false；
 * 6) 入参校验：空文本 / 超长文本 → 400；跨用户归属隔离。
 */
import "reflect-metadata";
import { randomUUID } from "node:crypto";
import { newDb, DataType } from "pg-mem";
import { DataSource } from "typeorm";
import {
  entities,
  ExamEntity,
  ParseReviewQueueEntity,
  ProcessedPdfLogEntity,
} from "../src/database/entities";
import { ExamService } from "../src/modules/exam/exam.service";
import { ParseReviewService } from "../src/modules/parse-review/parse-review.service";
import { ExamParseService } from "../src/modules/exam-parse/exam-parse.service";

function assert(cond: unknown, message: string): asserts cond {
  if (!cond) throw new Error(message);
}

const REPORT_FULL = [
  "结肠镜检查报告",
  "检查日期：2026-03-04",
  "检查部位：全结肠",
  "检查所见：黏膜充血水肿，未见深大溃疡",
  "检查项目：结肠镜检查",
  "SES-CD 评分：12 分",
  "诊断：克罗恩病（活动期）",
].join("\n");

const REPORT_NO_FINDINGS = [
  "结肠镜检查报告",
  "报告日期：2026-04-01",
  "检查所见：",
  "诊断：待定",
].join("\n");

const REPORT_NO_DATE = ["结肠镜检查报告", "检查所见：黏膜轻度充血"].join("\n");

async function main() {
  process.env.IBD_OCR_ENGINE = "none";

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
  const exams = ds.getRepository(ExamEntity);
  const queue = ds.getRepository(ParseReviewQueueEntity);
  const processed = ds.getRepository(ProcessedPdfLogEntity);

  // pg-mem 会在多次 INSERT 间复用 uuid 默认值 → 测试侧显式补 id（生产由数据库生成）。
  for (const repo of [users, exams, queue, processed] as Array<{ create: (...a: never[]) => unknown }>) {
    const raw = repo.create.bind(repo);
    repo.create = ((qb?: unknown) => {
      const entity = raw(qb as never) as { id?: string };
      if (!entity.id) entity.id = randomUUID();
      return entity;
    }) as typeof repo.create;
  }

  const userA = await users.save(users.create({ phone: "ep-a" }));
  const userB = await users.save(users.create({ phone: "ep-b" }));
  const patient = await patients.save(
    patients.create({
      userId: userA.id,
      name: "ep-smoke",
      sex: "male",
      birthDate: "1990-01-01",
      diagnosisDate: "2022-12-01",
      ibdType: "crohns",
    }),
  );
  const examService = new ExamService(exams, {
    // 归属解析：A 有自己的患者；B 没有 → 必须拒绝，不能落到 A 的患者上。
    resolveOwnedPatientId: async (uid: string) => {
      if (uid !== userA.id) throw new Error("patient not found for user");
      return patient.id;
    },
  } as never)
  const reviewService = new ParseReviewService(queue, processed);
  const svc = new ExamParseService(examService, reviewService);
  const a = userA.id;
  const b = userB.id;

  // 1) OCR 状态探针（显式关闭时必须诚实报告不可用）
  const status = svc.ocrStatus();
  assert(status.available === false, "IBD_OCR_ENGINE=none 时 available 必须为 false");
  assert((status.reason ?? "").length > 0, "不可用时必须给出 reason");

  // 2) 文字型完整报告 → 落 exams
  const first = await svc.parseText(a, {
    text: REPORT_FULL,
    fileName: "肠镜报告2026-03-04.pdf",
    reportPath: "exams/2026-03-04/colonoscopy.pdf",
  });
  assert(first.drafts === 1, "完整报告应解析出 1 份草稿，got " + first.drafts);
  assert(first.created === 1, "完整报告应新增 1 行 exams，got " + first.created);
  const created = first.outcomes[0];
  assert(created.status === "created", "首传状态应为 created");
  assert(created.date === "2026-03-04", "日期应为 2026-03-04，got " + created.date);
  assert(created.dateSource === "exam_date", "日期来源应为 exam_date，got " + created.dateSource);
  assert(created.typeCode === "colonoscopy", "类型应为 colonoscopy，got " + created.typeCode);
  assert(created.examId !== null, "created 必须返回 examId");

  const examRow = await exams.findOne({ where: { id: created.examId as string } });
  assert(!!examRow, "exams 行必须存在");
  assert(examRow!.typeCode === "colonoscopy", "exams.typeCode 不符");
  assert((examRow!.findings ?? "").includes("黏膜"), "关键结论应原文摘录");
  assert((examRow!.diagnosis ?? "").includes("克罗恩病"), "诊断应原文摘录");
  assert(examRow!.scoreType === "SES-CD", "评分类型应为 SES-CD，got " + examRow!.scoreType);
  assert(String(examRow!.scoreValue) === "12", "评分值应为 12，got " + examRow!.scoreValue);
  assert((examRow!.reportPath ?? "") === "exams/2026-03-04/colonoscopy.pdf", "报告索引未落库");

  const logDone = await processed.find({ where: { appUserId: a } });
  assert(logDone.length === 1, "已处理清单应新增 1 行，got " + logDone.length);
  assert(logDone[0].status === "done", "清单状态应为 done，got " + logDone[0].status);
  assert(logDone[0].kind === "exam", "清单 kind 应为 exam");
  assert(logDone[0].dedupeKey === "exam|2026-03-04|colonoscopy", "去重键不符：" + logDone[0].dedupeKey);

  // 3) 同一份报告重复上传 → 不新增行
  const again = await svc.parseText(a, {
    text: REPORT_FULL,
    fileName: "肠镜报告2026-03-04.pdf",
    reportPath: "exams/2026-03-04/colonoscopy.pdf",
  });
  assert(again.duplicates === 1, "重复上传应判 duplicate，got " + again.duplicates);
  assert(again.created === 0, "重复上传不得新增 exams 行");
  assert(again.outcomes[0].examId === created.examId, "重复上传应指向同一 examId");
  const examRows = await exams.find({ where: { patientId: patient.id } });
  assert(examRows.length === 1, "重复上传后 exams 仍应 1 行，got " + examRows.length);
  const logsAfterDup = await processed.find({ where: { appUserId: a } });
  assert(logsAfterDup.length === 1, "重复上传不得新增清单行，got " + logsAfterDup.length);
  assert(logsAfterDup[0].status === "skipped_duplicate", "重复上传清单状态应为 skipped_duplicate");

  // 4) 关键结论缺失 → 待核对队列
  const noFindings = await svc.parseText(a, {
    text: REPORT_NO_FINDINGS,
    fileName: "肠镜报告2026-04-01.pdf",
  });
  assert(noFindings.needsReview === 1, "缺关键结论应入待核对，got " + noFindings.needsReview);
  const reviewOutcome = noFindings.outcomes[0];
  assert(reviewOutcome.status === "needs_review", "状态应为 needs_review");
  assert(reviewOutcome.missingFields.includes("关键结论"), "missingFields 应含「关键结论」");
  assert((reviewOutcome.reason ?? "").length > 0, "入队必须给出原因");

  const queueRows = await queue.find({ where: { appUserId: a } });
  assert(queueRows.length === 1, "待核对队列应 1 行，got " + queueRows.length);
  assert(queueRows[0].status === "pending", "队列状态应为 pending");
  assert(queueRows[0].failCount === 1, "首次入队 failCount 应为 1");
  assert((queueRows[0].missingFields as string[]).includes("关键结论"), "队列 missingFields 缺项未记录");
  const failedLog = (await processed.find({ where: { appUserId: a, dedupeKey: "exam|2026-04-01|colonoscopy" } }))[0];
  assert(!!failedLog, "缺项也应写已处理清单（failed）");
  assert(failedLog.status === "failed", "缺项清单状态应为 failed，got " + failedLog.status);

  // 5) 同一文件重复失败 → 合并计数，不新增队列行
  const noFindingsAgain = await svc.parseText(a, {
    text: REPORT_NO_FINDINGS,
    fileName: "肠镜报告2026-04-01.pdf",
  });
  assert(noFindingsAgain.needsReview === 1, "重复失败仍应返回 needs_review");
  const queueAfter = await queue.find({ where: { appUserId: a } });
  assert(queueAfter.length === 1, "重复失败不得新增队列行，got " + queueAfter.length);
  assert(queueAfter[0].failCount === 2, "failCount 应累加为 2，got " + queueAfter[0].failCount);

  // 6) 日期缺失 → 入队，dedupeKey 用 nodate + 文件名
  const noDate = await svc.parseText(a, {
    text: REPORT_NO_DATE,
    fileName: "未标注日期的肠镜.txt",
  });
  assert(noDate.needsReview === 1, "缺日期应入待核对");
  assert(noDate.outcomes[0].missingFields.includes("日期"), "missingFields 应含「日期」");
  const nodateLog = (await processed.find({ where: { appUserId: a, dedupeKey: "exam|nodate|未标注日期的肠镜.txt" } }))[0];
  assert(!!nodateLog, "缺日期应写 nodate 去重键");
  const queueWithDate = await queue.find({ where: { appUserId: a } });
  assert(queueWithDate.length === 2, "不同文件的队列行应各 1 条，got " + queueWithDate.length);

  // 7) 图片型 + OCR 不可用 → 入队，不静默丢弃
  const image = await svc.parseImage(a, {
    imageBase64: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==",
    fileName: "肠镜报告2026-05-01.png",
  });
  assert(image.ocr.ok === false, "OCR 关闭时 ocr.ok 必须为 false");
  assert(image.needsReview === 1, "OCR 不可用应入待核对");
  assert(image.outcomes[0].missingFields.includes("图片识别"), "missingFields 应含「图片识别」");
  assert((image.outcomes[0].reason ?? "").length > 0, "OCR 失败必须给出原因");
  const queueAfterImage = await queue.find({ where: { appUserId: a } });
  assert(queueAfterImage.length === 3, "图片型失败也应入队，got " + queueAfterImage.length);
  const imageLog = (await processed.find({ where: { appUserId: a, dedupeKey: "exam|nodate|肠镜报告2026-05-01.png" } }))[0];
  assert(!!imageLog && imageLog.status === "failed", "图片型失败应记 failed 清单");

  // 8) 入参校验
  let emptyRejected = "";
  try {
    await svc.parseText(a, { text: "   " });
  } catch (err) {
    emptyRejected = String((err as Error).message);
  }
  assert(emptyRejected.indexOf("text") >= 0, "空文本应 400 且提到 text");

  let longRejected = "";
  try {
    await svc.parseText(a, { text: "x".repeat(500_001) });
  } catch (err) {
    longRejected = String((err as Error).message);
  }
  assert(longRejected.indexOf("500000") >= 0, "超长文本应 400，got " + longRejected);

  // 9) 归属隔离：B 用户无归属患者 → 解析必须被拒，不能落到 A 的患者上
  let crossUserRejected = "";
  try {
    await svc.parseText(b, { text: REPORT_FULL, fileName: "肠镜报告2026-03-04.pdf" });
  } catch (err) {
    crossUserRejected = String((err as Error).message);
  }
  assert(crossUserRejected.length > 0, "B 用户无归属患者时不得写入");
  assert(
    (await exams.find({ where: { patientId: patient.id } })).length === 1,
    "A 的患者下仍应只有 1 行，跨用户写入不得串号",
  );
  assert((await queue.find({ where: { appUserId: b } })).length === 0, "B 用户队列应为空");

  const summary = {
    ok: true,
    created: 1,
    duplicate: 1,
    needsReview: 3,
    examRowsA: examRows.length,
    queueRowsA: queueAfterImage.length,
    processedRowsA: (await processed.find({ where: { appUserId: a } })).length,
    ocrAvailable: status.available,
  };
  await ds.destroy();
  process.stdout.write(JSON.stringify(summary) + "\n");
}

main().catch((err) => {
  process.stderr.write(String((err as Error).stack ?? err) + "\n");
  process.exit(1);
});
