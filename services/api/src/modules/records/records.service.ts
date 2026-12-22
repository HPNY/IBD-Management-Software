import { BadRequestException, Injectable, NotFoundException } from "@nestjs/common";
import { InjectRepository } from "@nestjs/typeorm";
import { Between, FindOptionsWhere, LessThanOrEqual, MoreThanOrEqual, Repository } from "typeorm";
import {
  ENCOUNTER_TYPES,
  EncounterEntity,
  EncounterTypeCode,
  IMMUNIZATION_CATEGORIES,
  ImmunizationCategoryCode,
  ImmunizationEntity,
  NutritionRecordEntity,
  PSYCH_SCORE_MAX,
  PsychCheckEntity,
  WORK_AFFECTED_DAYS_MAX,
} from "../../database/entities";

/** 枚举与量程常量导出，供控制器/冒烟脚本复用（与 App 同源）。 */
export { ENCOUNTER_TYPES, IMMUNIZATION_CATEGORIES, PSYCH_SCORE_MAX, WORK_AFFECTED_DAYS_MAX };
export type { EncounterTypeCode, ImmunizationCategoryCode };

export type CreateEncounterDto = {
  visitDate: string;
  encounterType: string;
  facility?: string;
  department?: string;
  doctor?: string;
  chiefComplaint?: string;
  management?: string;
  admittedAt?: string;
  dischargedAt?: string;
  admissionNo?: string;
  dischargeSummaryPath?: string;
  note?: string;
};

export type UpdateEncounterDto = Partial<CreateEncounterDto>;

export type CreateImmunizationDto = {
  recordDate: string;
  item: string;
  category?: string;
  doseNo?: number | string;
  result?: string;
  note?: string;
};

export type UpdateImmunizationDto = Partial<CreateImmunizationDto>;

export type CreateNutritionRecordDto = {
  recordDate: string;
  weightKg?: number | string;
  heightCm?: number | string;
  bmi?: number | string;
  specialDiet?: string;
  dietStart?: string;
  dietEnd?: string;
  note?: string;
};

export type UpdateNutritionRecordDto = Partial<CreateNutritionRecordDto>;

export type CreatePsychCheckDto = {
  checkDate: string;
  phq2?: number | string;
  gad2?: number | string;
  workAffectedDays?: number | string;
  note?: string;
};

export type UpdatePsychCheckDto = Partial<CreatePsychCheckDto>;

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const INT_RE = /^-?\d+$/;

/** 体重上界取任务书口径（App 侧实际是 1–400，服务端只做宽松上界）。 */
const WEIGHT_MIN_KG = 0;
const WEIGHT_MAX_KG = 500;
const HEIGHT_MIN_CM = 50;
const HEIGHT_MAX_CM = 250;
/** BMI 只做「合理区间」兜底，不参与医学判断。 */
const BMI_MIN = 5;
const BMI_MAX = 100;

function text(raw: string | undefined | null): string | null {
  const value = (raw ?? "").toString().trim();
  return value.length ? value : null;
}

/** 与 App 同源：去空白、转小写、`-`/空格归一为 `_`。 */
function normalizeCode(raw: string | undefined | null): string {
  return (raw ?? "").toString().trim().toLowerCase().replaceAll("-", "_").replaceAll(" ", "");
}

/** 解析就诊类型：只认三值编码（outpatient/inpatient/emergency），其余一律 400。 */
export function parseEncounterType(raw: string | undefined | null): EncounterTypeCode {
  const normalized = normalizeCode(raw);
  if (!normalized) throw new BadRequestException("encounterType required");
  if ((ENCOUNTER_TYPES as readonly string[]).includes(normalized)) {
    return normalized as EncounterTypeCode;
  }
  throw new BadRequestException(`encounterType must be one of ${ENCOUNTER_TYPES.join(", ")}`);
}

/** 解析疫苗/筛查类别：只认两值编码（vaccine/screening），其余一律 400。 */
export function parseImmunizationCategory(
  raw: string | undefined | null,
): ImmunizationCategoryCode {
  const normalized = normalizeCode(raw);
  if (!normalized) throw new BadRequestException("category required");
  if ((IMMUNIZATION_CATEGORIES as readonly string[]).includes(normalized)) {
    return normalized as ImmunizationCategoryCode;
  }
  throw new BadRequestException(`category must be one of ${IMMUNIZATION_CATEGORIES.join(", ")}`);
}

