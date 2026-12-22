import { Body, Controller, Get, Param, Patch, Post, Query, UseGuards } from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import { CurrentUser } from "../../auth/current-user.decorator";
import { resolveAppUserId } from "../../auth/app-user-id";
import { RequireScope } from "../../auth/scope.guard";
import type { JwtUser } from "../../auth/types";
import { CreateImmunizationDto, RecordsService, UpdateImmunizationDto } from "./records.service";

@ApiTags("records")
@ApiBearerAuth()
@UseGuards(RequireScope("full"))
@Controller("immunizations")
export class ImmunizationController {
  constructor(private readonly records: RecordsService) {}

  /** 疫苗/感染筛查：按登录用户归属过滤，按记录日期倒序；?category= 两值枚举。 */
  @Get()
  list(@CurrentUser() user: JwtUser, @Query("category") category?: string) {
    return this.records.listImmunizations(resolveAppUserId(user), { category });
  }

  @Get(":id")
  getOne(@CurrentUser() user: JwtUser, @Param("id") id: string) {
    return this.records.getImmunization(resolveAppUserId(user), id);
  }

  /** 新建疫苗/筛查记录；category 必须是两值之一，否则 400。 */
  @Post()
  create(@CurrentUser() user: JwtUser, @Body() dto: CreateImmunizationDto) {
    return this.records.createImmunization(resolveAppUserId(user), dto);
  }

  @Patch(":id")
  update(
    @CurrentUser() user: JwtUser,
    @Param("id") id: string,
    @Body() dto: UpdateImmunizationDto,
  ) {
    return this.records.updateImmunization(resolveAppUserId(user), id, dto);
  }
}
