/**
 * R14-15：解析待核对队列（PRD §2.1.6.1）服务端化。
 *
 * 口径与 App 同源（`apps/mobile/lib/core/parse/parse_review.dart`）：
 * - 状态只有两值：`pending`（待核对）/ `manual_fixed`（已人工修正），
 *   额外允许 `dismissed`（用户明确忽略，不算修正）；
 * - 同一文件重复失败**合并计数**（`failCount` 累加、不新增行），
 *   唯一键为 (appUserId, fileName)；
 * - `jobId` 记录来源解析任务，`confirm` 时据此把队列行转为 `manual_fixed`，
 *   这是 `parse_jobs.status = 'awaiting_review'` 首次真正被赋值的落点；
 * - 归属：`appUserId` 对齐 JWT 身份，所有读写按它过滤，越权一律 404。
 */
import {
  Column,
  CreateDateColumn,
  Entity,
  Index,
  PrimaryGeneratedColumn,
  UpdateDateColumn,
} from "typeorm";

/** 待核对队列状态（与 App `ParseReviewStatus` 同源，dismissed 为服务端补充）。 */
export const PARSE_REVIEW_STATUSES = ["pending", "manual_fixed", "dismissed"] as const;

export type ParseReviewStatusCode = (typeof PARSE_REVIEW_STATUSES)[number];

@Entity("parse_review_queue")
@Index("IDX_parse_review_user_file", ["appUserId", "fileName"], { unique: true })
@Index("IDX_parse_review_user_status", ["appUserId", "status"])
export class ParseReviewQueueEntity {
  @PrimaryGeneratedColumn("uuid")
  id: string;

  @Index()
  @Column({ type: "uuid" })
  appUserId: string;

  /** 来源解析任务（可空：客户端也可能直接登记一条待核对）。 */
  @Column({ type: "uuid", nullable: true })
  parseJobId: string | null;

  @Column({ type: "varchar", length: 512 })
  fileName: string;

  @Column({ type: "varchar", length: 1024, nullable: true })
  pdfPath: string | null;

  /** 已识别字段（JSON 数组字符串，便于人工补录时对照）。 */
  @Column({ type: "jsonb", nullable: true })
  recognizedFields: unknown[] | null;

  /** 缺失字段（JSON 数组字符串）。 */
  @Column({ type: "jsonb", nullable: true })
  missingFields: unknown[] | null;

  @Column({ type: "text", nullable: true })
  reason: string | null;

  @Column({ type: "varchar", length: 32, default: "pending" })
  status: ParseReviewStatusCode;

  @Column({ type: "integer", default: 1 })
  failCount: number;

  @Column({ type: "text", nullable: true })
  note: string | null;

  @CreateDateColumn()
  createdAt: Date;

  @UpdateDateColumn()
  updatedAt: Date;
}
