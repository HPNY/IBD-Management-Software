/**
 * R14-16：检查/影像报告服务端解析管线。
 *
 * 落点（PRD §2.1.5）：
 *   文字型 → parseText：五层日期 / 六值类型 / 字段摘录（exam-parse.rules.ts）
 *            → 齐全则写 exams（ExamService 的 exam|日期|typeCode 幂等键）
 *            → 缺日期或缺关键结论则入 parse_review_queue（ParseReviewService）
 *   图片型 → parseImage：先 OCR（ocr.ts，tesseract 可选），OCR 不可用或无文本
 *            → 同样入待核对队列，不静默丢弃。
 * 每一步都写 processed_pdf_log（done / skipped_duplicate / failed）。
 */
import { BadRequestException, Injectable, Logger } from "@nestjs/common";
import { ExamService, buildExamClientKey } from "../exam/exam.service";
import { ParseReviewService } from "../parse-review/parse-review.service";
import {
  draftNote,
  draftSummary,
  missingExamFields,
  splitExamReports,
  type ExamParseDraft,
} from "./exam-parse.rules";
import { ocrImage, resolveOcrStatus, type OcrStatus } from "./ocr";

const MAX_TEXT_CHARS = 500_000;

export interface ParseExamTextDto {
  patientId?: string;
  /** 报告正文（客户端已抽好文本层，或外部 OCR 结果）。 */
  text: string;
  /** 报告原文件名，用于日期第五层与待核对队列定位。 */
  fileName?: string | null;
  /** 报告索引（对象键/相对路径），只存索引不存原件。 */
  reportPath?: string | null;
  reportOriginDeleted?: boolean;
  deviceId?: string;
  /** 文本来源：manual（客户端抽取）| ocr（外部 OCR）。缺省 manual。 */
  source?: string | null;
}

export interface ParseExamImageDto {
  patientId?: string;
  /** 图片 base64（可带 data: 前缀）。与 imagePath 二选一。 */
  imageBase64?: string;
  /** 服务端本地图片路径（仅当服务端可访问该路径时）。 */
  imagePath?: string;
  fileName?: string | null;
  reportPath?: string | null;
  reportOriginDeleted?: boolean;
}

export type ExamIngestStatus = "created" | "duplicate" | "needs_review";

export interface ExamIngestOutcome {
  status: ExamIngestStatus;
  fileName: string | null;
  date: string | null;
  typeCode: string;
  dateSource: string | null;
  /** 入队时给出缺失项与原因，其余情况为 []。 */
  missingFields: string[];
  reason: string | null;
  examId: string | null;
  summary: string;
}

export interface ParseExamResult {
  drafts: number;
  created: number;
  duplicates: number;
  needsReview: number;
  outcomes: ExamIngestOutcome[];
}

function requireText(value: unknown, field: string): string {
  const text = typeof value === "string" ? value.trim() : "";
  if (!text) throw new BadRequestException(field + " is required");
  return text;
}

function optionalText(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const text = value.trim();
  return text ? text : null;
}

function fileNameOf(input: string | null | undefined, fallback: string): string {
  return optionalText(input) ?? fallback;
}

@Injectable()
export class ExamParseService {
  private readonly logger = new Logger(ExamParseService.name);

  constructor(
    private readonly exams: ExamService,
    private readonly reviews: ParseReviewService,
  ) {}

  /** OCR 引擎状态：供客户端/运维判断图片型报告能否自动解析。 */
  ocrStatus(): OcrStatus {
    return resolveOcrStatus();
  }

  /** 文字型报告：文本 → 结构化 → 落库/入队。 */
  async parseText(userId: string, dto: ParseExamTextDto): Promise<ParseExamResult> {
    const text = requireText(dto?.text, "text");
    if (text.length > MAX_TEXT_CHARS) {
      throw new BadRequestException("text exceeds " + MAX_TEXT_CHARS + " chars");
    }
    const fileName = fileNameOf(dto.fileName, "inline-report");
    const source = optionalText(dto.source) ?? "manual";
    let drafts: ExamParseDraft[];
    try {
      drafts = splitExamReports(text, fileName);
    } catch (err) {
      const reason = "解析失败：" + (err instanceof Error ? err.message : String(err));
      const outcome = await this.enqueueReview(userId, {
        fileName,
        reportPath: optionalText(dto.reportPath),
        missingFields: ["解析结果"],
        reason,
        draft: null,
      });
      return { drafts: 0, created: 0, duplicates: 0, needsReview: 1, outcomes: [outcome] };
    }

    const outcomes: ExamIngestOutcome[] = [];
    for (const draft of drafts) {
      outcomes.push(
        await this.ingestDraft(userId, draft, {
          fileName,
          reportPath: optionalText(dto.reportPath),
          reportOriginDeleted: dto.reportOriginDeleted ?? false,
          deviceId: optionalText(dto.deviceId) ?? "server",
          source,
        }),
      );
    }
    return {
      drafts: drafts.length,
      created: outcomes.filter((o) => o.status === "created").length,
      duplicates: outcomes.filter((o) => o.status === "duplicate").length,
      needsReview: outcomes.filter((o) => o.status === "needs_review").length,
      outcomes,
    };
  }

