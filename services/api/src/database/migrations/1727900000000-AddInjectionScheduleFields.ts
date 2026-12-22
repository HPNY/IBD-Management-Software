import { MigrationInterface, QueryRunner } from "typeorm";

/**
 * V13-35：注射排期纠偏（医嘱/预约优先，顺延默认关闭）。
 *
 * - next_appointment：医嘱/预约日期；存在时 upcoming 以它为准，planned_date 一字不改；
 * - schedule_rule：doctor_order_priority（默认）/ derived；
 * - deviation_days / deviation_reason / deviation_note：实际与「预约 ?? 计划」的偏差，
 *   只读记录，不参与自动改期（原因 7 值见 PRD §2.2.3，选填、不阻断保存）；
 * - 服务端 complete 的 rescheduleDelay 由「默认开启」改为「默认关闭且需显式二次确认」。
 *
 * 历史行这些列留空：旧数据没有偏差与预约概念，不臆造。
 */
export class AddInjectionScheduleFields1727900000000 implements MigrationInterface {
  name = "AddInjectionScheduleFields1727900000000";

  public async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`ALTER TABLE "injections" ADD "nextAppointment" date`);
    await queryRunner.query(
      'ALTER TABLE "injections" ADD "scheduleRule" character varying(32) DEFAULT \'doctor_order_priority\'',
    );
    await queryRunner.query(`ALTER TABLE "injections" ADD "deviationDays" integer`);
    await queryRunner.query(`ALTER TABLE "injections" ADD "deviationReason" character varying(32)`);
    await queryRunner.query(`ALTER TABLE "injections" ADD "deviationNote" text`);
    await queryRunner.query(
      `CREATE INDEX "IDX_injections_next_appointment" ON "injections" ("nextAppointment")`,
    );
  }

  public async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`DROP INDEX "IDX_injections_next_appointment"`);
    await queryRunner.query(`ALTER TABLE "injections" DROP COLUMN "deviationNote"`);
    await queryRunner.query(`ALTER TABLE "injections" DROP COLUMN "deviationReason"`);
    await queryRunner.query(`ALTER TABLE "injections" DROP COLUMN "deviationDays"`);
    await queryRunner.query(`ALTER TABLE "injections" DROP COLUMN "scheduleRule"`);
    await queryRunner.query(`ALTER TABLE "injections" DROP COLUMN "nextAppointment"`);
  }
}
