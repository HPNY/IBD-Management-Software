import { BadRequestException, Injectable, NotFoundException } from "@nestjs/common";
import { InjectRepository } from "@nestjs/typeorm";
import { Repository } from "typeorm";
import {
  PARSE_REVIEW_STATUSES,
  ParseReviewQueueEntity,
  ProcessedPdfLogEntity,
  PROCESSED_PDF_KINDS,
  PROCESSED_PDF_STATUSES,
} from "../../database/entities";
import type { ParseReviewStatusCode, ProcessedPdfKindCode, ProcessedPdfStatusCode } from "../../database/entities";

/**
 * R14-15：解析核对队列 + 已处理 PDF 清单。
 *
 * 与 App 同源的三条硬口径：
 * 1. 同一文件重复失败**合并计数**（failCount 累加），不新增行；
 * 2. 同一份报告重复上传（dedupeKey 相同）**不新增行**，返回 created=false；
 * 3. 归属按 appUserId 过滤，越权一律 404（不泄露存在性）。
 *
 * 这里只负责「队列与清单」本身；解析仍在 parse 模块，本服务通过
 * `resolveByJob` 与 `enqueueForJob` 与其对接（`awaiting_review` 落点）。
 */
export interface UpsertReviewInput {
  fileName?: string;
  parseJobId?: string | null;
  pdfPath?: string | null;
  recognizedFields?: string[] | null;
  missingFields?: string[] | null;
  reason?: string | null;
  status?: string;
  note?: string | null;
}

export interface UpdateReviewInput {
  status?: string;
  note?: string | null;
  reason?: string | null;
  missingFields?: string[] | null;
}

export interface UpsertProcessedInput {
  fileName?: string;
  fileSize?: number | string | null;
  reportDate?: string | null;
  kind?: string;
  dedupeKey?: string;
  status?: string;
  resultJson?: unknown;
  note?: string | null;
  processedAt?: string | null;
}

const DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/;

function requireText(value: string | undefined | null, field: string, max = 512): string {
  const text = (value ?? "").trim();
  if (!text) throw new BadRequestException(field + " required");
  if (text.length > max) throw new BadRequestException(field + " too long (max " + max + ")");
  return text;
}

function optionalText(value: string | null | undefined, max = 2000): string | null {
  if (value === null || value === undefined) return null;
  const text = String(value).trim();
  if (!text) return null;
  if (text.length > max) throw new BadRequestException("text too long (max " + max + ")");
  return text;
}

function assertReviewStatus(value: string | undefined | null): ParseReviewStatusCode | undefined {
  if (value === undefined || value === null || value === "") return undefined;
  const code = String(value).trim();
  if (!PARSE_REVIEW_STATUSES.includes(code as ParseReviewStatusCode)) {
    throw new BadRequestException(
      "status must be one of " + PARSE_REVIEW_STATUSES.join("/") + "; got " + code,
    );
  }
  return code as ParseReviewStatusCode;
}

function assertProcessedStatus(value: string | undefined | null): ProcessedPdfStatusCode {
  const code = (value ?? "done").trim();
  if (!PROCESSED_PDF_STATUSES.includes(code as ProcessedPdfStatusCode)) {
    throw new BadRequestException(
      "status must be one of " + PROCESSED_PDF_STATUSES.join("/") + "; got " + code,
    );
  }
  return code as ProcessedPdfStatusCode;
}

function assertKind(value: string | undefined | null): ProcessedPdfKindCode {
  const code = (value ?? "lab").trim();
  if (!PROCESSED_PDF_KINDS.includes(code as ProcessedPdfKindCode)) {
    throw new BadRequestException(
      "kind must be one of " + PROCESSED_PDF_KINDS.join("/") + "; got " + code,
    );
  }
  return code as ProcessedPdfKindCode;
}

function assertDate(value: string | null | undefined, field: string): string | null {
  if (value === null || value === undefined || value === "") return null;
  const text = String(value).trim().slice(0, 10);
  if (!DATE_PATTERN.test(text)) throw new BadRequestException(field + " must be YYYY-MM-DD");
  return text;
}

function normalizeStrings(value: string[] | null | undefined): string[] | null {
  if (value === null || value === undefined) return null;
  if (!Array.isArray(value)) throw new BadRequestException("expected an array of strings");
  return value.map((v) => String(v).trim()).filter((v) => v.length > 0);
}

@Injectable()
export class ParseReviewService {
  constructor(
    @InjectRepository(ParseReviewQueueEntity)
    private readonly queue: Repository<ParseReviewQueueEntity>,
    @InjectRepository(ProcessedPdfLogEntity)
    private readonly processed: Repository<ProcessedPdfLogEntity>,
  ) {}

