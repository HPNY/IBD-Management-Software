import { Body, Controller, Get, Post, UseGuards } from "@nestjs/common";
import { ApiBearerAuth, ApiOperation, ApiTags } from "@nestjs/swagger";
import { CurrentUser } from "../../auth/current-user.decorator";
import { RequireScope } from "../../auth/scope.guard";
import type { JwtUser } from "../../auth/types";
import {
  ExamParseService,
  ParseExamImageDto,
  ParseExamTextDto,
} from "./exam-parse.service";

/**
 * 检查/影像报告解析（R14-16，PRD §2.1.5）。
 * GET  /api/v1/exam-parse/ocr-status → 服务端 OCR 引擎可用性
 * POST /api/v1/exam-parse/text       → 文字型报告：文本 → exams 或待核对队列
 * POST /api/v1/exam-parse/image      → 图片型报告：OCR → 同 text 口径
 *
 * 去重口径与 App 一致：exam|日期|typeCode；缺日期时待核对队列按文件名定位。
 */
@ApiTags("exam-parse")
@ApiBearerAuth()
@UseGuards(RequireScope("full"))
@Controller("exam-parse")
export class ExamParseController {
  constructor(private readonly parse: ExamParseService) {}

  @Get("ocr-status")
  @ApiOperation({ summary: "OCR 引擎状态（图片型报告是否可自动解析）" })
  ocrStatus() {
    return this.parse.ocrStatus();
  }

  @Post("text")
  @ApiOperation({ summary: "解析文字型检查报告并入库/入待核对队列" })
  parseText(@CurrentUser() user: JwtUser, @Body() dto: ParseExamTextDto) {
    return this.parse.parseText(user.userId, dto);
  }

  @Post("image")
  @ApiOperation({ summary: "解析图片型检查报告（服务端 OCR，引擎缺失则入待核对队列）" })
  parseImage(@CurrentUser() user: JwtUser, @Body() dto: ParseExamImageDto) {
    return this.parse.parseImage(user.userId, dto);
  }
}
