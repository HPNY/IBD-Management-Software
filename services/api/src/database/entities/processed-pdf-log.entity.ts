/**
 * R14-15：已处理 PDF 清单（PRD §2.1.6.2）服务端化。
 *
 * 「用完即删」只删云端原件，**不删本表**：删掉原件之后仍能回答
 * 「这份报告处理过没有、解析出了什么」（§2.1.6.4 档案可追溯）。
 *
 * 去重键规则与 App 同源（`apps/mobile/lib/core/parse/processed_pdf.dart`）：
 * 检验 = 日期 + 项目名（排序去重），检查 = 日期 + 检查类型/部位；
 * 唯一键 (appUserId, dedupeKey) —— 同一份报告重复上传不新增行，
 * 服务端按 `created=false` 返回，客户端据此提示「重复跳过」。
 */
import {
  Column,
  CreateDateColumn,
  Entity,
  Index,
  PrimaryGeneratedColumn,
  UpdateDateColumn,
} from "typeorm";

/** 已处理状态（与 App `ProcessedPdfStatus` 同源）。 */
export const PROCESSED_PDF_STATUSES = [
  "done",
  "updated",
  "skipped_duplicate",
  "failed",
  "pending",
] as const;

export type ProcessedPdfStatusCode = (typeof PROCESSED_PDF_STATUSES)[number];

/** 报告大类：检验 / 检查（与 App `ProcessedPdfKind` 同源）。 */
export const PROCESSED_PDF_KINDS = ["lab", "exam"] as const;

export type ProcessedPdfKindCode = (typeof PROCESSED_PDF_KINDS)[number];

@Entity("processed_pdf_log")
@Index("IDX_processed_pdf_user_dedupe", ["appUserId", "dedupeKey"], { unique: true })
@Index("IDX_processed_pdf_user_at", ["appUserId", "processedAt"])
export class ProcessedPdfLogEntity {
  @PrimaryGeneratedColumn("uuid")
  id: string;

  @Index()
  @Column({ type: "uuid" })
  appUserId: string;

  @Column({ type: "varchar", length: 512 })
  fileName: string;

  /** 文件大小（字节）；未记录为 NULL。 */
  @Column({ type: "bigint", nullable: true })
  fileSize: number | null;

  /** 报告日期（YYYY-MM-DD）；未知留 NULL，不写空串。 */
  @Column({ type: "date", nullable: true })
  reportDate: string | null;

  @Column({ type: "varchar", length: 16, default: "lab" })
  kind: ProcessedPdfKindCode;

  /** 去重键：lab = 日期+项目，exam = 日期+类型/部位。 */
  @Column({ type: "varchar", length: 255 })
  dedupeKey: string;

  @Column({ type: "timestamp", default: () => "now()" })
  processedAt: Date;

  @Column({ type: "varchar", length: 32, default: "done" })
  status: ProcessedPdfStatusCode;

  /** 解析结果摘要（JSON），原件删除后仍可回答「解析出了什么」。 */
  @Column({ type: "jsonb", nullable: true })
  resultJson: unknown | null;

  @Column({ type: "text", nullable: true })
  note: string | null;

  @CreateDateColumn()
  createdAt: Date;

  @UpdateDateColumn()
  updatedAt: Date;
}