function requireDate(raw: string | undefined | null, field: string): string {
  const value = text(raw);
  if (!value || !DATE_RE.test(value)) {
    throw new BadRequestException(`${field} must be YYYY-MM-DD`);
  }
  return value;
}

function optionalDate(raw: string | undefined | null, field: string): string | null {
  const value = text(raw);
  if (value === null) return null;
  if (!DATE_RE.test(value)) throw new BadRequestException(`${field} must be YYYY-MM-DD`);
  return value;
}

/** 整数区间校验：空 → null；非整数或越界 → 400（错误消息含字段名，便于断言）。 */
function intInRange(
  raw: number | string | undefined | null,
  field: string,
  min: number,
  max: number,
): number | null {
  if (raw === undefined || raw === null) return null;
  const value = text(raw as string);
  if (value === null) return null;
  if (!INT_RE.test(value)) {
    throw new BadRequestException(`${field} must be an integer between ${min} and ${max}`);
  }
  const parsed = Number(value);
  if (parsed < min || parsed > max) {
    throw new BadRequestException(`${field} must be an integer between ${min} and ${max}`);
  }
  return parsed;
}

/** 数值区间校验：空 → null；非数字或越界 → 400。 */
function numInRange(
  raw: number | string | undefined | null,
  field: string,
  min: number,
  max: number,
): number | null {
  if (raw === undefined || raw === null) return null;
  const value = text(raw as string);
  if (value === null) return null;
  const parsed = Number(value);
  if (!Number.isFinite(parsed) || parsed < min || parsed > max) {
    throw new BadRequestException(`${field} must be a number between ${min} and ${max}`);
  }
  return parsed;
}

/**
 * BMI 口径（PRD §2.9）：身高体重都在时由服务端派生并留档；
 * 缺任一项就留空，**不估算**；显式传入的 bmi 只在合理区间内被接受。
 */
function resolveBmi(
  weightKg: number | null,
  heightCm: number | null,
  explicit: number | null,
): number | null {
  if (explicit !== null) {
    if (explicit < BMI_MIN || explicit > BMI_MAX) {
      throw new BadRequestException(`bmi must be a number between ${BMI_MIN} and ${BMI_MAX}`);
    }
    return Math.round(explicit * 100) / 100;
  }
  if (weightKg === null || heightCm === null || heightCm <= 0) return null;
  const meters = heightCm / 100;
  return Math.round((weightKg / (meters * meters)) * 100) / 100;
}

function dateRange<Row extends object>(
  where: FindOptionsWhere<Row>,
  column: keyof Row & string,
  from: string | null,
  to: string | null,
): void {
  if (from && to) {
    if (from > to) throw new BadRequestException("from must not be after to");
    where[column] = Between(from, to) as never;
  } else if (from) {
    where[column] = MoreThanOrEqual(from) as never;
  } else if (to) {
    where[column] = LessThanOrEqual(to) as never;
  }
}

/**
 * R14-13：就诊 / 营养 / 疫苗与感染筛查 / 心理筛查 四组记录。
 *
 * 归属口径：四张表都以 `appUserId` 归属（对齐 JWT 身份），
 * 所有查询/更新都先按 appUserId 过滤，越权 id 一律 404（不暴露存在性）。
 *
 * 只记事实与分值，不做诊断、不给治疗建议（PRD §2.7.4 / §2.8 / §2.9 / §2.10）。
 */
@Injectable()
export class RecordsService {
  constructor(
    @InjectRepository(EncounterEntity)
    private readonly encounters: Repository<EncounterEntity>,
    @InjectRepository(ImmunizationEntity)
    private readonly immunizations: Repository<ImmunizationEntity>,
    @InjectRepository(NutritionRecordEntity)
    private readonly nutrition: Repository<NutritionRecordEntity>,
    @InjectRepository(PsychCheckEntity)
    private readonly psych: Repository<PsychCheckEntity>,
  ) {}

  // ---------- 就诊 / 住院 / 急诊 ----------

  async createEncounter(appUserId: string, dto: CreateEncounterDto): Promise<EncounterEntity> {
    const visitDate = requireDate(dto.visitDate, "visitDate");
    const encounterType = parseEncounterType(dto.encounterType);
    const chiefComplaint = text(dto.chiefComplaint);
    const management = text(dto.management);
    if (!chiefComplaint && !management) {
      throw new BadRequestException("chiefComplaint or management required");
    }
    return this.encounters.save(
      this.encounters.create({
        appUserId,
        visitDate,
        encounterType,
        facility: text(dto.facility),
        department: text(dto.department),
        doctor: text(dto.doctor),
        chiefComplaint,
        management,
        admittedAt: optionalDate(dto.admittedAt, "admittedAt"),
        dischargedAt: optionalDate(dto.dischargedAt, "dischargedAt"),
        admissionNo: text(dto.admissionNo),
        dischargeSummaryPath: text(dto.dischargeSummaryPath),
        note: text(dto.note),
      }),
    );
  }

