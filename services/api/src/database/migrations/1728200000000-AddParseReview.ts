import { MigrationInterface, QueryRunner } from "typeorm";

/**
 * R14-15：解析待核对队列 + 已处理 PDF 清单服务端化。
 *
 * - parse_review_queue：唯一键 (appUserId, fileName)，同一文件重复失败
 *   由服务端累加 failCount 而不新增行；parseJobId 指向来源解析任务，
 *   让 `parse_jobs.status = 'awaiting_review'` 第一次真正被赋值并可在
 *   `confirm` 时闭合（转 manual_fixed）；
 * - processed_pdf_log：唯一键 (appUserId, dedupeKey)，同一份报告重复上传
 *   不新增行（created=false）；「用完即删」只删云端原件，不删本表；
 * - 纯新增表，不触碰既有表与数据，无外键。
 *
 * 无历史数据需要回填（服务端此前没有这两张表）。
 */
export class AddParseReview1728200000000 implements MigrationInterface {
  name = "AddParseReview1728200000000";

  public async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(
      `CREATE TABLE "parse_review_queue" (` +
        `"id" uuid NOT NULL DEFAULT uuid_generate_v4(),` +
        `"appUserId" uuid NOT NULL,` +
        `"parseJobId" uuid,` +
        `"fileName" character varying(512) NOT NULL,` +
        `"pdfPath" character varying(1024),` +
        `"recognizedFields" jsonb,` +
        `"missingFields" jsonb,` +
        `"reason" text,` +
        `"status" character varying(32) NOT NULL DEFAULT 'pending',` +
        `"failCount" integer NOT NULL DEFAULT 1,` +
        `"note" text,` +
        `"createdAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `"updatedAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `CONSTRAINT "PK_parse_review_queue" PRIMARY KEY ("id"))`,
    );
    await queryRunner.query(
      `CREATE UNIQUE INDEX "IDX_parse_review_user_file" ON "parse_review_queue" ("appUserId", "fileName")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_parse_review_user_status" ON "parse_review_queue" ("appUserId", "status")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_parse_review_job" ON "parse_review_queue" ("parseJobId")`,
    );

    await queryRunner.query(
      `CREATE TABLE "processed_pdf_log" (` +
        `"id" uuid NOT NULL DEFAULT uuid_generate_v4(),` +
        `"appUserId" uuid NOT NULL,` +
        `"fileName" character varying(512) NOT NULL,` +
        `"fileSize" bigint,` +
        `"reportDate" date,` +
        `"kind" character varying(16) NOT NULL DEFAULT 'lab',` +
        `"dedupeKey" character varying(255) NOT NULL,` +
        `"processedAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `"status" character varying(32) NOT NULL DEFAULT 'done',` +
        `"resultJson" jsonb,` +
        `"note" text,` +
        `"createdAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `"updatedAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `CONSTRAINT "PK_processed_pdf_log" PRIMARY KEY ("id"))`,
    );
    await queryRunner.query(
      `CREATE UNIQUE INDEX "IDX_processed_pdf_user_dedupe" ON "processed_pdf_log" ("appUserId", "dedupeKey")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_processed_pdf_user_at" ON "processed_pdf_log" ("appUserId", "processedAt")`,
    );
  }

  public async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`DROP INDEX "IDX_processed_pdf_user_at"`);
    await queryRunner.query(`DROP INDEX "IDX_processed_pdf_user_dedupe"`);
    await queryRunner.query(`DROP TABLE "processed_pdf_log"`);
    await queryRunner.query(`DROP INDEX "IDX_parse_review_job"`);
    await queryRunner.query(`DROP INDEX "IDX_parse_review_user_status"`);
    await queryRunner.query(`DROP INDEX "IDX_parse_review_user_file"`);
    await queryRunner.query(`DROP TABLE "parse_review_queue"`);
  }
}
