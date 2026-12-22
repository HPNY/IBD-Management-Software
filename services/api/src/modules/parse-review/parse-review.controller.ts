import { Body, Controller, Get, Param, Patch, Post, Query, UseGuards } from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import { CurrentUser } from "../../auth/current-user.decorator";
import { resolveAppUserId } from "../../auth/app-user-id";
import { RequireScope } from "../../auth/scope.guard";
import type { JwtUser } from "../../auth/types";
import {
  ParseReviewService,
  UpdateReviewInput,
  UpsertProcessedInput,
  UpsertReviewInput,
} from "./parse-review.service";

/**
 * R14-15：解析核对队列 + 已处理 PDF 清单。
 *
 * - `POST /api/v1/parse-review/queue`：入队；同一 fileName 重复入队只累加
 *   failCount（返回 created=false），不会把队列刷成一堆重复项；
 * - `PATCH /api/v1/parse-review/queue/:id`：人工修正（manual_fixed）/忽略
 *   （dismissed）/补备注，越权 404；
 * - `POST /api/v1/processed-pdfs`：清单入账，dedupeKey 相同不新增行；
 * - 所有接口按登录用户归属过滤。
 */
@ApiTags("parse-review")
@ApiBearerAuth()
@UseGuards(RequireScope("full"))
@Controller("parse-review")
export class ParseReviewController {
  constructor(private readonly reviews: ParseReviewService) {}

  @Post("queue")
  enqueue(@CurrentUser() user: JwtUser, @Body() dto: UpsertReviewInput) {
    return this.reviews.upsertQueue(resolveAppUserId(user), dto);
  }

  @Get("queue")
  listQueue(
    @CurrentUser() user: JwtUser,
    @Query("status") status?: string,
  ) {
    return this.reviews.listQueue(resolveAppUserId(user), status);
  }

  @Get("queue/pending-count")
  pendingCount(@CurrentUser() user: JwtUser) {
    return this.reviews.countPending(resolveAppUserId(user));
  }

  @Get("queue/:id")
  getQueue(@CurrentUser() user: JwtUser, @Param("id") id: string) {
    return this.reviews.getQueue(resolveAppUserId(user), id);
  }

  @Patch("queue/:id")
  updateQueue(
    @CurrentUser() user: JwtUser,
    @Param("id") id: string,
    @Body() dto: UpdateReviewInput,
  ) {
    return this.reviews.updateQueue(resolveAppUserId(user), id, dto);
  }

  @Post("processed-pdfs")
  createProcessed(@CurrentUser() user: JwtUser, @Body() dto: UpsertProcessedInput) {
    return this.reviews.upsertProcessed(resolveAppUserId(user), dto);
  }

  @Get("processed-pdfs")
  listProcessed(
    @CurrentUser() user: JwtUser,
    @Query("kind") kind?: string,
    @Query("status") status?: string,
    @Query("reportDate") reportDate?: string,
  ) {
    return this.reviews.listProcessed(resolveAppUserId(user), { kind, status, reportDate });
  }
}
