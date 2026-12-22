/**
 * 用 pg-mem 验证注射排期纠偏（V13-35）与诱导/维持双频率协议。
 * 运行: pnpm --filter @ibd/api smoke:injections
 *
 * 覆盖：
 * 1) 协议同时含诱导与维持段，维持间隔按协议（skyrizi 8 周 / humira 2 周）；
 * 2) complete 默认不顺延：后续计划日期一字不动（回归断言）；
 * 3) rescheduleDelay=true 但未二次确认 → 400，且不改动任何日期；
 * 4) 显式确认后顺延，note 写明「不改医嘱」；
 * 5) 偏差天数 = 实际 − （预约 ?? 计划），偏差原因/备注落库，空串存 NULL；
 * 6) nextAppointment 存在时 upcoming 以它为准排序、complete 以它为基准。
 */
import "reflect-metadata";
import { randomUUID } from "node:crypto";
import { newDb, DataType } from "pg-mem";
import { DataSource } from "typeorm";
import { entities, InjectionEntity } from "../src/database/entities";
import { InjectionService } from "../src/modules/injection/injection.service";
import { getProtocol } from "../src/modules/injection/injection.protocols";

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
  const injections = ds.getRepository(InjectionEntity);

  // pg-mem 会在多次 INSERT 间复用 uuid 默认值，测试侧显式补 id；生产路径仍由数据库生成。
  const rawCreate = injections.create.bind(injections);
  (injections as unknown as { create: typeof injections.create }).create = ((qb?: unknown) => {
    const entity = rawCreate(qb as never);
    if (!entity.id) entity.id = randomUUID();
    return entity;
  }) as typeof injections.create;

  const user = await users.save(users.create({ phone: "injection-smoke" }));
  const patient = await patients.save(
    patients.create({
      userId: user.id,
      name: "injection-smoke",
      sex: "male",
      birthDate: "1990-01-01",
      diagnosisDate: "2022-12-01",
      ibdType: "crohns",
    }),
  );

  const svc = new InjectionService(injections, {
    resolveOwnedPatientId: async () => patient.id,
    ensurePatientForUser: async () => patient,
  } as never);

  // 1) 双频率协议
  const skyrizi = getProtocol("skyrizi")!;
  assert(skyrizi.induction.length >= 2, "skyrizi induction slots missing");
  assert(skyrizi.maintenance.intervalWeeks === 8, "skyrizi maintenance must be q8w");
  const humira = getProtocol("humira")!;
  assert(humira.maintenance.intervalWeeks === 2, "humira maintenance must be q2w");

  const schedule = await svc.generateSchedule(user.id, {
    drugKey: "skyrizi",
    startDate: "2026-01-05",
  });
  const phases = new Set(schedule.injections.map((i) => i.phase));
  assert(phases.has("induction") && phases.has("maintenance"), "both phases expected");

  // 2) 默认不顺延
  const first = schedule.injections[0];
  const second = schedule.injections[1];
  const lateFirst = "2026-01-10"; // 计划 2026-01-05，晚 5 天
  const done1 = await svc.complete(user.id, first.id, { actualDate: lateFirst });
  assert(done1.deviationDays === 5, `expected deviation 5, got ${done1.deviationDays}`);
  assert(done1.shifted === 0, `default must not shift, got ${done1.shifted}`);
  const secondAfter = await injections.findOneByOrFail({ id: second.id });
  assert(
    secondAfter.plannedDate === second.plannedDate,
    `default complete shifted the next plan: ${secondAfter.plannedDate} vs ${second.plannedDate}`,
  );
  assert(done1.injection.deviationReason === null, "deviationReason should be NULL");

  // 3) 未二次确认 → 400，且日期不变
  let rejected: unknown = null;
  try {
    await svc.complete(user.id, second.id, {
      actualDate: second.plannedDate,
      rescheduleDelay: true,
    });
  } catch (err) {
    rejected = err;
  }
  assert(rejected !== null, "unconfirmed reschedule must be rejected");
  assert(
    String((rejected as Error).message).includes("rescheduleConfirmed"),
    "rejection must name rescheduleConfirmed",
  );
  const secondUntouched = await injections.findOneByOrFail({ id: second.id });
  assert(secondUntouched.actualDate === null, "rejected call must not record actual date");

  // 4) 显式确认后顺延
  const third = schedule.injections[2];
  const thirdLate = new Date(new Date(`${third.plannedDate}T00:00:00Z`).getTime() + 3 * 86400000)
    .toISOString()
    .slice(0, 10);
  const confirmed = await svc.complete(user.id, third.id, {
    actualDate: thirdLate,
    rescheduleDelay: true,
    rescheduleConfirmed: true,
    deviationReason: " appointment_conflict ",
    deviationNote: "  门诊改期  ",
  });
  assert(confirmed.shifted >= 1, `expected shift after confirmation, got ${confirmed.shifted}`);
  assert(confirmed.note.includes("医嘱"), "shift note must state the doctor order is untouched");
  const thirdAfter = await injections.findOneByOrFail({ id: third.id });
  assert(thirdAfter.deviationReason === "appointment_conflict", "deviation reason lost");
  assert(thirdAfter.deviationNote === "门诊改期", "deviation note not trimmed");

  // 5) 空白偏差原因存 NULL，不阻断保存
  const fourth = schedule.injections[3];
  const blank = await svc.complete(user.id, fourth.id, {
    actualDate: fourth.plannedDate,
    deviationReason: "   ",
    deviationNote: "",
  });
  assert(blank.injection.deviationReason === null, "blank reason must be NULL");
  assert(blank.injection.deviationNote === null, "blank note must be NULL");

  // 5b) 枚举外原因被拒绝（V13-44），且不落任何字段
  let reasonRejected = "";
  try {
    await svc.complete(user.id, fourth.id, {
      actualDate: "2026-03-01",
      deviationReason: "not_a_reason",
    });
  } catch (err) {
    reasonRejected = String((err as Error).message);
  }
  assert(reasonRejected.includes("deviationReason"), "unknown deviation reason must be rejected");
  const fourthAfter = await injections.findOneByOrFail({ id: fourth.id });
  assert(
    fourthAfter.actualDate === fourth.plannedDate,
    "rejected reason must not record actual date",
  );

  // 6) nextAppointment 优先
  const pending = await injections.find({ where: { actualDate: null as never } });
  const target = pending[0];
  await injections.save({ ...target, nextAppointment: "2026-03-02" });
  const upcoming = await svc.upcoming(user.id, patient.id, 400);
  const upcomingDates = upcoming.map((i) => i.nextAppointment ?? i.plannedDate);
  const sorted = [...upcomingDates].sort((a, b) => a.localeCompare(b));
  assert(
    upcomingDates.join("|") === sorted.join("|"),
    `upcoming must be ordered by effective date: ${upcomingDates.join(",")}`,
  );
  const appointmentRow = upcoming.find((i) => i.id === target.id);
  assert(appointmentRow !== undefined, "appointment row missing from upcoming");
  assert(
    (appointmentRow!.nextAppointment ?? appointmentRow!.plannedDate) === "2026-03-02",
    "upcoming must use the appointment date as effective date",
  );
  const doneNext = await svc.complete(user.id, target.id, { actualDate: "2026-03-04" });
  assert(doneNext.baselineDate === "2026-03-02", "baseline must be the appointment date");
  assert(doneNext.deviationDays === 2, `expected deviation 2, got ${doneNext.deviationDays}`);
  const targetAfter = await injections.findOneByOrFail({ id: target.id });
  assert(targetAfter.plannedDate === target.plannedDate, "plannedDate must not be rewritten");

  console.log(
    JSON.stringify(
      {
        ok: true,
        protocols: [skyrizi.drugKey, humira.drugKey],
        scheduled: schedule.count,
        defaultShifted: done1.shifted,
        confirmedShifted: confirmed.shifted,
        unconfirmedRejected: String((rejected as Error).message).slice(0, 60),
        appointmentBaseline: doneNext.baselineDate,
        appointmentDeviationDays: doneNext.deviationDays,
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
