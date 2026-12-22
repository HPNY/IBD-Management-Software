/**
 * V13-22 / R14-14：用药变更史（七类变更事件）。
 *
 * 口径（PRD §2.2.5）：变更史记「方案变化」，与「每一次给药」的注射记录分开；
 * 先写变更史，再更新「当前用药」，当前用药只保留最新方案。
 *
 * 归属：`appUserId` 直接对齐 JWT 身份（不依赖 patient 档案），
 * 所有读写都必须带 appUserId 过滤，防 IDOR。
 */
import {
  Column,
  CreateDateColumn,
  Entity,
  Index,
  PrimaryGeneratedColumn,
  UpdateDateColumn,
} from "typeorm";

/** 七类变更（PRD §2.2.5 顺序），与 App `MedicationChangeType` 同源。 */
export const MEDICATION_CHANGE_TYPES = [
  "start",
  "stop",
  "dose_change",
  "route_change",
  "frequency_change",
  "hold",
  "resume",
] as const;

export type MedicationChangeTypeCode = (typeof MEDICATION_CHANGE_TYPES)[number];

/** 服务端旧编码 → 七类（与 App `kLegacyMedicationChangeTypes` 同源）。 */
export const LEGACY_MEDICATION_CHANGE_TYPES: Record<string, MedicationChangeTypeCode> = {
  adjust: "dose_change",
  pause: "hold",
  resume: "resume",
  stop: "stop",
  switch: "route_change",
};

@Entity("medication_changes")
@Index("IDX_medication_changes_user_date", ["appUserId", "changeDate"])
@Index("IDX_medication_changes_user_drug", ["appUserId", "drug"])
export class MedicationChangeEntity {
  @PrimaryGeneratedColumn("uuid")
  id: string;

  @Index()
  @Column({ type: "uuid" })
  appUserId: string;

  /** 变更发生日期（YYYY-MM-DD）。 */
  @Column({ type: "date" })
  changeDate: string;

  /** 药名（原文，不做归一，保留患者写法）。 */
  @Column({ type: "varchar", length: 128 })
  drug: string;

  /** 七类编码之一；旧编码写入时另存 legacyCode。 */
  @Column({ type: "varchar", length: 32 })
  changeType: MedicationChangeTypeCode;

  @Column({ type: "text", nullable: true })
  beforeText: string | null;

  @Column({ type: "text", nullable: true })
  afterText: string | null;

  @Column({ type: "text", nullable: true })
  reason: string | null;

  /** 来源：patient_record / legacy_medication / import 等，可空。 */
  @Column({ type: "varchar", length: 64, nullable: true })
  source: string | null;

  /** 关联的当前用药行（可空，历史方案可能已删除）。 */
  @Column({ type: "uuid", nullable: true })
  medicationId: string | null;

  @Column({ type: "text", nullable: true })
  note: string | null;

  /** 旧编码原始值留档（adjust/pause/…）；新编码为 null。 */
  @Column({ type: "varchar", length: 32, nullable: true })
  legacyCode: string | null;

  @CreateDateColumn()
  createdAt: Date;

  @UpdateDateColumn()
  updatedAt: Date;
}
