/**
 * 检查记录（Examination，V13-18 服务端化）。
 *
 * 口径与 App 对齐（docs/IBD病程管理程序PRD-v1.3.md §3.1）：
 * - type 存报告原名称，typeCode 存六值稳定编码（colonoscopy|mri_enterography|cte|pathology|ultrasound|other）；
 * - activityScore 三拆：scoreType / scoreValue / scoreRaw（原文必须保留，scoreValue 可空）；
 * - reportPath 只存**索引**（对象键/相对路径），原件按策略删除后索引保留（§2.1.5、§2.1.6.4）；
 * - clientRecordKey = `exam|<日期>|<typeCode>`，与 App 记录级去重键同源，用于断网重传幂等。
 */
import {
  Column,
  CreateDateColumn,
  Entity,
  Index,
  ManyToOne,
  PrimaryGeneratedColumn,
  Unique,
} from "typeorm";
import { PatientEntity } from "./patient.entity";

@Entity("exams")
@Index(["patientId", "date"])
@Index(["patientId", "typeCode"])
// 同一患者同一去重键只允许一条：重复推送（断网重试/多端同步）落到已有行，不新增。
@Unique(["patientId", "clientRecordKey"])
export class ExamEntity {
  @PrimaryGeneratedColumn("uuid")
  id: string;

  @Index()
  @Column({ type: "uuid" })
  patientId: string;

  @ManyToOne(() => PatientEntity, { onDelete: "CASCADE" })
  patient: PatientEntity;

  @Column({ type: "date" })
  date: string;

  /** 报告原名称（逐字保存，如「结肠镜检查」） */
  @Column({ type: "varchar", length: 128 })
  type: string;

  /** 六值稳定编码，只做统计与筛选 */
  @Column({ type: "varchar", length: 32, default: "other" })
  typeCode: string;

  @Column({ type: "varchar", length: 128, nullable: true })
  bodyPart: string | null;

  @Column({ type: "text", nullable: true })
  findings: string | null;

  @Column({ type: "text", nullable: true })
  diagnosis: string | null;

  /** 评分类型（SES-CD|IBUS-SAS|Limberg|OTHER）；为空表示未评分 */
  @Column({ type: "varchar", length: 32, nullable: true })
  scoreType: string | null;

  /** 可数值化时的数值；运算符值/定性值一律留空，只留 scoreRaw */
  @Column({ type: "double precision", nullable: true })
  scoreValue: number | null;

  @Column({ type: "varchar", length: 255, nullable: true })
  scoreRaw: string | null;

  @Column({ type: "varchar", length: 64, nullable: true })
  scoreTableVersion: string | null;

  /** 报告索引（对象键或相对路径）；原件删除后保留本列 */
  @Column({ type: "varchar", length: 512, nullable: true })
  reportPath: string | null;

  /** 报告原件是否已按「用完即删」策略删除；无索引时为 false */
  @Column({ type: "boolean", default: false })
  reportOriginDeleted: boolean;

  /** 幂等键：exam|<日期>|<typeCode>，与 App lab_record_key.dart 同源 */
  @Column({ type: "varchar", length: 255 })
  clientRecordKey: string;

  @Column({ type: "varchar", length: 255, nullable: true })
  comparison: string | null;

  @Column({ type: "varchar", length: 128 })
  deviceId: string;

  @Column({ type: "bigint" })
  hlcWallMs: string;

  @Column({ type: "int", default: 0 })
  hlcCounter: number;

  @CreateDateColumn()
  createdAt: Date;
}
