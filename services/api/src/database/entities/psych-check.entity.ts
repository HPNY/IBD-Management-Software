/**
 * R14-13：轻量心理筛查（PsychCheck：PHQ-2 / GAD-2 + 受影响天数）。
 *
 * 口径（PRD §2.7.4、§3.1）：只记录分值与天数，**不给诊断、不给用药建议**；
 * ≥3 分只提示「需要进一步评估（阳性应转完整量表）」。
 *
 * 量程与 App 同源（`apps/mobile/lib/core/records/psych_facts.dart:9-16`）：
 * PHQ-2 / GAD-2 各 2 题、合计 0–6；受影响天数按月度口径 0–31
 * （PRD 明文「原模型块写 0–7 属占位错误，已修正」）。
 * 归属：`appUserId` 直接对齐 JWT 身份，所有读写按它过滤。
 */
import {
  Column,
  CreateDateColumn,
  Entity,
  Index,
  PrimaryGeneratedColumn,
  UpdateDateColumn,
} from "typeorm";

/** PHQ-2 / GAD-2 量程上限（各 2 题、每题 0–3，合计 0–6）。 */
export const PSYCH_SCORE_MAX = 6;

/** 受影响天数上限（月度口径 0–31）。 */
export const WORK_AFFECTED_DAYS_MAX = 31;

@Entity("psych_checks")
@Index("IDX_psych_checks_user_date", ["appUserId", "checkDate"])
export class PsychCheckEntity {
  @PrimaryGeneratedColumn("uuid")
  id: string;

  @Index()
  @Column({ type: "uuid" })
  appUserId: string;

  /** 筛查日期（YYYY-MM-DD）。 */
  @Column({ type: "date" })
  checkDate: string;

  /** PHQ-2 总分（0–6）；未填为 NULL。 */
  @Column({ type: "integer", nullable: true })
  phq2: number | null;

  /** GAD-2 总分（0–6）；未填为 NULL。 */
  @Column({ type: "integer", nullable: true })
  gad2: number | null;

  /** 近一个月内影响工作/日常活动的天数（0–31）；未填为 NULL。 */
  @Column({ type: "integer", nullable: true })
  workAffectedDays: number | null;

  @Column({ type: "text", nullable: true })
  note: string | null;

  @CreateDateColumn()
  createdAt: Date;

  @UpdateDateColumn()
  updatedAt: Date;
}
