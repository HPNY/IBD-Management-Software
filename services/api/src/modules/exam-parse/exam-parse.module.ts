import { Module } from "@nestjs/common";
import { ExamModule } from "../exam/exam.module";
import { ParseReviewModule } from "../parse-review/parse-review.module";
import { ExamParseController } from "./exam-parse.controller";
import { ExamParseService } from "./exam-parse.service";

/** R14-16：检查解析管线（复用 ExamService 幂等 + ParseReviewService 队列）。 */
@Module({
  imports: [ExamModule, ParseReviewModule],
  controllers: [ExamParseController],
  providers: [ExamParseService],
  exports: [ExamParseService],
})
export class ExamParseModule {}
