import { MigrationInterface, QueryRunner } from "typeorm";

/**
 * V13-22 / R14-14：用药变更史（七类）与用药监测清单服务端化。
 *
 * - medication_changes：change_date 存变更日期，change_type 存七类编码
 *   （start/stop/dose_change/route_change/frequency_change/hold/resume），
 *   旧编码 adjust/pause/resume/stop/switch 另存 legacy_code 留档；
 * - monitoring_items：planned_frequency 只接受六值枚举
 *   （as_directed/P1M/P3M/P6M/P12M/per_injection），默认 as_directed；
 * - 两张表都以 app_user_id 归属（对齐 JWT 身份），所有查询按它过滤；
 * - 纯新增表，不触碰既有 medications / adverse_events 表与数据。
 *
 * 无历史数据需要回填（服务端此前没有这两张表）。
 */
export class AddMedicationHistory1728000000000 implements MigrationInterface {
  name = "AddMedicationHistory1728000000000";

  public async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(
      `CREATE TABLE "medication_changes" (` +
        `"id" uuid NOT NULL DEFAULT uuid_generate_v4(),` +
        `"appUserId" uuid NOT NULL,` +
        `"changeDate" date NOT NULL,` +
        `"drug" character varying(128) NOT NULL,` +
        `"changeType" character varying(32) NOT NULL,` +
        `"beforeText" text,` +
        `"afterText" text,` +
        `"reason" text,` +
        `"source" character varying(64),` +
        `"medicationId" uuid,` +
        `"note" text,` +
        `"legacyCode" character varying(32),` +
        `"createdAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `"updatedAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `CONSTRAINT "PK_medication_changes" PRIMARY KEY ("id"))`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_medication_changes_user_date" ON "medication_changes" ("appUserId", "changeDate")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_medication_changes_user_drug" ON "medication_changes" ("appUserId", "drug")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_medication_changes_appUserId" ON "medication_changes" ("appUserId")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_medication_changes_changeDate" ON "medication_changes" ("changeDate")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_medication_changes_drug" ON "medication_changes" ("drug")`,
    );

    await queryRunner.query(
      `CREATE TABLE "monitoring_items" (` +
        `"id" uuid NOT NULL DEFAULT uuid_generate_v4(),` +
        `"appUserId" uuid NOT NULL,` +
        `"drug" character varying(128) NOT NULL,` +
        `"item" character varying(128) NOT NULL,` +
        `"plannedFrequency" character varying(32) NOT NULL DEFAULT 'as_directed',` +
        `"lastDate" date,` +
        `"lastResult" text,` +
        `"reviewed" boolean NOT NULL DEFAULT false,` +
        `"note" text,` +
        `"createdAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `"updatedAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `CONSTRAINT "PK_monitoring_items" PRIMARY KEY ("id"))`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_monitoring_items_user_drug" ON "monitoring_items" ("appUserId", "drug", "item")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_monitoring_items_appUserId" ON "monitoring_items" ("appUserId")`,
    );
  }

  public async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`DROP INDEX "IDX_monitoring_items_appUserId"`);
    await queryRunner.query(`DROP INDEX "IDX_monitoring_items_user_drug"`);
    await queryRunner.query(`DROP TABLE "monitoring_items"`);

    await queryRunner.query(`DROP INDEX "IDX_medication_changes_drug"`);
    await queryRunner.query(`DROP INDEX "IDX_medication_changes_changeDate"`);
    await queryRunner.query(`DROP INDEX "IDX_medication_changes_appUserId"`);
    await queryRunner.query(`DROP INDEX "IDX_medication_changes_user_drug"`);
    await queryRunner.query(`DROP INDEX "IDX_medication_changes_user_date"`);
    await queryRunner.query(`DROP TABLE "medication_changes"`);
  }
}