  /** 入队（或累加同一文件的失败次数）。 */
  async upsertQueue(userId: string, input: UpsertReviewInput) {
    const fileName = requireText(input.fileName, "fileName");
    const status = assertReviewStatus(input.status);
    const missingFields = normalizeStrings(input.missingFields);
    const recognizedFields = normalizeStrings(input.recognizedFields);
    const reason = optionalText(input.reason);
    const note = optionalText(input.note);
    const pdfPath = optionalText(input.pdfPath, 1024);
    const parseJobId = input.parseJobId ? String(input.parseJobId) : null;

    const existing = await this.queue.findOne({
      where: { appUserId: userId, fileName },
    });
    if (existing) {
      const merged = await this.queue.save({
        ...existing,
        parseJobId: parseJobId ?? existing.parseJobId,
        pdfPath: pdfPath ?? existing.pdfPath,
        recognizedFields: recognizedFields ?? existing.recognizedFields,
        missingFields: missingFields ?? existing.missingFields,
        reason: reason ?? existing.reason,
        status: status ?? existing.status,
        note: note ?? existing.note,
        failCount: (existing.failCount ?? 0) + 1,
      });
      return { created: false, item: merged };
    }

    const entity = await this.queue.save(
      this.queue.create({
        appUserId: userId,
        parseJobId,
        fileName,
        pdfPath,
        recognizedFields,
        missingFields,
        reason,
        status: status ?? "pending",
        failCount: 1,
        note,
      }),
    );
    return { created: true, item: entity };
  }

  /** 列队；status 可选（pending / manual_fixed / dismissed）。 */
  async listQueue(userId: string, status?: string): Promise<ParseReviewQueueEntity[]> {
    const code = assertReviewStatus(status);
    return this.queue.find({
      where: { appUserId: userId, ...(code ? { status: code } : {}) },
      order: { createdAt: "DESC" },
      take: 200,
    });
  }

  async getQueue(userId: string, id: string): Promise<ParseReviewQueueEntity> {
    const row = await this.queue.findOne({ where: { id, appUserId: userId } });
    if (!row) throw new NotFoundException("parse review item " + id + " not found");
    return row;
  }

  /** 更新状态/备注（人工修正、忽略、补充缺失字段）。 */
  async updateQueue(userId: string, id: string, input: UpdateReviewInput) {
    const row = await this.getQueue(userId, id);
    const status = assertReviewStatus(input.status);
    if (status) row.status = status;
    if (input.note !== undefined) row.note = optionalText(input.note);
    if (input.reason !== undefined) row.reason = optionalText(input.reason);
    if (input.missingFields !== undefined) row.missingFields = normalizeStrings(input.missingFields);
    return this.queue.save(row);
  }

  /** 解析任务确认后闭合队列：该 job 的 pending 行转 manual_fixed。 */
  async resolveByJob(userId: string, jobId: string, status: ParseReviewStatusCode = "manual_fixed") {
    const rows = await this.queue.find({
      where: { appUserId: userId, parseJobId: jobId, status: "pending" },
    });
    if (!rows.length) return { resolved: 0 };
    for (const row of rows) row.status = status;
    await this.queue.save(rows);
    return { resolved: rows.length };
  }

  /** 已处理清单入账；dedupeKey 重复时不新增行。 */
  async upsertProcessed(userId: string, input: UpsertProcessedInput) {
    const fileName = requireText(input.fileName, "fileName");
    const dedupeKey = requireText(input.dedupeKey, "dedupeKey", 255);
    const kind = assertKind(input.kind);
    const status = assertProcessedStatus(input.status);
    const reportDate = assertDate(input.reportDate, "reportDate");
    const note = optionalText(input.note);
    const fileSize =
      input.fileSize === null || input.fileSize === undefined || input.fileSize === ""
        ? null
        : Number(input.fileSize);
    if (fileSize !== null && (!Number.isFinite(fileSize) || fileSize < 0)) {
      throw new BadRequestException("fileSize must be a non-negative number");
    }
    const processedAt = input.processedAt ? new Date(input.processedAt) : new Date();
    if (Number.isNaN(processedAt.getTime())) {
      throw new BadRequestException("processedAt must be an ISO timestamp");
    }

    const existing = await this.processed.findOne({
      where: { appUserId: userId, dedupeKey },
    });
    if (existing) {
      const merged = await this.processed.save({
        ...existing,
        fileName,
        fileSize: fileSize ?? existing.fileSize,
        reportDate: reportDate ?? existing.reportDate,
        kind,
        status,
        resultJson: input.resultJson ?? existing.resultJson,
        note: note ?? existing.note,
      });
      return { created: false, item: merged };
    }

    const entity = await this.processed.save(
      this.processed.create({
        appUserId: userId,
        fileName,
        fileSize,
        reportDate,
        kind,
        dedupeKey,
        processedAt,
        status,
        resultJson: input.resultJson ?? null,
        note,
      }),
    );
    return { created: true, item: entity };
  }

  async listProcessed(
    userId: string,
    filter: { kind?: string; status?: string; reportDate?: string | null } = {},
  ): Promise<ProcessedPdfLogEntity[]> {
    const kind = filter.kind ? assertKind(filter.kind) : undefined;
    const status = filter.status ? assertProcessedStatus(filter.status) : undefined;
    const reportDate = assertDate(filter.reportDate, "reportDate");
    return this.processed.find({
      where: {
        appUserId: userId,
        ...(kind ? { kind } : {}),
        ...(status ? { status } : {}),
        ...(reportDate ? { reportDate } : {}),
      },
      order: { processedAt: "DESC" },
      take: 200,
    });
  }

  async countPending(userId: string): Promise<number> {
    return this.queue.count({ where: { appUserId: userId, status: "pending" } });
  }
}
