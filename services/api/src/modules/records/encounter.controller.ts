import { Body, Controller, Get, Param, Patch, Post, Query, UseGuards } from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import { CurrentUser } from "../../auth/current-user.decorator";
import { resolveAppUserId } from "../../auth/app-user-id";
import { RequireScope } from "../../auth/scope.guard";
import type { JwtUser } from "../../auth/types";
import { CreateEncounterDto, RecordsService, UpdateEncounterDto } from "./records.service";

@ApiTags("records")
@ApiBearerAuth()
@UseGuards(RequireScope("full"))
@Controller("encounters")
export class EncounterController {
  constructor(private readonly records: RecordsService) {}

  /** 就诊记录：按登录用户归属过滤，按就诊日期倒序；?type= 三值枚举、?from=&to= 日期区间。 */
  @Get()
  list(
    @CurrentUser() user: JwtUser,
    @Query("type") type?: string,
    @Query("from") from?: string,
    @Query("to") to?: string,
  ) {
    return this.records.listEncounters(resolveAppUserId(user), { type, from, to });
  }

  @Get(":id")
  getOne(@CurrentUser() user: JwtUser, @Param("id") id: string) {
    return this.records.getEncounter(resolveAppUserId(user), id);
  }

  /** 新建就诊记录；encounterType 必须是三值之一，否则 400。 */
  @Post()
  create(@CurrentUser() user: JwtUser, @Body() dto: CreateEncounterDto) {
    return this.records.createEncounter(resolveAppUserId(user), dto);
  }

  @Patch(":id")
  update(@CurrentUser() user: JwtUser, @Param("id") id: string, @Body() dto: UpdateEncounterDto) {
    return this.records.updateEncounter(resolveAppUserId(user), id, dto);
  }
}
