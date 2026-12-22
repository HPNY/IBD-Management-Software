import { BadRequestException, Injectable, NotFoundException } from "@nestjs/common";
import { InjectRepository } from "@nestjs/typeorm";
import { Repository } from "typeorm";
import {
  LEGACY_MEDICATION_CHANGE_TYPES,
  MEDICATION_CHANGE_TYPES,
  MONITORING_FREQUENCIES,
  MedicationChangeEntity,
  MedicationChangeTypeCode,
  MonitoringFrequencyCode,
  MonitoringItemEntity,
} from "../../database/entities";

/** 七类变更编码（PRD §2.2.5），导出供控制器/脚本复用。 */
export { LEGACY_MEDICATION_CHANGE_TYPES, MEDICATION_CHANGE_TYPES, MONITORING_FREQUENCIES };
export type { MedicationChangeTypeCode, MonitoringFrequencyCode };

export type CreateMedicationChangeDto = {
  changeDate: string;
  drug: string;
  changeType: string;
  beforeText?: string;
  afterText?: string;
  reason?: string;
  source?: string;
  medicationId?: string;
  note?: string;
};

export type UpdateMedicationChangeDto = Partial<CreateMedicationChangeDto>;

export type CreateMonitoringItemDto = {
  drug: string;
  item: string;
  plannedFrequency?: string;
  lastDate?: string;
  lastResult?: string;
  reviewed?: boolean;
  note?: string;
};

export type UpdateMonitoringItemDto = Partial<CreateMonitoringItemDto>;

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

function text(raw: string | undefined | null): string | null {
  const value = (raw ?? "").toString().trim();
  return value.length ? value : null;
}

/** 与 App 同源：去空白、转小写、`-` 归一为 `_`。 */
function normalizeCode(raw: string | undefined | null): string {
  return (raw ?? "").toString().trim().toLowerCase().replaceAll("-", "_").replaceAll(" ", "");
}

/**
 * 解析变更类型：先认七类编码，再认服务端旧编码（adjust/pause/resume/stop/switch）。
 * 旧编码映射到七类并把原值留档到 legacyCode；其余一律 400（不猜类型）。
 */
export function parseMedicationChangeType(raw: string | undefined | null): {
  code: MedicationChangeTypeCode;
  legacyCode: string | null;
} {
  const normalized = normalizeCode(raw);
  if (!normalized) {
    throw new BadRequestException("changeType required");
  }
  const asSeven = (MEDICATION_CHANGE_TYPES as readonly string[]).includes(normalized)
    ? (normalized as MedicationChangeTypeCode)
    : null;
  if (asSeven) return { code: asSeven, legacyCode: null };
  const legacy = LEGACY_MEDICATION_CHANGE_TYPES[normalized];
  if (legacy) return { code: legacy, legacyCode: normalized };
  throw new BadRequestException(
    `changeType must be one of ${MEDICATION_CHANGE_TYPES.join(", ")}` +
      ` (legacy: ${Object.keys(LEGACY_MEDICATION_CHANGE_TYPES).join(", ")})`,
  );
}

/**
 * 监测频率的宽松归一：去空白/大小写/连字符/下划线，
 * 使 `p-1m`、`P_1M`、`p1m` 都归一到同一个 `p1m`（枚举值本身仍按原样落库）。
 */
function normalizeFrequency(raw: string | undefined | null): string {
  return (raw ?? "")
    .toString()
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]/g, "");
}

