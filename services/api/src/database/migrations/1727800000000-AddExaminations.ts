import { MigrationInterface, QueryRunner } from "typeorm";

/**
 * V13-18：检查记录（Examination）服务端化。
 *
 * - exams：type 存报告原名称，type_code 存六值编码；activityScore 三拆
 *   （score_type / score_value / score_raw / score_table_version）；
 * - report_path 只存索引（对象键/相对路径），原件可删、索引保留，
 *   report_origin_deleted 记录「原件已按用完即删策略删除」；
 * - (patient_id, client_record_key) 唯一：client_record_key = exam|日期|typeCode，
 *   与 App 记录级去重键同源，断网重传/多端同步命中已有行，不新增记录。
 *
 * 无历史数据需要回填（服务端此前没有 exams 表）。
 */
export class AddExaminations1727800000000 implements MigrationInterface {
  name = "AddExaminations1727800000000";

  public async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(
      `CREATE TABLE "exams" (` +
        `"id" uuid NOT NULL DEFAULT uuid_generate_v4(),` +
        `"patientId" uuid NOT NULL,` +
        `"date" date NOT NULL,` +
        `"type" character varying(128) NOT NULL,` +
        `"typeCode" character varying(32) NOT NULL DEFAULT 'other',` +
        `"bodyPart" character varying(128),` +
        `"findings" text,` +
        `"diagnosis" text,` +
        `"scoreType" character varying(32),` +
        `"scoreValue" double precision,` +
        `"scoreRaw" character varying(255),` +
        `"scoreTableVersion" character varying(64),` +
        `"reportPath" character varying(512),` +
        `"reportOriginDeleted" boolean NOT NULL DEFAULT false,` +
        `"clientRecordKey" character varying(255) NOT NULL,` +
        `"comparison" character varying(255),` +
        `"deviceId" character varying(128) NOT NULL,` +
        `"hlcWallMs" bigint NOT NULL,` +
        `"hlcCounter" integer NOT NULL DEFAULT 0,` +
        `"createdAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `CONSTRAINT "PK_exams" PRIMARY KEY ("id"))`,
    );
    await queryRunner.query(
      `ALTER TABLE "exams" ADD CONSTRAINT "FK_exams_patient" FOREIGN KEY ("patientId")` +
        ` REFERENCES "patients"("id") ON DELETE CASCADE ON UPDATE NO ACTION`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_exams_patient_date" ON "exams" ("patientId", "date")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_exams_patient_typeCode" ON "exams" ("patientId", "typeCode")`,
    );
    await queryRunner.query(`CREATE INDEX "IDX_exams_patientId" ON "exams" ("patientId")`);
    await queryRunner.query(
      `CREATE UNIQUE INDEX "UQ_exams_patient_client_key" ON "exams" ("patientId", "clientRecordKey")`,
    );
  }

  public async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`DROP INDEX "UQ_exams_patient_client_key"`);
    await queryRunner.query(`DROP INDEX "IDX_exams_patientId"`);
    await queryRunner.query(`DROP INDEX "IDX_exams_patient_typeCode"`);
    await queryRunner.query(`DROP INDEX "IDX_exams_patient_date"`);
    await queryRunner.query(`ALTER TABLE "exams" DROP CONSTRAINT "FK_exams_patient"`);
    await queryRunner.query(`DROP TABLE "exams"`);
  }
}
