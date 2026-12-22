/**
 * R14-13：营养状态记录（NutritionRecord）。
 *
 * 口径（PRD §2.9、§3.1）：只记体重 / 身高 / BMI / 特殊饮食；
 * BMI 由身高体重派生（`weight / (height/100)^2`），**缺身高就留空、不估算**；
 * 营养相关检验（白蛋白、前白蛋白、铁蛋白等）只在「检验」模块记录，此处不双写。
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

@Entity("nutrition_records")
@Index("IDX_nutrition_records_user_date", ["appUserId", "recordDate"])
export class NutritionRecordEntity {
  @PrimaryGeneratedColumn("uuid")
  id: string;

  @Index()
  @Column({ type: "uuid" })
  appUserId: string;

  /** 记录日期（YYYY-MM-DD）。 */
  @Column({ type: "date" })
  recordDate: string;

  /** 体重（kg）；未记录为 NULL，不臆造 0。 */
  @Column({ type: "double precision", nullable: true })
  weightKg: number | null;

  /** 身高（cm）；未记录为 NULL。 */
  @Column({ type: "double precision", nullable: true })
  heightCm: number | null;

  /** BMI：服务端按身高体重派生后留档（可回溯），身高或体重缺失时为 NULL。 */
  @Column({ type: "double precision", nullable: true })
  bmi: number | null;

  /** 特殊饮食方案名称。 */
  @Column({ type: "varchar", length: 128, nullable: true })
  specialDiet: string | null;

  /** 特殊饮食开始日期（YYYY-MM-DD）。 */
  @Column({ type: "date", nullable: true })
  dietStart: string | null;

  /** 特殊饮食结束日期（YYYY-MM-DD）；不得早于 dietStart。 */
  @Column({ type: "date", nullable: true })
  dietEnd: string | null;

  @Column({ type: "text", nullable: true })
  note: string | null;

  @CreateDateColumn()
  createdAt: Date;

  @UpdateDateColumn()
  updatedAt: Date;
}
