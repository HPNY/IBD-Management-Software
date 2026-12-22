/**
 * 用 pg-mem 验证 exams 实体映射、迁移后 schema 与幂等写入（本机无 Docker/Postgres 时的替代验收）。
 * 运行: pnpm --filter @ibd/api smoke:exams
 *
 * 覆盖 V13-18 验收：
 * 1) 新建检查 → 同一患者 GET 可读且为同一条（id 相同）；
 * 2) 断网重传（同 clientRecordKey）→ 不新增行、返回 duplicate=true；
 * 3) 报告路径存在 → 索引可读、原件删除标记可写；无报告路径也不阻塞保存；
 * 4) 字段为空（bodyPart/findings/diagnosis/评分全空）仍可保存。
 */
import "reflect-metadata";
import { randomUUID } from "node:crypto";
import { newDb, DataType } from "pg-mem";
import { DataSource } from "typeorm";
import { entities, ExamEntity } from "../src/database/entities";
import {
  ExamService,
  buildExamClientKey,
  inferExamTypeCode,
  normalizeExamTypeCode,
} from "../src/modules/exam/exam.service";

function assert(cond: unknown, message: string): asserts cond {
  if (!cond) throw new Error(message);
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
  const exams = ds.getRepository(ExamEntity);

  // pg-mem 会把 uuid 列默认值在多次 INSERT 间复用（同一 id 二次插入即撞主键），
  // 因此这里在测试侧显式补 id；生产路径仍由数据库 uuid_generate_v4() 生成。
  const rawCreate = exams.create.bind(exams);
  (exams as unknown as { create: typeof exams.create }).create = ((qb?: unknown) => {
    const entity = rawCreate(qb as never);
    if (!entity.id) entity.id = randomUUID();
    return entity;
  }) as typeof exams.create;

  const user = await users.save(users.create({ phone: "exam-smoke" }));
  const patient = await patients.save(
    patients.create({
      userId: user.id,
      name: "exam-smoke",
      sex: "male",
      birthDate: "1990-01-01",
      diagnosisDate: "2022-12-01",
      ibdType: "crohns",
    }),
  );

  // 用真实 Service（仅替换 PatientService 的归属解析）。
  const svc = new ExamService(exams, {
    resolveOwnedPatientId: async () => patient.id,
  } as never);

  const first = await svc.create(user.id, {
    date: "2026-03-04",
    type: "结肠镜检查",
    typeCode: "colonoscopy",
    bodyPart: "全结肠",
    findings: "黏膜充血水肿，未见深大溃疡",
    diagnosis: "克罗恩病（活动期）",
    activityScore: { scoreType: "SES-CD", scoreValue: 12, scoreRaw: "SES-CD 12" },
    reportPath: "exams/2026-03-04-colonoscopy.pdf",
    reportOriginDeleted: true,
    deviceId: "smoke-dev",
  });
  assert(first.id, "first exam id missing");
  assert(first.duplicate !== true, "first exam must not be duplicate");

  // 1) GET 可读且为同一条
  const list = await svc.list(user.id);
  assert(list.length === 1, `expected 1 exam, got ${list.length}`);
  assert(list[0].id === first.id, "GET must return the same exam");
  assert(list[0].reportPath === "exams/2026-03-04-colonoscopy.pdf", "report path lost");
  assert(list[0].reportOriginDeleted === true, "report origin flag lost");
  assert(list[0].scoreValue === 12, "score value lost");

  // 2) 断网重传：同键 → duplicate，不新增行
  const again = await svc.create(user.id, {
    date: "2026-03-04",
    type: "结肠镜",
    typeCode: "colonoscopy",
    findings: "重传内容不应覆盖旧行",
    deviceId: "smoke-dev",
  });
  assert(again.duplicate === true, "retry must be duplicate");
  assert(again.id === first.id, "retry must return the existing row");
  assert((await exams.count()) === 1, "duplicate retry created a row");
  const afterRetry = await exams.findOneByOrFail({ id: first.id });
  assert(afterRetry.findings === "黏膜充血水肿，未见深大溃疡", "old row was overwritten");

  // 3) 字段为空不阻塞保存；无报告路径也不报错
  const minimal = await svc.create(user.id, {
    date: "2026-03-05",
    type: "腹部超声",
  });
  assert(minimal.id, "minimal exam id missing");
  assert(minimal.typeCode === "ultrasound", "type code inference failed");
  assert(minimal.reportPath === null, "report path should be null");
  assert(minimal.bodyPart === null && minimal.findings === null, "empty fields not stored as null");
  assert((await exams.count()) === 2, "minimal exam not saved");

  // 4) 同日期不同类型 → 新增；同类型不同日期 → 新增
  const otherType = await svc.create(user.id, {
    date: "2026-03-04",
    type: "病理",
    typeCode: "pathology",
  });
  const otherDate = await svc.create(user.id, {
    date: "2026-03-06",
    type: "结肠镜",
    typeCode: "colonoscopy",
  });
  assert(otherType.duplicate !== true && otherDate.duplicate !== true, "distinct keys must create");
  assert((await exams.count()) === 4, "distinct keys should add rows");

  // 5) 并发重传：唯一索引兜底（直接写库绕过先查）
  let uniqueHit = false;
  try {
    await exams.save(
      exams.create({
        patientId: patient.id,
        date: "2026-03-04",
        type: "结肠镜检查",
        typeCode: "colonoscopy",
        clientRecordKey: buildExamClientKey("2026-03-04", "colonoscopy"),
        deviceId: "smoke-dev",
        hlcWallMs: String(Date.now()),
        hlcCounter: 0,
      }),
    );
  } catch {
    uniqueHit = true;
  }
  assert(uniqueHit, "unique index on (patientId, clientRecordKey) not enforced");
  assert((await exams.count()) === 4, "unique violation must not add rows");

  // 6) 编码归一
  assert(normalizeExamTypeCode("COLONOSCOPY") === "other", "code must be exact match");
  assert(normalizeExamTypeCode("cte") === "cte", "cte normalized");
  assert(normalizeExamTypeCode("unknown") === "other", "unknown -> other");
  assert(inferExamTypeCode("CT小肠造影") === "cte", "CTE must win over MRI");
  assert(inferExamTypeCode("结肠镜检查") === "colonoscopy", "colonoscopy inference");
  assert(inferExamTypeCode("胶囊内镜") === "other", "capsule endoscopy must stay other");

  console.log(
    JSON.stringify(
      {
        ok: true,
        examId: first.id,
        total: await exams.count(),
        duplicateOnRetry: again.duplicate,
        reportPath: afterRetry.reportPath,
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
