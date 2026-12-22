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

@Entity("injections")
@Index(["patientId", "plannedDate"])
export class InjectionEntity {
  @PrimaryGeneratedColumn("uuid")
  id: string;

  @Index()
  @Column({ type: "uuid" })
  patientId: string;

  @ManyToOne(() => PatientEntity, { onDelete: "CASCADE" })
  patient: PatientEntity;

  @Column({ type: "varchar", length: 128 })
  drug: string;

  @Column({ type: "date" })
  plannedDate: string;

  @Column({ type: "date", nullable: true })
  actualDate: string | null;

  @Column({ type: "varchar", length: 16 })
  phase: "induction" | "maintenance";

  @Column({ type: "varchar", length: 64 })
  dose: string;

  @Column({ type: "varchar", length: 8 })
  route: "sc" | "iv";

  @Column({ type: "int" })
  weekNumber: number;

  @Column({ type: "text", nullable: true })
  notes: string | null;

  /** 医嘱/预约日期：存在时优先于 plannedDate（PRD §2.2.3，产品不自动改写医嘱）。 */
  @Column({ type: "date", nullable: true })
  nextAppointment: string | null;

  /** doctor_order_priority（默认）| derived；见 PRD §2.2.3。 */
  @Column({ type: "varchar", length: 32, nullable: true })
  scheduleRule: string | null;

  /** 偏差天数 = 实际 − （预约 ?? 计划），正=延后、负=提前；只读，不参与自动改期。 */
  @Column({ type: "int", nullable: true })
  deviationDays: number | null;

  /** 7 值枚举（doctor_adjusted / appointment_conflict / illness / travel_work / forgot / supply / other）。 */
  @Column({ type: "varchar", length: 32, nullable: true })
  deviationReason: string | null;

  @Column({ type: "text", nullable: true })
  deviationNote: string | null;

  @CreateDateColumn()
  createdAt: Date;

  @UpdateDateColumn()
  updatedAt: Date;
}
