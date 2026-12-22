import {
  Column,
  CreateDateColumn,
  Entity,
  Index,
  ManyToOne,
  PrimaryGeneratedColumn,
  UpdateDateColumn,
} from "typeorm";
import { PatientEntity } from "./patient.entity";

@Entity("parse_jobs")
@Index(["patientId", "createdAt"])
export class ParseJobEntity {
  @PrimaryGeneratedColumn("uuid")
  id: string;

  @Index()
  @Column({ type: "uuid" })
  patientId: string;

  @ManyToOne(() => PatientEntity, { onDelete: "CASCADE" })
  patient: PatientEntity;

  @Column({ type: "varchar", length: 512 })
  objectKey: string;

  @Column({ type: "varchar", length: 128, nullable: true })
  hospitalHint: string | null;

  @Column({ type: "varchar", length: 64, nullable: true })
  reportType: string | null;

  @Column({ type: "date", nullable: true })
  reportDate: string | null;

  @Column({ type: "varchar", length: 32, default: "queued" })
  status: "queued" | "running" | "awaiting_review" | "done" | "failed";

  @Column({ type: "varchar", length: 128, nullable: true })
  skillVersionId: string | null;

  /** T2：解析引擎（skill|ai）；历史行为 NULL，来源判定见 parse-source.ts 兼容回退 */
  @Column({ type: "varchar", length: 16, nullable: true })
  engine: string | null;

  @Column({ type: "jsonb", nullable: true })
  items: unknown[] | null;

  @Column({ type: "jsonb", nullable: true })
  confirmedItems: unknown[] | null;

  @Column({ type: "timestamp", nullable: true })
  confirmedAt: Date | null;

  @Column({ type: "uuid", nullable: true })
  labResultId: string | null;

  @Column({ type: "text", nullable: true })
  error: string | null;

  /** 用完即删：云端 PDF 原件是否已删除 */
  @Column({ type: "boolean", default: false })
  sourceDeleted: boolean;

  /**
   * B4 裁定 2：用户明确要求永久保留原件（confirm 传 deleteSource:false）。
   * 置位后 markFailed 与 sweep 都不再自动删除 —— 「永久保留」是产品承诺，
   * 不能靠「调用方记得传参」来兜。
   */
  @Column({ type: "boolean", default: false })
  retainSource: boolean;

  @CreateDateColumn()
  createdAt: Date;

  @UpdateDateColumn()
  updatedAt: Date;
}
