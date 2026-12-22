/**
 * V13-22 / R14-14：用药监测清单。
 *
 * 口径（PRD §2.2.4）：`plannedFrequency` 只接受六值枚举；
 * `as_directed`（按医嘱）与 `per_injection`（每次注射后核对）不按日期判逾期。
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

/** 六值监测频率（与 App `MonitoringFrequency` 同源，P1M 等保持大写）。 */
export const MONITORING_FREQUENCIES = [
  "as_directed",
  "P1M",
  "P3M",
  "P6M",
  "P12M",
  "per_injection",
] as const;

export type MonitoringFrequencyCode = (typeof MONITORING_FREQUENCIES)[number];

@Entity("monitoring_items")
@Index("IDX_monitoring_items_user_drug", ["appUserId", "drug", "item"])
export class MonitoringItemEntity {
  @PrimaryGeneratedColumn("uuid")
  id: string;

  @Index()
  @Column({ type: "uuid" })
  appUserId: string;

  @Column({ type: "varchar", length: 128 })
  drug: string;

  /** 监测项名称，如 血常规 / 肝功能 / 粪钙卫蛋白。 */
  @Column({ type: "varchar", length: 128 })
  item: string;

  @Column({ type: "varchar", length: 32, default: "as_directed" })
  plannedFrequency: MonitoringFrequencyCode;

  /** 最近一次结果日期（YYYY-MM-DD）。 */
  @Column({ type: "date", nullable: true })
  lastDate: string | null;

  @Column({ type: "text", nullable: true })
  lastResult: string | null;

  /** 是否已核对（App 端 reviewed）。 */
  @Column({ type: "boolean", default: false })
  reviewed: boolean;

  @Column({ type: "text", nullable: true })
  note: string | null;

  @CreateDateColumn()
  createdAt: Date;

  @UpdateDateColumn()
  updatedAt: Date;
}