/** 解析监测频率：只接受六值枚举（忽略大小写与 `-`/`_`/空白），非法 400。 */
export function parseMonitoringFrequency(raw: string | undefined | null): MonitoringFrequencyCode {
  const normalized = normalizeFrequency(raw);
  for (const code of MONITORING_FREQUENCIES) {
    if (normalizeFrequency(code) === normalized) return code;
  }
  throw new BadRequestException(
    `plannedFrequency must be one of ${MONITORING_FREQUENCIES.join(", ")}`,
  );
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

/**
 * 用药变更史（七类）+ 用药监测清单。
 *
 * 归属口径：两张表都以 `appUserId` 归属（对齐 JWT 身份），
 * 所有查询/更新都先按 appUserId 过滤，越权 id 一律 404（不暴露存在性）。
 */
@Injectable()
export class MedicationHistoryService {
  constructor(
    @InjectRepository(MedicationChangeEntity)
    private readonly changes: Repository<MedicationChangeEntity>,
    @InjectRepository(MonitoringItemEntity)
    private readonly items: Repository<MonitoringItemEntity>,
  ) {}

  // ---------- 七类变更史 ----------

  async createChange(
    appUserId: string,
    dto: CreateMedicationChangeDto,
  ): Promise<MedicationChangeEntity> {
    const drug = text(dto.drug);
    if (!drug) throw new BadRequestException("drug required");
    const changeDate = requireDate(dto.changeDate, "changeDate");
    const parsed = parseMedicationChangeType(dto.changeType);
    return this.changes.save(
      this.changes.create({
        appUserId,
        changeDate,
        drug,
        changeType: parsed.code,
        beforeText: text(dto.beforeText),
        afterText: text(dto.afterText),
        reason: text(dto.reason),
        source: text(dto.source),
        medicationId: text(dto.medicationId),
        note: text(dto.note),
        legacyCode: parsed.legacyCode,
      }),
    );
  }

  /** 按用户过滤 + 倒序；drug 为大小写不敏感的精确匹配（内存过滤，见证据文件边界）。 */
  async listChanges(
    appUserId: string,
    filter: { drug?: string; type?: string } = {},
  ): Promise<MedicationChangeEntity[]> {
    const type = text(filter.type);
    const rows = await this.changes.find({
      where: type ? { appUserId, changeType: parseMedicationChangeType(type).code } : { appUserId },
      order: { changeDate: "DESC", createdAt: "DESC" },
    });
    const drug = text(filter.drug);
    if (!drug) return rows;
    const key = drug.toLowerCase();
    return rows.filter((row) => row.drug.toLowerCase() === key);
  }

  async getChange(appUserId: string, id: string): Promise<MedicationChangeEntity> {
    return this.requireOwnedChange(appUserId, id);
  }

  async updateChange(
    appUserId: string,
    id: string,
    dto: UpdateMedicationChangeDto,
  ): Promise<MedicationChangeEntity> {
    const row = await this.requireOwnedChange(appUserId, id);
    const patch: Partial<MedicationChangeEntity> = {};
    if (dto.changeDate !== undefined) patch.changeDate = requireDate(dto.changeDate, "changeDate");
    if (dto.drug !== undefined) {
      const drug = text(dto.drug);
      if (!drug) throw new BadRequestException("drug required");
      patch.drug = drug;
    }
    if (dto.changeType !== undefined) {
      const parsed = parseMedicationChangeType(dto.changeType);
      patch.changeType = parsed.code;
      patch.legacyCode = parsed.legacyCode;
    }
    if (dto.beforeText !== undefined) patch.beforeText = text(dto.beforeText);
    if (dto.afterText !== undefined) patch.afterText = text(dto.afterText);
    if (dto.reason !== undefined) patch.reason = text(dto.reason);
    if (dto.source !== undefined) patch.source = text(dto.source);
    if (dto.medicationId !== undefined) patch.medicationId = text(dto.medicationId);
    if (dto.note !== undefined) patch.note = text(dto.note);
    return this.changes.save({ ...row, ...patch, id: row.id, appUserId: row.appUserId });
  }

  // ---------- 用药监测清单 ----------

  async createItem(appUserId: string, dto: CreateMonitoringItemDto): Promise<MonitoringItemEntity> {
    const drug = text(dto.drug);
    const item = text(dto.item);
    if (!drug) throw new BadRequestException("drug required");
    if (!item) throw new BadRequestException("item required");
    // 未选择频率：按六值枚举的 as_directed 落库（与 App 默认一致）。
    const plannedFrequency = text(dto.plannedFrequency)
      ? parseMonitoringFrequency(dto.plannedFrequency)
      : "as_directed";
    return this.items.save(
      this.items.create({
        appUserId,
        drug,
        item,
        plannedFrequency,
        lastDate: optionalDate(dto.lastDate, "lastDate"),
        lastResult: text(dto.lastResult),
        reviewed: dto.reviewed ?? false,
        note: text(dto.note),
      }),
    );
  }

  async listItems(
    appUserId: string,
    filter: { drug?: string } = {},
  ): Promise<MonitoringItemEntity[]> {
    const rows = await this.items.find({
      where: { appUserId },
      order: { drug: "ASC", item: "ASC", createdAt: "DESC" },
    });
    const drug = text(filter.drug);
    if (!drug) return rows;
    const key = drug.toLowerCase();
    return rows.filter((row) => row.drug.toLowerCase() === key);
  }

  async getItem(appUserId: string, id: string): Promise<MonitoringItemEntity> {
    return this.requireOwnedItem(appUserId, id);
  }

  async updateItem(
    appUserId: string,
    id: string,
    dto: UpdateMonitoringItemDto,
  ): Promise<MonitoringItemEntity> {
    const row = await this.requireOwnedItem(appUserId, id);
    const patch: Partial<MonitoringItemEntity> = {};
    if (dto.drug !== undefined) {
      const drug = text(dto.drug);
      if (!drug) throw new BadRequestException("drug required");
      patch.drug = drug;
    }
    if (dto.item !== undefined) {
      const item = text(dto.item);
      if (!item) throw new BadRequestException("item required");
      patch.item = item;
    }
    if (dto.plannedFrequency !== undefined && text(dto.plannedFrequency)) {
      patch.plannedFrequency = parseMonitoringFrequency(dto.plannedFrequency);
    }
    if (dto.lastDate !== undefined) patch.lastDate = optionalDate(dto.lastDate, "lastDate");
    if (dto.lastResult !== undefined) patch.lastResult = text(dto.lastResult);
    if (dto.reviewed !== undefined) patch.reviewed = dto.reviewed;
    if (dto.note !== undefined) patch.note = text(dto.note);
    return this.items.save({ ...row, ...patch, id: row.id, appUserId: row.appUserId });
  }

  private async requireOwnedChange(appUserId: string, id: string): Promise<MedicationChangeEntity> {
    const row = await this.changes.findOne({ where: { id } });
    if (!row || row.appUserId !== appUserId) {
      throw new NotFoundException(`medication change ${id} not found`);
    }
    return row;
  }

  private async requireOwnedItem(appUserId: string, id: string): Promise<MonitoringItemEntity> {
    const row = await this.items.findOne({ where: { id } });
    if (!row || row.appUserId !== appUserId) {
      throw new NotFoundException(`monitoring item ${id} not found`);
    }
    return row;
  }
}
