import { BadRequestException, Injectable, NotFoundException } from "@nestjs/common";
import { InjectRepository } from "@nestjs/typeorm";
import { Repository } from "typeorm";
import { InjectionEntity } from "../../database/entities";
import { PatientService } from "../patient/patient.service";
import { addWeeks, getProtocol } from "./injection.protocols";

/**
 * 偏差原因 7 值枚举（V13-44，PRD §3.1 Injection.deviationReason）。
 * 选填：留空表示未填；出现枚举外的码必须拒绝，不做模糊匹配。
 */
const DEVIATION_REASONS = [
  "doctor_adjusted",
  "appointment_conflict",
  "illness",
  "travel_work",
  "forgot",
  "supply",
  "other",
] as const;

export type CreateInjectionDto = Omit<
  InjectionEntity,
  "id" | "patient" | "createdAt" | "updatedAt"
> &
  Partial<Pick<InjectionEntity, "patientId" | "actualDate" | "notes">>;

export interface GenerateScheduleInput {
  drugKey: string;
  startDate: string;
  /** 仅生成至该日（含） */
  untilDate?: string;
  notes?: string;
}

@Injectable()
export class InjectionService {
  constructor(
    @InjectRepository(InjectionEntity)
    private readonly injections: Repository<InjectionEntity>,
    private readonly patients: PatientService,
  ) {}

  async list(userId: string, patientId?: string): Promise<InjectionEntity[]> {
    const pid = await this.patients.resolveOwnedPatientId(userId, patientId);
    return this.injections.find({
      where: { patientId: pid },
      order: { plannedDate: "ASC" },
    });
  }

  async upcoming(userId: string, patientId?: string, withinDays = 30): Promise<InjectionEntity[]> {
    const pid = await this.patients.resolveOwnedPatientId(userId, patientId);
    const until = new Date(Date.now() + withinDays * 86400000).toISOString().slice(0, 10);
    // 含逾期未打；nextAppointment（医嘱/预约）优先于 plannedDate（PRD §2.2.3）。
    const rows = await this.injections
      .createQueryBuilder("i")
      .where("i.patientId = :pid", { pid })
      .andWhere("i.actualDate IS NULL")
      .andWhere("(i.plannedDate <= :until OR i.nextAppointment <= :until)", { until })
      .getMany();
    return rows
      .map((row) => ({ row, effective: row.nextAppointment ?? row.plannedDate }))
      .sort((a, b) => a.effective.localeCompare(b.effective))
      .map((item) => item.row);
  }

  async create(userId: string, dto: CreateInjectionDto): Promise<InjectionEntity> {
    const patientId = await this.patients.resolveOwnedPatientId(userId, dto.patientId);
    const { patient: _p, createdAt: _c, updatedAt: _u, ...rest } = dto as InjectionEntity;
    return this.injections.save(this.injections.create({ ...rest, patientId }));
  }

  /**
   * 按协议生成排期（诱导 + 维持）。
   * 已有同 patient+drug 的未完成计划时拒绝，避免重复。
   */
  async generateSchedule(userId: string, input: GenerateScheduleInput) {
    const protocol = getProtocol(input.drugKey);
    if (!protocol) {
      throw new NotFoundException(`unknown drugKey ${input.drugKey}`);
    }
    const patient = await this.patients.ensurePatientForUser(userId);

    const existing = await this.injections.count({
      where: { patientId: patient.id, drug: protocol.drugName, actualDate: null as never },
    });
    // 允许重新生成：先删该药未完成计划
    if (existing > 0) {
      await this.injections.delete({
        patientId: patient.id,
        drug: protocol.drugName,
        actualDate: null as never,
      });
    }

    const until = input.untilDate ?? addWeeks(input.startDate, 104);
    const rows: Partial<InjectionEntity>[] = [];

    for (const slot of protocol.induction) {
      const planned = addWeeks(input.startDate, slot.week);
      if (planned > until) continue;
      rows.push({
        patientId: patient.id,
        drug: protocol.drugName,
        plannedDate: planned,
        phase: slot.phase,
        dose: slot.dose,
        route: slot.route,
        weekNumber: slot.week,
        notes: slot.label ?? input.notes ?? null,
        actualDate: null,
      });
    }

    const count = protocol.maintenanceCount ?? 12;
    for (let i = 0; i < count; i++) {
      const week = protocol.maintenance.startWeek + i * protocol.maintenance.intervalWeeks;
      const planned = addWeeks(input.startDate, week);
      if (planned > until) break;
      rows.push({
        patientId: patient.id,
        drug: protocol.drugName,
        plannedDate: planned,
        phase: "maintenance",
        dose: protocol.maintenance.dose,
        route: protocol.maintenance.route,
        weekNumber: week,
        notes: input.notes ?? null,
        actualDate: null,
      });
    }

    const saved = await this.injections.save(
      rows.map((r) => this.injections.create(r as InjectionEntity)),
    );
    return {
      drug: protocol.drugName,
      startDate: input.startDate,
      count: saved.length,
      injections: saved,
    };
  }

