import { Module } from "@nestjs/common";
import { TypeOrmModule } from "@nestjs/typeorm";
import { ParseReviewQueueEntity, ProcessedPdfLogEntity } from "../../database/entities";
import { ParseReviewController } from "./parse-review.controller";
import { ParseReviewService } from "./parse-review.service";

/** R14-15：解析核对队列 + 已处理 PDF 清单（PRD §2.1.6）。 */
@Module({
  imports: [TypeOrmModule.forFeature([ParseReviewQueueEntity, ProcessedPdfLogEntity])],
  controllers: [ParseReviewController],
  providers: [ParseReviewService],
  exports: [ParseReviewService],
})
export class ParseReviewModule {}
