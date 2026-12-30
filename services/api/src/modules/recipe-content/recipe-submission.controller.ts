import { Body, Controller, Get, Post, Req, UseGuards } from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import { RequireScope } from "../../auth/scope.guard";
import type { JwtUser } from "../../auth/types";
import { RecipeContentService } from "./recipe-content.service";

/**
 * M-28 社区投稿（患者侧）：提交与「我的投稿」。
 *
 * 与 `skill-community` 同口径用 `community` scope；投稿人只能看到自己的。
 */
@ApiTags("recipe-submissions")
@ApiBearerAuth()
@UseGuards(RequireScope("full", "community"))
@Controller("recipe-submissions")
export class RecipeSubmissionController {
  constructor(private readonly content: RecipeContentService) {}

  private userIdOf(req: { user?: JwtUser }): string {
    return req.user?.appUserId ?? req.user?.userId ?? "anon";
  }

  @Post()
  create(
    @Body() body: { payload?: unknown } & Record<string, unknown>,
    @Req() req: { user?: JwtUser },
  ) {
    const payload = body?.payload ?? body;
    return this.content.createSubmission(this.userIdOf(req), payload);
  }

  @Get("mine")
  mine(@Req() req: { user?: JwtUser }) {
    return this.content.listMySubmissions(this.userIdOf(req));
  }
}