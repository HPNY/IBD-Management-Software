import { MigrationInterface, QueryRunner } from "typeorm";

/**
 * M-28：食谱内容服务端化（Web 后台维护 + 社区投稿审核 + 发布快照）。
 *
 * 六张新表，纯新增，不触碰任何既有表与数据，无外键（与既有迁移口径一致）。
 *
 * - `recipe_content_recipe`：一条食谱一行，完整文档存 `payload` jsonb。
 *   `content_id` 是内容包内的稳定 id（App 侧 `recipe.id`），唯一；
 *   服务端主键 `id` 只用于管理端路由，不进内容包。
 * - `recipe_content_label_category` / `recipe_content_label`：标签字典（6 类 53 项）。
 *   `kind` 区分过敏原（硬性排除）与偏好（软性）。
 * - `recipe_content_nutrient_dict`：营养字典（27 项，`is_default` 标 12 项默认展示）。
 * - `recipe_content_release`：**不可变发布快照**。pack 三文件原文存 `text` 而不是
 *   `jsonb`——Postgres 会重排 jsonb 的键序与空白，若存 jsonb，App 端按下载内容
 *   算出的 SHA-256 会与服务端记录的对不上（详见设计契约 D3）。
 * - `recipe_submission`：社区投稿与审核状态。
 *
 * 无历史数据需要回填（服务端此前没有任何食谱内容）。
 */
export class AddRecipeContent1729100000000 implements MigrationInterface {
  name = "AddRecipeContent1729100000000";

  public async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(
      `CREATE TABLE "recipe_content_recipe" (` +
        `"id" uuid NOT NULL DEFAULT uuid_generate_v4(),` +
        // 列名必须与实体属性名**逐字一致**（TypeORM 默认命名策略不按 snake_case 转换）：
        // 这里曾写成 content_id / release_version / created_by / submission_id，
        // 而实体是 contentId / releaseVersion / createdBy / submissionId，
        // 结果真 Postgres 上任何查询都报 "column ... does not exist"。
        // pg-mem 冒烟用 synchronize:true（从实体建表）把这个问题完全掩盖了。
        `"contentId" character varying(64) NOT NULL,` +
        `"status" character varying(16) NOT NULL DEFAULT 'draft',` +
        `"payload" jsonb NOT NULL,` +
        `"releaseVersion" character varying(32),` +
        `"createdBy" uuid,` +
        `"submissionId" uuid,` +
        `"createdAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `"updatedAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `CONSTRAINT "PK_recipe_content_recipe" PRIMARY KEY ("id"),` +
        `CONSTRAINT "UQ_recipe_content_content_id" UNIQUE ("contentId"))`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_recipe_content_status" ON "recipe_content_recipe" ("status")`,
    );

    await queryRunner.query(
      `CREATE TABLE "recipe_content_label_category" (` +
        `"id" character varying(64) NOT NULL,` +
        `"nameZh" character varying(128) NOT NULL,` +
        `"nameEn" character varying(128),` +
        `"seq" integer NOT NULL DEFAULT 0,` +
        `"status" character varying(16) NOT NULL DEFAULT 'active',` +
        `CONSTRAINT "PK_recipe_content_label_category" PRIMARY KEY ("id"))`,
    );

    await queryRunner.query(
      `CREATE TABLE "recipe_content_label" (` +
        `"id" character varying(64) NOT NULL,` +
        `"categoryId" character varying(64) NOT NULL,` +
        `"nameZh" character varying(128) NOT NULL,` +
        `"nameEn" character varying(128),` +
        `"polarity" character varying(32) NOT NULL DEFAULT 'positive',` +
        `"plainZh" text,` +
        `"inSourceFilter" boolean NOT NULL DEFAULT true,` +
        `"seq" integer NOT NULL DEFAULT 0,` +
        `"status" character varying(16) NOT NULL DEFAULT 'active',` +
        `CONSTRAINT "PK_recipe_content_label" PRIMARY KEY ("id"))`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_recipe_content_label_category" ON "recipe_content_label" ("categoryId")`,
    );

    await queryRunner.query(
      `CREATE TABLE "recipe_content_nutrient_dict" (` +
        `"key" character varying(64) NOT NULL,` +
        `"nameZh" character varying(128) NOT NULL,` +
        `"unit" character varying(32),` +
        `"isDefault" boolean NOT NULL DEFAULT false,` +
        `"seq" integer NOT NULL DEFAULT 0,` +
        `CONSTRAINT "PK_recipe_content_nutrient_dict" PRIMARY KEY ("key"))`,
    );

    await queryRunner.query(
      `CREATE TABLE "recipe_content_release" (` +
        `"id" uuid NOT NULL DEFAULT uuid_generate_v4(),` +
        `"version" character varying(32) NOT NULL,` +
        `"recipesJson" text NOT NULL,` +
        `"labelsJson" text NOT NULL,` +
        `"nutrientsJson" text NOT NULL,` +
        `"manifestJson" text NOT NULL,` +
        `"checksum" character varying(64) NOT NULL,` +
        `"recipeCount" integer NOT NULL,` +
        `"minAppVersion" character varying(32) NOT NULL,` +
        `"note" text,` +
        `"publishedBy" uuid,` +
        `"publishedAt" TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),` +
        `CONSTRAINT "PK_recipe_content_release" PRIMARY KEY ("id"),` +
        `CONSTRAINT "UQ_recipe_content_release_version" UNIQUE ("version"))`,
    );

    await queryRunner.query(
      `CREATE TABLE "recipe_submission" (` +
        `"id" uuid NOT NULL DEFAULT uuid_generate_v4(),` +
        `"appUserId" uuid NOT NULL,` +
        `"payload" jsonb NOT NULL,` +
        `"status" character varying(16) NOT NULL DEFAULT 'pending',` +
        `"reviewNote" text,` +
        `"reviewedBy" uuid,` +
        `"reviewedAt" TIMESTAMP WITH TIME ZONE,` +
        `"targetRecipeId" uuid,` +
        `"createdAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `"updatedAt" TIMESTAMP NOT NULL DEFAULT now(),` +
        `CONSTRAINT "PK_recipe_submission" PRIMARY KEY ("id"))`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_recipe_submission_status" ON "recipe_submission" ("status")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_recipe_submission_user" ON "recipe_submission" ("appUserId")`,
    );
  }

  public async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`DROP TABLE "recipe_submission"`);
    await queryRunner.query(`DROP TABLE "recipe_content_release"`);
    await queryRunner.query(`DROP TABLE "recipe_content_nutrient_dict"`);
    await queryRunner.query(`DROP TABLE "recipe_content_label"`);
    await queryRunner.query(`DROP TABLE "recipe_content_label_category"`);
    await queryRunner.query(`DROP TABLE "recipe_content_recipe"`);
  }
}