  /** 按用户过滤 + 倒序（visitDate DESC, createdAt DESC）；type/from/to 非法一律 400。 */
  async listEncounters(
    appUserId: string,
    filter: { type?: string; from?: string; to?: string } = {},
  ): Promise<EncounterEntity[]> {
    const where: FindOptionsWhere<EncounterEntity> = { appUserId };
    const type = text(filter.type);
    if (type) where.encounterType = parseEncounterType(type);
    dateRange(where, "visitDate", optionalDate(filter.from, "from"), optionalDate(filter.to, "to"));
    return this.encounters.find({
      where,
      order: { visitDate: "DESC", createdAt: "DESC" },
    });
  }

  async getEncounter(appUserId: string, id: string): Promise<EncounterEntity> {
    return this.requireOwnedEncounter(appUserId, id);
  }

  async updateEncounter(
    appUserId: string,
    id: string,
    dto: UpdateEncounterDto,
  ): Promise<EncounterEntity> {
    const row = await this.requireOwnedEncounter(appUserId, id);
    const patch: Partial<EncounterEntity> = {};
    if (dto.visitDate !== undefined) patch.visitDate = requireDate(dto.visitDate, "visitDate");
    if (dto.encounterType !== undefined)
      patch.encounterType = parseEncounterType(dto.encounterType);
    if (dto.facility !== undefined) patch.facility = text(dto.facility);
    if (dto.department !== undefined) patch.department = text(dto.department);
    if (dto.doctor !== undefined) patch.doctor = text(dto.doctor);
    if (dto.chiefComplaint !== undefined) patch.chiefComplaint = text(dto.chiefComplaint);
    if (dto.management !== undefined) patch.management = text(dto.management);
    if (dto.admittedAt !== undefined) patch.admittedAt = optionalDate(dto.admittedAt, "admittedAt");
    if (dto.dischargedAt !== undefined) {
      patch.dischargedAt = optionalDate(dto.dischargedAt, "dischargedAt");
    }
    if (dto.admissionNo !== undefined) patch.admissionNo = text(dto.admissionNo);
    if (dto.dischargeSummaryPath !== undefined) {
      patch.dischargeSummaryPath = text(dto.dischargeSummaryPath);
    }
    if (dto.note !== undefined) patch.note = text(dto.note);
    const merged = { ...row, ...patch };
    if (!merged.chiefComplaint && !merged.management) {
      throw new BadRequestException("chiefComplaint or management required");
    }
    return this.encounters.save({ ...merged, id: row.id, appUserId: row.appUserId });
  }

  private async requireOwnedEncounter(appUserId: string, id: string): Promise<EncounterEntity> {
    const row = await this.encounters.findOne({ where: { id } });
    if (!row || row.appUserId !== appUserId) {
      throw new NotFoundException(`encounter ${id} not found`);
    }
    return row;
  }

  // ---------- 疫苗接种 / 感染筛查 ----------

  async createImmunization(
    appUserId: string,
    dto: CreateImmunizationDto,
  ): Promise<ImmunizationEntity> {
    const recordDate = requireDate(dto.recordDate, "recordDate");
    const item = text(dto.item);
    if (!item) throw new BadRequestException("item required");
    return this.immunizations.save(
      this.immunizations.create({
        appUserId,
        recordDate,
        category: dto.category === undefined ? "vaccine" : parseImmunizationCategory(dto.category),
        item,
        doseNo: intInRange(dto.doseNo, "doseNo", 1, 99),
        result: text(dto.result),
        note: text(dto.note),
      }),
    );
  }

  /** 按用户过滤 + 倒序（recordDate DESC, createdAt DESC）；category 非法一律 400。 */
  async listImmunizations(
    appUserId: string,
    filter: { category?: string } = {},
  ): Promise<ImmunizationEntity[]> {
    const category = text(filter.category);
    return this.immunizations.find({
      where: category
        ? { appUserId, category: parseImmunizationCategory(category) }
        : { appUserId },
      order: { recordDate: "DESC", createdAt: "DESC" },
    });
  }