  /**
   * 记录实际注射（V13-35 口径：医嘱/预约优先，产品不自动改写医嘱）。
   *
   * - 实际日期只记录，并与「nextAppointment ?? plannedDate」比较得到偏差天数
   *   （正=延后、负=提前）；偏差原因 7 值选填，缺失不阻断保存。
   * - rescheduleDelay 默认关闭：只有显式 `rescheduleDelay: true` **且**
   *   `rescheduleConfirmed: true` 才平移该药后续未完成计划；未确认直接 400，
   *   避免把「可选顺延」又变回机械顺延。
   */
  async complete(
    userId: string,
    id: string,
    input: {
      actualDate?: string;
      rescheduleDelay?: boolean;
      rescheduleConfirmed?: boolean;
      deviationReason?: string;
      deviationNote?: string;
    },
  ) {
    const job = await this.injections.findOne({ where: { id } });
    if (!job) throw new NotFoundException(`injection ${id} not found`);
    const patient = await this.patients.ensurePatientForUser(userId);
    if (job.patientId !== patient.id) {
      throw new NotFoundException(`injection ${id} not found`);
    }

    const actualDate = input.actualDate || new Date().toISOString().slice(0, 10);
    // 基准＝预约优先；无预约才用计划日期。
    const baseline = job.nextAppointment ?? job.plannedDate;
    const deviationDays = Math.round(
      (new Date(`${actualDate}T00:00:00Z`).getTime() -
        new Date(`${baseline}T00:00:00Z`).getTime()) /
        86400000,
    );
    const delayDays = Math.max(0, deviationDays);
    const deviationReason = input.deviationReason?.trim() || null;
    if (
      deviationReason !== null &&
      !DEVIATION_REASONS.includes(deviationReason as (typeof DEVIATION_REASONS)[number])
    ) {
      throw new BadRequestException(
        `deviationReason 必须是 7 值之一：${DEVIATION_REASONS.join(" / ")}；不填请传空或省略`,
      );
    }

    if (input.rescheduleDelay === true && input.rescheduleConfirmed !== true) {
      throw new BadRequestException(
        "rescheduleDelay=true 需要二次确认：顺延会平移该药后续计划日期，" +
          "仅作参考、不改动医嘱排期（请传 rescheduleConfirmed=true 或在界面确认）",
      );
    }

    const updated = await this.injections.save({
      ...job,
      actualDate,
      deviationDays,
      deviationReason,
      deviationNote: input.deviationNote?.trim() || null,
    });

    let shifted = 0;
    if (input.rescheduleDelay === true && delayDays > 0) {
      const futures = await this.injections.find({
        where: {
          patientId: patient.id,
          drug: job.drug,
          actualDate: null as never,
        },
      });
      for (const f of futures) {
        if (f.plannedDate <= job.plannedDate) continue;
        const d = new Date(`${f.plannedDate}T00:00:00Z`);
        d.setUTCDate(d.getUTCDate() + delayDays);
        await this.injections.save({
          ...f,
          plannedDate: d.toISOString().slice(0, 10),
        });
        shifted += 1;
      }
    }

    return {
      injection: updated,
      baselineDate: baseline,
      deviationDays,
      delayDays,
      shifted,
      reschedulePolicy: "doctor_order_priority",
      note:
        shifted > 0
          ? "已按你的确认平移后续计划；医嘱/预约日期本身未被改写。"
          : "实际日期已记录；后续计划未改动（顺延默认关闭，且仅作参考）。",
    };
  }
}
