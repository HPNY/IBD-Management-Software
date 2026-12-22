import { Body, Controller, Get, Post, Query, UseGuards } from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import { CurrentUser } from "../../auth/current-user.decorator";
import { RequireScope } from "../../auth/scope.guard";
import type { JwtUser } from "../../auth/types";
import { CreateExamDto, ExamService } from "./exam.service";

/**
 * 检查记录（V13-18）。
 * GET   /api/v1/exams?patientId=  → 按日期倒序
 * POST  /api/v1/exams             → 幂等：同 patientId + clientRecordKey 命中已有行
 *                                   返回 201 + `duplicate: true`，不新增行。
 */
@ApiTags("exam")
@ApiBearerAuth()
@UseGuards(RequireScope("full"))
@Controller("exams")
export class ExamController {
  constructor(private readonly exams: ExamService) {}

  @Get()
  list(@CurrentUser() user: JwtUser, @Query("patientId") patientId?: string) {
    return this.exams.list(user.userId, patientId);
  }

  @Post()
  create(@CurrentUser() user: JwtUser, @Body() dto: CreateExamDto) {
    return this.exams.create(user.userId, dto);
  }
}
