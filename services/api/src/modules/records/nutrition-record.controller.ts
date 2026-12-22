import { Body, Controller, Get, Param, Patch, Post, Query, UseGuards } from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import { CurrentUser } from "../../auth/current-user.decorator";
import { resolveAppUserId } from "../../auth/app-user-id";
import { RequireScope } from "../../auth/scope.guard";
import type { JwtUser } from "../../auth/types";
import {
  CreateNutritionRecordDto,
  RecordsService,
  UpdateNutritionRecordDto,
} from "./records.service";

@ApiTags("records")
@ApiBearerAuth()
@UseGuards(RequireScope("full"))
@Controller("nutrition-records")
export class NutritionRecordController {
  constructor(private readonly records: RecordsService) {}

  /** 营养记录：按登录用户归属过滤，按记录日期倒序；?from=&to= 日期区间。 */
  @Get()
  list(@CurrentUser() user: JwtUser, @Query("from") from?: string, @Query("to") to?: string) {
    return this.records.listNutritionRecords(resolveAppUserId(user), { from, to });
  }

  @Get(":id")
  getOne(@CurrentUser() user: JwtUser, @Param("id") id: string) {
    return this.records.getNutritionRecord(resolveAppUserId(user), id);
  }

  /** 新建营养记录；BMI 由服务端按身高体重派生，缺身高留空不估算。 */
  @Post()
  create(@CurrentUser() user: JwtUser, @Body() dto: CreateNutritionRecordDto) {
    return this.records.createNutritionRecord(resolveAppUserId(user), dto);
  }

  @Patch(":id")
  update(
    @CurrentUser() user: JwtUser,
    @Param("id") id: string,
    @Body() dto: UpdateNutritionRecordDto,
  ) {
    return this.records.updateNutritionRecord(resolveAppUserId(user), id, dto);
  }
}
