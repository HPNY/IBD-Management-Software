import { Body, Controller, Get, Param, Patch, Post, Query, UseGuards } from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import { CurrentUser } from "../../auth/current-user.decorator";
import { resolveAppUserId } from "../../auth/app-user-id";
import { RequireScope } from "../../auth/scope.guard";
import type { JwtUser } from "../../auth/types";
import {
  CreateMonitoringItemDto,
  MedicationHistoryService,
  UpdateMonitoringItemDto,
} from "./medication-history.service";

@ApiTags("medication-history")
@ApiBearerAuth()
@UseGuards(RequireScope("full"))
@Controller("monitoring-items")
export class MonitoringItemController {
  constructor(private readonly history: MedicationHistoryService) {}

  @Get()
  list(@CurrentUser() user: JwtUser, @Query("drug") drug?: string) {
    return this.history.listItems(resolveAppUserId(user), { drug });
  }

  @Get(":id")
  getOne(@CurrentUser() user: JwtUser, @Param("id") id: string) {
    return this.history.getItem(resolveAppUserId(user), id);
  }

  /** plannedFrequency 只接受六值枚举（as_directed/P1M/P3M/P6M/P12M/per_injection），非法 400。 */
  @Post()
  create(@CurrentUser() user: JwtUser, @Body() dto: CreateMonitoringItemDto) {
    return this.history.createItem(resolveAppUserId(user), dto);
  }

  @Patch(":id")
  update(
    @CurrentUser() user: JwtUser,
    @Param("id") id: string,
    @Body() dto: UpdateMonitoringItemDto,
  ) {
    return this.history.updateItem(resolveAppUserId(user), id, dto);
  }
}
