import { MigrationInterface, QueryRunner } from "typeorm";

/**
 * R14-13：就诊 / 营养 / 疫苗与感染筛查 / 心理筛查 四张记录表服务端化。
 *
 * - encounters：visit_date 存就诊日期，encounter_type 存三值编码
 *   （outpatient/inpatient/emergency，与 App `EncounterType` 同源）；
 * - immunizations：疫苗与感染筛查共用，category 存两值编码
 *   （vaccine/screening，默认 vaccine）；dose_no 未记录为 NULL；
 * - nutrition_records：weight_kg / height_cm / bmi 为双精度，
 *   BMI 由服务端按身高体重派生，缺身高留 NULL（不估算）；
 * - psych_checks：phq2 / gad2 量程 0–6，work_affected_days 按月度口径 0–31
 *   （PRD 明文「原模型块写 0–7 属占位错误，已修正」）；
 * - 四张表都以 appUserId 归属（对齐 JWT 身份），所有查询按它过滤；
 * - 纯新增表，不触碰任何既有表与数据，无外键。
 *
 * 无历史数据需要回填（服务端此前没有这四张表）。
 */
export class AddRecordModules1728100000000 implements MigrationInterface {
  name = "AddRecordModules1728100000000";

  public async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(
      `CREATE TABLE "encounters" (` +
        `"id" uuid NOT NULL DEFAULT uuid_generate_v4(),` +
        `"appUserId" uuid NOT NULL,` +
        `"visitDate" date NOT NULL,` +
        `"encounterType" character varying(32) NOT NULL,` +
        `"facility" character varying(128),` +
        `"department" character varying(128),` +
        `"doctor" character varying(128),` +
        `"chiefComplaint" text,` +
        `"management" text,` +
        `"admittedAt" date,` +
        `"dischargedAt" date,` +
        `"admissionNo" character varying(64),` +
        `"dischargeSummaryPath" character varying(512),` +
        `"note" text,` +
        `"createdAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `"updatedAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `CONSTRAINT "PK_encounters" PRIMARY KEY ("id"))`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_encounters_user_visit" ON "encounters" ("appUserId", "visitDate")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_encounters_user_type" ON "encounters" ("appUserId", "encounterType")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_encounters_appUserId" ON "encounters" ("appUserId")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_encounters_visitDate" ON "encounters" ("visitDate")`,
    );

    await queryRunner.query(
      `CREATE TABLE "immunizations" (` +
        `"id" uuid NOT NULL DEFAULT uuid_generate_v4(),` +
        `"appUserId" uuid NOT NULL,` +
        `"recordDate" date NOT NULL,` +
        `"category" character varying(32) NOT NULL DEFAULT 'vaccine',` +
        `"item" character varying(128) NOT NULL,` +
        `"doseNo" integer,` +
        `"result" text,` +
        `"note" text,` +
        `"createdAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `"updatedAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `CONSTRAINT "PK_immunizations" PRIMARY KEY ("id"))`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_immunizations_user_date" ON "immunizations" ("appUserId", "recordDate")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_immunizations_user_category" ON "immunizations" ("appUserId", "category")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_immunizations_appUserId" ON "immunizations" ("appUserId")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_immunizations_recordDate" ON "immunizations" ("recordDate")`,
    );

    await queryRunner.query(
      `CREATE TABLE "nutrition_records" (` +
        `"id" uuid NOT NULL DEFAULT uuid_generate_v4(),` +
        `"appUserId" uuid NOT NULL,` +
        `"recordDate" date NOT NULL,` +
        `"weightKg" double precision,` +
        `"heightCm" double precision,` +
        `"bmi" double precision,` +
        `"specialDiet" character varying(128),` +
        `"dietStart" date,` +
        `"dietEnd" date,` +
        `"note" text,` +
        `"createdAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `"updatedAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `CONSTRAINT "PK_nutrition_records" PRIMARY KEY ("id"))`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_nutrition_records_user_date" ON "nutrition_records" ("appUserId", "recordDate")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_nutrition_records_appUserId" ON "nutrition_records" ("appUserId")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_nutrition_records_recordDate" ON "nutrition_records" ("recordDate")`,
    );

    await queryRunner.query(
      `CREATE TABLE "psych_checks" (` +
        `"id" uuid NOT NULL DEFAULT uuid_generate_v4(),` +
        `"appUserId" uuid NOT NULL,` +
        `"checkDate" date NOT NULL,` +
        `"phq2" integer,` +
        `"gad2" integer,` +
        `"workAffectedDays" integer,` +
        `"note" text,` +
        `"createdAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `"updatedAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `CONSTRAINT "PK_psych_checks" PRIMARY KEY ("id"))`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_psych_checks_user_date" ON "psych_checks" ("appUserId", "checkDate")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_psych_checks_appUserId" ON "psych_checks" ("appUserId")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_psych_checks_checkDate" ON "psych_checks" ("checkDate")`,
    );
  }

  public async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`DROP INDEX "IDX_psych_checks_checkDate"`);
    await queryRunner.query(`DROP INDEX "IDX_psych_checks_appUserId"`);
    await queryRunner.query(`DROP INDEX "IDX_psych_checks_user_date"`);
    await queryRunner.query(`DROP TABLE "psych_checks"`);

    await queryRunner.query(`DROP INDEX "IDX_nutrition_records_recordDate"`);
    await queryRunner.query(`DROP INDEX "IDX_nutrition_records_appUserId"`);
    await queryRunner.query(`DROP INDEX "IDX_nutrition_records_user_date"`);
    await queryRunner.query(`DROP TABLE "nutrition_records"`);

    await queryRunner.query(`DROP INDEX "IDX_immunizations_recordDate"`);
    await queryRunner.query(`DROP INDEX "IDX_immunizations_appUserId"`);
    await queryRunner.query(`DROP INDEX "IDX_immunizations_user_category"`);
    await queryRunner.query(`DROP INDEX "IDX_immunizations_user_date"`);
    await queryRunner.query(`DROP TABLE "immunizations"`);

    await queryRunner.query(`DROP INDEX "IDX_encounters_visitDate"`);
    await queryRunner.query(`DROP INDEX "IDX_encounters_appUserId"`);
    await queryRunner.query(`DROP INDEX "IDX_encounters_user_type"`);
    await queryRunner.query(`DROP INDEX "IDX_encounters_user_visit"`);
    await queryRunner.query(`DROP TABLE "encounters"`);
  }
}