  /** 图片型报告：OCR → 复用 parseText 的解析与落库口径。 */
  async parseImage(userId: string, dto: ParseExamImageDto): Promise<ParseExamResult & {
    ocr: { engine: string; ok: boolean; reason: string | null };
  }> {
    const fileName = fileNameOf(dto?.fileName, "inline-image");
    const base64 = optionalText(dto?.imageBase64);
    const imagePath = optionalText(dto?.imagePath);
    if (!base64 && !imagePath) {
      throw new BadRequestException("imageBase64 or imagePath is required");
    }
    const ocr = ocrImage({ base64: base64 ?? undefined, imagePath: imagePath ?? undefined });
    if (!ocr.ok) {
      const outcome = await this.enqueueReview(userId, {
        fileName,
        reportPath: optionalText(dto.reportPath),
        missingFields: ["图片识别"],
        reason: "图片识别失败：" + ocr.reason,
        draft: null,
      });
      return {
        drafts: 0,
        created: 0,
        duplicates: 0,
        needsReview: 1,
        outcomes: [outcome],
        ocr: { engine: ocr.engine, ok: false, reason: ocr.reason },
      };
    }
    const parsed = await this.parseText(userId, {
      patientId: dto.patientId,
      text: ocr.text,
      fileName,
      reportPath: dto.reportPath,
      reportOriginDeleted: dto.reportOriginDeleted,
      deviceId: "server",
      source: "ocr",
    });
    return { ...parsed, ocr: { engine: ocr.engine, ok: true, reason: null } };
  }

  /** 单份草稿：齐全写 exams，缺项入待核对队列。 */
  private async ingestDraft(
    userId: string,
    draft: ExamParseDraft,
    ctx: {
      fileName: string;
      reportPath: string | null;
      reportOriginDeleted: boolean;
      deviceId: string;
      source: string;
    },
  ): Promise<ExamIngestOutcome> {
    const missing = missingExamFields(draft);
    const base = {
      fileName: ctx.fileName,
      date: draft.dateIso,
      typeCode: draft.typeCode,
      dateSource: draft.dateSource,
      summary: draftSummary(draft),
    };

    if (missing.length) {
      const outcome = await this.enqueueReview(userId, {
        fileName: ctx.fileName,
        reportPath: ctx.reportPath,
        missingFields: missing,
        reason: "缺少：" + missing.join("、"),
        draft,
      });
      return { ...base, ...outcome };
    }

    const note = draftNote(draft);
    const dateIso = draft.dateIso as string;
    const saved = await this.exams.create(userId, {
      date: dateIso,
      type: draft.type || draft.title || ctx.fileName,
      typeCode: draft.typeCode,
      bodyPart: draft.bodyPart,
      findings: draft.findings,
      diagnosis: draft.diagnosis,
      activityScore:
        draft.scoreType && draft.scoreRaw
          ? {
              scoreType: draft.scoreType,
              scoreValue: draft.scoreValue,
              scoreRaw: draft.scoreRaw,
              tableVersion: null,
            }
          : null,
      reportPath: ctx.reportPath,
      reportOriginDeleted: ctx.reportOriginDeleted,
      deviceId: ctx.deviceId,
    });

    const dedupeKey = buildExamClientKey(dateIso, draft.typeCode);
    await this.reviews.upsertProcessed(userId, {
      fileName: ctx.fileName,
      reportDate: dateIso,
      kind: "exam",
      dedupeKey,
      status: saved.duplicate ? "skipped_duplicate" : "done",
      resultJson: {
        source: ctx.source,
        typeCode: draft.typeCode,
        dateSource: draft.dateSource,
        scoreType: draft.scoreType,
        note,
      },
      note: saved.duplicate ? "同日期同类型已存在，未新增行" : note,
    });

    this.logger.log(
      "exam parse " +
        (saved.duplicate ? "duplicate" : "created") +
        " " + dateIso + " " + draft.typeCode + " " + ctx.fileName,
    );

    return {
      ...base,
      status: saved.duplicate ? "duplicate" : "created",
      missingFields: [],
      reason: null,
      examId: saved.id,
    };
  }

  /** 入待核对队列 + 已处理清单记 failed，两步都不静默。 */
  private async enqueueReview(
    userId: string,
    input: {
      fileName: string;
      reportPath: string | null;
      missingFields: string[];
      reason: string;
      draft: ExamParseDraft | null;
    },
  ): Promise<ExamIngestOutcome> {
    const draft = input.draft;
    await this.reviews.upsertQueue(userId, {
      fileName: input.fileName,
      pdfPath: input.reportPath,
      missingFields: input.missingFields,
      reason: input.reason,
      status: "pending",
      note: draft ? draftSummary(draft) : null,
    });
    await this.reviews.upsertProcessed(userId, {
      fileName: input.fileName,
      reportDate: draft?.dateIso ?? null,
      kind: "exam",
      dedupeKey: draft?.dateIso
        ? "exam|" + draft.dateIso + "|" + draft.typeCode
        : "exam|nodate|" + input.fileName,
      status: "failed",
      resultJson: {
        missingFields: input.missingFields,
        reason: input.reason,
        typeCode: draft?.typeCode ?? null,
        dateSource: draft?.dateSource ?? null,
      },
      note: input.reason,
    });
    return {
      status: "needs_review",
      fileName: input.fileName,
      date: draft?.dateIso ?? null,
      typeCode: draft?.typeCode ?? "other",
      dateSource: draft?.dateSource ?? null,
      missingFields: input.missingFields,
      reason: input.reason,
      examId: null,
      summary: draft ? draftSummary(draft) : "",
    };
  }
}
