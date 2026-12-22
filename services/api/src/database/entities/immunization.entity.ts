/**
 * R14-13：疫苗接种 / 感染筛查（Immunization）。
 *
 * 口径（PRD §2.10、§3.1）：疫苗与感染筛查共用一张表，用 `category` 区分；
 * 只记录已经发生的项目，不判断「该不该接种」，文案固定「具体请咨询医生」。
 *
 * 类别编码与 App 同源（`apps/mobile/lib/core/records/record_entities.dart:41-50`）：
 * 两值 vaccine / screening；未知编码不猜，一律 400。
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

/** 两值类别（与 App `ImmunizationCategory` 同源）。 */
export const IMMUNIZATION_CATEGORIES = ["vaccine", "screening"] as const;

export type ImmunizationCategoryCode = (typeof IMMUNIZATION_CATEGORIES)[number];

@Entity("immunizations")
@Index("IDX_immunizations_user_date", ["appUserId", "recordDate"])
@Index("IDX_immunizations_user_category", ["appUserId", "category"])
export class ImmunizationEntity {
  @PrimaryGeneratedColumn("uuid")
  id: string;

  @Index()
  @Column({ type: "uuid" })
  appUserId: string;

  /** 记录日期（YYYY-MM-DD）。 */
  @Column({ type: "date" })
  recordDate: string;

  /** 两值编码之一；未知编码拒绝写入。 */
  @Column({ type: "varchar", length: 32, default: "vaccine" })
  category: ImmunizationCategoryCode;

  /** 项目：HBV/HCV/结核 IGRA/TST/VZV/EBV/CMV/流感/肺炎链球菌/带状疱疹/COVID-19 等。 */
  @Column({ type: "varchar", length: 128 })
  item: string;

  /** 剂次（疫苗）；未记录为 NULL，不写 0。 */
  @Column({ type: "integer", nullable: true })
  doseNo: number | null;

  /** 结果（感染筛查）。 */
  @Column({ type: "text", nullable: true })
  result: string | null;

  @Column({ type: "text", nullable: true })
  note: string | null;

  @CreateDateColumn()
  createdAt: Date;

  @UpdateDateColumn()
  updatedAt: Date;
}