  async getImmunization(appUserId: string, id: string): Promise<ImmunizationEntity> {
    return this.requireOwnedImmunization(appUserId, id);
  }

  async updateImmunization(
    appUserId: string,
    id: string,
    dto: UpdateImmunizationDto,
  ): Promise<ImmunizationEntity> {
    const row = await this.requireOwnedImmunization(appUserId, id);
    const patch: Partial<ImmunizationEntity> = {};
    if (dto.recordDate !== undefined) patch.recordDate = requireDate(dto.recordDate, "recordDate");
    if (dto.category !== undefined) patch.category = parseImmunizationCategory(dto.category);
    if (dto.item !== undefined) {
      const item = text(dto.item);
      if (!item) throw new BadRequestException("item required");
      patch.item = item;
    }
    if (dto.doseNo !== undefined) patch.doseNo = intInRange(dto.doseNo, "doseNo", 1, 99);
    if (dto.result !== undefined) patch.result = text(dto.result);
    if (dto.note !== undefined) patch.note = text(dto.note);
    return this.immunizations.save({ ...row, ...patch, id: row.id, appUserId: row.appUserId });
  }

  private async requireOwnedImmunization(
    appUserId: string,
    id: string,
  ): Promise<ImmunizationEntity> {
    const row = await this.immunizations.findOne({ where: { id } });
    if (!row || row.appUserId !== appUserId) {
      throw new NotFoundException(`immunization ${id} not found`);
    }
    return row;
  }

  // ---------- 营养状态 ----------

  async createNutritionRecord(
    appUserId: string,
    dto: CreateNutritionRecordDto,
  ): Promise<NutritionRecordEntity> {
    const recordDate = requireDate(dto.recordDate, "recordDate");
    const weightKg = numInRange(dto.weightKg, "weightKg", WEIGHT_MIN_KG, WEIGHT_MAX_KG);
    const heightCm = numInRange(dto.heightCm, "heightCm", HEIGHT_MIN_CM, HEIGHT_MAX_CM);
    const bmi = resolveBmi(weightKg, heightCm, numInRange(dto.bmi, "bmi", BMI_MIN, BMI_MAX));
    const dietStart = optionalDate(dto.dietStart, "dietStart");
    const dietEnd = optionalDate(dto.dietEnd, "dietEnd");
    if (dietStart && dietEnd && dietEnd < dietStart) {
      throw new BadRequestException("dietEnd must not be earlier than dietStart");
    }
    return this.nutrition.save(
      this.nutrition.create({
        appUserId,
        recordDate,
        weightKg,
        heightCm,
        bmi,
        specialDiet: text(dto.specialDiet),
        dietStart,
        dietEnd,
        note: text(dto.note),
      }),
    );
  }

  /** 按用户过滤 + 倒序（recordDate DESC, createdAt DESC）；from/to 非法一律 400。 */
  async listNutritionRecords(
    appUserId: string,
    filter: { from?: string; to?: string } = {},
  ): Promise<NutritionRecordEntity[]> {
    const where: FindOptionsWhere<NutritionRecordEntity> = { appUserId };
    dateRange(
      where,
      "recordDate",
      optionalDate(filter.from, "from"),
      optionalDate(filter.to, "to"),
    );
    return this.nutrition.find({
      where,
      order: { recordDate: "DESC", createdAt: "DESC" },
    });
  }

  async getNutritionRecord(appUserId: string, id: string): Promise<NutritionRecordEntity> {
    return this.requireOwnedNutrition(appUserId, id);
  }

