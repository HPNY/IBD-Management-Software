import { MigrationInterface, QueryRunner } from "typeorm";

/** B4 裁定 2：parse_jobs.retainSource —— 用户明确要求永久保留解析原件。 */
export class AddParseRetainSource1729000000000 implements MigrationInterface {
  name = "AddParseRetainSource1729000000000";

  public async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(
      `ALTER TABLE "parse_jobs" ADD "retainSource" boolean NOT NULL DEFAULT false`,
    );
  }

  public async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(
      `ALTER TABLE "parse_jobs" DROP COLUMN "retainSource"`,
    );
  }
}
