/**
 * 检查记录服务（V13-18）。
 *
 * 幂等口径（与 App lab_record_key.dart 同源）：
 *   clientRecordKey = `exam|<日期>|<typeCode>`
 * 同一患者同一键重复提交 → 返回已有行并标记 `duplicate: true`，不新增行、不覆盖原行。
 * 断网写入在 App 侧排队重传时命中该约束，因此「断网写入联网同步不重复」。
 *
 * 报告索引口径（§2.1.5 / §2.1.6.4）：reportPath 只存索引，原件按「用完即删」
 * 删除后置 reportOriginDeleted=true，索引本身永不随原件删除。
 */
import { Injectable } from "@nestjs/common";
import { InjectRepository } from "@nestjs/typeorm";
import { QueryFailedError, Repository } from "typeorm";
import { ExamEntity } from "../../database/entities";
import { PatientService } from "../patient/patient.service";

export interface ExamScoreDto {
  scoreType?: string | null;
  scoreValue?: number | null;
  scoreRaw?: string | null;
  tableVersion?: string | null;
}

export interface CreateExamDto {
  patientId?: string;
  date: string;
  /** 报告原名称，如「结肠镜检查」 */
  type: string;
  /** 六值编码；缺省时由服务端按 type 推断 */
  typeCode?: string;
  bodyPart?: string | null;
  findings?: string | null;
  diagnosis?: string | null;
  activityScore?: ExamScoreDto | null;
  /** 报告索引（对象键/相对路径），可为空 */
  reportPath?: string | null;
  /** 报告原件是否已被删除（App「用完即删」后上传） */
  reportOriginDeleted?: boolean;
  /** 客户端幂等键；缺省由服务端按 exam|日期|typeCode 生成 */
  clientRecordKey?: string;
  comparison?: string | null;
  deviceId?: string;
  hlcWallMs?: number;
  hlcCounter?: number;
}

export type ExamResult = ExamEntity & { duplicate?: boolean };

/** 六值编码，顺序与 App ExamType 枚举一致 */
export const EXAM_TYPE_CODES = [
  "colonoscopy",
  "mri_enterography",
  "cte",
  "pathology",
  "ultrasound",
  "other",
] as const;

export function normalizeExamTypeCode(code?: string | null): string {
  const value = (code ?? "").trim();
  return (EXAM_TYPE_CODES as readonly string[]).includes(value) ? value : "other";
}

/** 与 App `examTypeCodeFromText` 同义的粗粒度推断（中文关键词 → 六值编码）。 */
export function inferExamTypeCode(type: string): string {
  const text = (type ?? "").replace(/[\s-]/g, "").toLowerCase();
  if (!text) return "other";
  if (text.includes("肠镜") || text.includes("结肠镜")) return "colonoscopy";
  // CTE 必须先于 MRI 判定：「CT小肠造影」同时命中两者。
  if (text.includes("cte") || text.includes("ct小肠造影")) return "cte";
  if (text.includes("mri") || text.includes("磁共振")) return "mri_enterography";
  if (text.includes("病理")) return "pathology";
  if (text.includes("超声") || text.includes("彩超")) return "ultrasound";
  return "other";
}

export function buildExamClientKey(date: string, typeCode: string): string {
  const d = (date ?? "").trim().replace(/\s+/g, "");
  return `exam|${d}|${normalizeExamTypeCode(typeCode)}`;
}

@Injectable()
export class ExamService {
  constructor(
    @InjectRepository(ExamEntity)
    private readonly exams: Repository<ExamEntity>,
    private readonly patients: PatientService,
  ) {}

  async list(userId: string, patientId?: string): Promise<ExamEntity[]> {
    const pid = await this.patients.resolveOwnedPatientId(userId, patientId);
    return this.exams.find({
      where: { patientId: pid },
      order: { date: "DESC", createdAt: "DESC" },
    });
  }

  async create(userId: string, dto: CreateExamDto): Promise<ExamResult> {
    const patientId = await this.patients.resolveOwnedPatientId(userId, dto.patientId);
    const type = (dto.type ?? "").trim();
    if (!type) throw new Error("type is required");
    const typeCode = dto.typeCode ? normalizeExamTypeCode(dto.typeCode) : inferExamTypeCode(type);
    const clientRecordKey = dto.clientRecordKey?.trim()
      ? dto.clientRecordKey.trim()
      : buildExamClientKey(dto.date, typeCode);

    // 先查后写：命中即返回已有行（不覆盖旧行），与 App 记录级去重同语义。
    const existing = await this.exams.findOne({
      where: { patientId, clientRecordKey },
    });
    if (existing) return Object.assign(existing, { duplicate: true });

    const score = dto.activityScore ?? null;
    const entity = this.exams.create({
      patientId,
      date: dto.date,
      type,
      typeCode,
      bodyPart: dto.bodyPart ?? null,
      findings: dto.findings ?? null,
      diagnosis: dto.diagnosis ?? null,
      scoreType: score?.scoreType ?? null,
      scoreValue: score?.scoreValue ?? null,
      scoreRaw: score?.scoreRaw ?? null,
      scoreTableVersion: score?.tableVersion ?? null,
      reportPath: dto.reportPath ?? null,
      reportOriginDeleted: dto.reportOriginDeleted ?? false,
      clientRecordKey,
      comparison: dto.comparison ?? null,
      deviceId: dto.deviceId ?? "mobile",
      hlcWallMs: String(dto.hlcWallMs ?? Date.now()),
      hlcCounter: dto.hlcCounter ?? 0,
    });

    try {
      return await this.exams.save(entity);
    } catch (err) {
      // 并发重传：唯一索引兜底，回读已有行返回 duplicate。
      if (
        err instanceof QueryFailedError &&
        /duplicate key|unique/i.test(String((err as Error).message))
      ) {
        const raced = await this.exams.findOne({
          where: { patientId, clientRecordKey },
        });
        if (raced) return Object.assign(raced, { duplicate: true });
      }
      throw err;
    }
  }
}
