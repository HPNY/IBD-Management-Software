/**
 * R14-13：就诊 / 住院 / 急诊事件（Encounter）。
 *
 * 口径（PRD §2.8、§3.1）：只记录事实——时间/机构/科室/医生/主诉/处理/去向，
 * 不写诊断结论与治疗建议。
 *
 * 类型编码与 App 同源（`apps/mobile/lib/core/records/record_entities.dart:12-23`）：
 * 三值 outpatient / inpatient / emergency；未知编码不猜，一律 400。
 * 归属：`appUserId` 直接对齐 JWT 身份，所有读写都必须带 appUserId 过滤，防 IDOR。
 */
import {
  Column,
  CreateDateColumn,
  Entity,
  Index,
  PrimaryGeneratedColumn,
  UpdateDateColumn,
} from "typeorm";

/** 就诊三值（与 App `EncounterType` 同源，PRD §3.1 Encounter.encounterType）。 */
export const ENCOUNTER_TYPES = ["outpatient", "inpatient", "emergency"] as const;

export type EncounterTypeCode = (typeof ENCOUNTER_TYPES)[number];

@Entity("encounters")
@Index("IDX_encounters_user_visit", ["appUserId", "visitDate"])
@Index("IDX_encounters_user_type", ["appUserId", "encounterType"])
export class EncounterEntity {
  @PrimaryGeneratedColumn("uuid")
  id: string;

  @Index()
  @Column({ type: "uuid" })
  appUserId: string;

  /** 就诊日期（YYYY-MM-DD）。 */
  @Column({ type: "date" })
  visitDate: string;

  /** 三值编码之一；未知编码拒绝写入。 */
  @Column({ type: "varchar", length: 32 })
  encounterType: EncounterTypeCode;

  @Column({ type: "varchar", length: 128, nullable: true })
  facility: string | null;

  @Column({ type: "varchar", length: 128, nullable: true })
  department: string | null;

  @Column({ type: "varchar", length: 128, nullable: true })
  doctor: string | null;

  /** 主诉（急诊为「就诊原因」）；只记原文，不做诊断归纳。 */
  @Column({ type: "text", nullable: true })
  chiefComplaint: string | null;

  /** 处理 / 去向（急诊为「去向 / 处理」）；只记事实。 */
  @Column({ type: "text", nullable: true })
  management: string | null;

  /** 入院日期（YYYY-MM-DD，仅住院）。 */
  @Column({ type: "date", nullable: true })
  admittedAt: string | null;

  /** 出院日期（YYYY-MM-DD，仅住院）。 */
  @Column({ type: "date", nullable: true })
  dischargedAt: string | null;

  /** 住院号。 */
  @Column({ type: "varchar", length: 64, nullable: true })
  admissionNo: string | null;

  /** 出院小结路径（只存字符串，原件按「用完即删」策略处理）。 */
  @Column({ type: "varchar", length: 512, nullable: true })
  dischargeSummaryPath: string | null;

  @Column({ type: "text", nullable: true })
  note: string | null;

  @CreateDateColumn()
  createdAt: Date;

  @UpdateDateColumn()
  updatedAt: Date;
}