  async updateNutritionRecord(
    appUserId: string,
    id: string,
    dto: UpdateNutritionRecordDto,
  ): Promise<NutritionRecordEntity> {
    const row = await this.requireOwnedNutrition(appUserId, id);
    const patch: Partial<NutritionRecordEntity> = {};
    if (dto.recordDate !== undefined) patch.recordDate = requireDate(dto.recordDate, "recordDate");
    if (dto.weightKg !== undefined) {
      patch.weightKg = numInRange(dto.weightKg, "weightKg", WEIGHT_MIN_KG, WEIGHT_MAX_KG);
    }
    if (dto.heightCm !== undefined) {
      patch.heightCm = numInRange(dto.heightCm, "heightCm", HEIGHT_MIN_CM, HEIGHT_MAX_CM);
    }
    const weightKg = dto.weightKg !== undefined ? patch.weightKg! : row.weightKg;
    const heightCm = dto.heightCm !== undefined ? patch.heightCm! : row.heightCm;
    const explicitBmi = dto.bmi !== undefined ? numInRange(dto.bmi, "bmi", BMI_MIN, BMI_MAX) : null;
    if (dto.bmi !== undefined || dto.weightKg !== undefined || dto.heightCm !== undefined) {
      patch.bmi = resolveBmi(weightKg, heightCm, explicitBmi);
    }
    if (dto.specialDiet !== undefined) patch.specialDiet = text(dto.specialDiet);
    if (dto.dietStart !== undefined) patch.dietStart = optionalDate(dto.dietStart, "dietStart");
    if (dto.dietEnd !== undefined) patch.dietEnd = optionalDate(dto.dietEnd, "dietEnd");
    if (dto.note !== undefined) patch.note = text(dto.note);
    const merged = { ...row, ...patch };
    if (merged.dietStart && merged.dietEnd && merged.dietEnd < merged.dietStart) {
      throw new BadRequestException("dietEnd must not be earlier than dietStart");
    }
    return this.nutrition.save({ ...merged, id: row.id, appUserId: row.appUserId });
  }

  private async requireOwnedNutrition(
    appUserId: string,
    id: string,
  ): Promise<NutritionRecordEntity> {
    const row = await this.nutrition.findOne({ where: { id } });
    if (!row || row.appUserId !== appUserId) {
      throw new NotFoundException(`nutrition record ${id} not found`);
    }
    return row;
  }

  // ---------- 心理筛查 ----------

  async createPsychCheck(appUserId: string, dto: CreatePsychCheckDto): Promise<PsychCheckEntity> {
    const checkDate = requireDate(dto.checkDate, "checkDate");
    const phq2 = intInRange(dto.phq2, "phq2", 0, PSYCH_SCORE_MAX);
    const gad2 = intInRange(dto.gad2, "gad2", 0, PSYCH_SCORE_MAX);
    const workAffectedDays = intInRange(
      dto.workAffectedDays,
      "workAffectedDays",
      0,
      WORK_AFFECTED_DAYS_MAX,
    );
    if (phq2 === null && gad2 === null && workAffectedDays === null) {
      throw new BadRequestException("at least one of phq2 / gad2 / workAffectedDays required");
    }
    return this.psych.save(
      this.psych.create({
        appUserId,
        checkDate,
        phq2,
        gad2,
        workAffectedDays,
        note: text(dto.note),
      }),
    );
  }

  /** 按用户过滤 + 倒序（checkDate DESC, createdAt DESC）。 */
  async listPsychChecks(appUserId: string): Promise<PsychCheckEntity[]> {
    return this.psych.find({
      where: { appUserId },
      order: { checkDate: "DESC", createdAt: "DESC" },
    });
  }

  async getPsychCheck(appUserId: string, id: string): Promise<PsychCheckEntity> {
    return this.requireOwnedPsychCheck(appUserId, id);
  }

  async updatePsychCheck(
    appUserId: string,
    id: string,
    dto: UpdatePsychCheckDto,
  ): Promise<PsychCheckEntity> {
    const row = await this.requireOwnedPsychCheck(appUserId, id);
    const patch: Partial<PsychCheckEntity> = {};
    if (dto.checkDate !== undefined) patch.checkDate = requireDate(dto.checkDate, "checkDate");
    if (dto.phq2 !== undefined) patch.phq2 = intInRange(dto.phq2, "phq2", 0, PSYCH_SCORE_MAX);
    if (dto.gad2 !== undefined) patch.gad2 = intInRange(dto.gad2, "gad2", 0, PSYCH_SCORE_MAX);
    if (dto.workAffectedDays !== undefined) {
      patch.workAffectedDays = intInRange(
        dto.workAffectedDays,
        "workAffectedDays",
        0,
        WORK_AFFECTED_DAYS_MAX,
      );
    }
    if (dto.note !== undefined) patch.note = text(dto.note);
    const merged = { ...row, ...patch };
    if (merged.phq2 === null && merged.gad2 === null && merged.workAffectedDays === null) {
      throw new BadRequestException("at least one of phq2 / gad2 / workAffectedDays required");
    }
    return this.psych.save({ ...merged, id: row.id, appUserId: row.appUserId });
  }

  private async requireOwnedPsychCheck(appUserId: string, id: string): Promise<PsychCheckEntity> {
    const row = await this.psych.findOne({ where: { id } });
    if (!row || row.appUserId !== appUserId) {
      throw new NotFoundException(`psych check ${id} not found`);
    }
    return row;
  }
}
