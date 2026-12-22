import { Body, Controller, Get, Param, Patch, Post, UseGuards } from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import { CurrentUser } from "../../auth/current-user.decorator";
import { resolveAppUserId } from "../../auth/app-user-id";
import { RequireScope } from "../../auth/scope.guard";
import type { JwtUser } from "../../auth/types";
import { CreatePsychCheckDto, RecordsService, UpdatePsychCheckDto } from "./records.service";

@ApiTags("records")
@ApiBearerAuth()
@UseGuards(RequireScope("full"))
@Controller("psych-checks")
export class PsychCheckController {
  constructor(private readonly records: RecordsService) {}

  /** 心理筛查：按登录用户归属过滤，按筛查日期倒序。 */
  @Get()
  list(@CurrentUser() user: JwtUser) {
    return this.records.listPsychChecks(resolveAppUserId(user));
  }

  @Get(":id")
  getOne(@CurrentUser() user: JwtUser, @Param("id") id: string) {
    return this.records.getPsychCheck(resolveAppUserId(user), id);
  }

  /** 新建筛查；phq2/gad2 量程 0–6，workAffectedDays 量程 0–31，越界一律 400。 */
  @Post()
  create(@CurrentUser() user: JwtUser, @Body() dto: CreatePsychCheckDto) {
    return this.records.createPsychCheck(resolveAppUserId(user), dto);
  }

  @Patch(":id")
  update(@CurrentUser() user: JwtUser, @Param("id") id: string, @Body() dto: UpdatePsychCheckDto) {
    return this.records.updatePsychCheck(resolveAppUserId(user), id, dto);
  }
}
