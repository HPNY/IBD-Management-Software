import { Body, Controller, Get, Param, Patch, Post, Query, UseGuards } from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import { CurrentUser } from "../../auth/current-user.decorator";
import { resolveAppUserId } from "../../auth/app-user-id";
import { RequireScope } from "../../auth/scope.guard";
import type { JwtUser } from "../../auth/types";
import {
  CreateMedicationChangeDto,
  MedicationHistoryService,
  UpdateMedicationChangeDto,
} from "./medication-history.service";

@ApiTags("medication-history")
@ApiBearerAuth()
@UseGuards(RequireScope("full"))
@Controller("medication-changes")
export class MedicationChangeController {
  constructor(private readonly history: MedicationHistoryService) {}

  /** 七类变更史：按登录用户归属过滤，按变更日期倒序。 */
  @Get()
  list(@CurrentUser() user: JwtUser, @Query("drug") drug?: string, @Query("type") type?: string) {
    return this.history.listChanges(resolveAppUserId(user), { drug, type });
  }

  @Get(":id")
  getOne(@CurrentUser() user: JwtUser, @Param("id") id: string) {
    return this.history.getChange(resolveAppUserId(user), id);
  }

  /** 创建变更事件；changeType 必须是七类之一（旧编码映射并留档），否则 400。 */
  @Post()
  create(@CurrentUser() user: JwtUser, @Body() dto: CreateMedicationChangeDto) {
    return this.history.createChange(resolveAppUserId(user), dto);
  }

  @Patch(":id")
  update(
    @CurrentUser() user: JwtUser,
    @Param("id") id: string,
    @Body() dto: UpdateMedicationChangeDto,
  ) {
    return this.history.updateChange(resolveAppUserId(user), id, dto);
  }
}
