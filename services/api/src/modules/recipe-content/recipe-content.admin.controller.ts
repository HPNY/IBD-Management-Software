import {
  Body,
  Controller,
  Delete,
  Get,
  Param,
  Post,
  Put,
  Query,
  Req,
  UseGuards,
} from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import { RequireScope } from "../../auth/scope.guard";
import type { JwtUser } from "../../auth/types";
import {
  LabelDictionaryInput,
  NutrientDictionaryInput,
  PublishInput,
  RecipeContentService,
  ReviewInput,
} from "./recipe-content.service";

/**
 * M-28 管理端：食谱内容维护、字典、发布、导入导出、投稿审核。
 *
 * 全部要求 `content` scope（与既有 `full` / `community` 并列，可单独收回）。
 */
@ApiTags("recipe-content")
@ApiBearerAuth()
@UseGuards(RequireScope("full", "content"))
@Controller("recipe-content")
export class RecipeContentAdminController {
  constructor(private readonly content: RecipeContentService) {}

  @Get("recipes")
  listRecipes(
    @Query("status") status?: string,
    @Query("q") q?: string,
    @Query("page") page?: string,
    @Query("pageSize") pageSize?: string,
  ) {
    return this.content.listRecipes({
      status,
      q,
      page: page ? Number(page) : undefined,
      pageSize: pageSize ? Number(pageSize) : undefined,
    });
  }

  @Get("recipes/:id")
  getRecipe(@Param("id") id: string) {
    return this.content.getRecipe(id);
  }

  @Post("recipes")
  createRecipe(
    @Body() body: { payload?: unknown } & Record<string, unknown>,
    @Req() req: { user?: JwtUser },
  ) {
    const payload = body?.payload ?? body;
    return this.content.createRecipe(payload, req.user?.userId ?? null);
  }

  @Put("recipes/:id")
  updateRecipe(
    @Param("id") id: string,
    @Body() body: { payload?: unknown } & Record<string, unknown>,
  ) {
    const payload = body?.payload ?? body;
    return this.content.updateRecipe(id, payload);
  }

  @Delete("recipes/:id")
  deleteRecipe(@Param("id") id: string) {
    return this.content.deleteRecipe(id);
  }

  @Get("labels")
  getLabels() {
    return this.content.getLabels();
  }

  @Put("labels")
  replaceLabels(@Body() body: LabelDictionaryInput) {
    return this.content.replaceLabels(body);
  }

  @Get("nutrients")
  getNutrients() {
    return this.content.getNutrients();
  }

  @Put("nutrients")
  replaceNutrients(@Body() body: NutrientDictionaryInput) {
    return this.content.replaceNutrients(body);
  }

  @Post("releases")
  publish(
    @Body() body: PublishInput,
    @Req() req: { user?: JwtUser },
  ) {
    return this.content.publishRelease({
      ...(body ?? {}),
      publishedBy: req.user?.userId ?? null,
    });
  }

  @Get("releases")
  listReleases() {
    return this.content.listReleases();
  }

  @Get("export")
  exportWorkingSet() {
    return this.content.exportWorkingSet();
  }

  @Post("import")
  importWorkingSet(@Body() body: Parameters<RecipeContentService["importWorkingSet"]>[0]) {
    return this.content.importWorkingSet(body);
  }

  @Get("submissions")
  listSubmissions(
    @Query("status") status?: string,
    @Query("page") page?: string,
    @Query("pageSize") pageSize?: string,
  ) {
    return this.content.listSubmissions({
      status,
      page: page ? Number(page) : undefined,
      pageSize: pageSize ? Number(pageSize) : undefined,
    });
  }

  @Post("submissions/:id/review")
  reviewSubmission(
    @Param("id") id: string,
    @Body() body: ReviewInput,
    @Req() req: { user?: JwtUser },
  ) {
    return this.content.reviewSubmission(id, {
      ...(body ?? ({} as ReviewInput)),
      reviewedBy: req.user?.userId ?? null,
    });
  }
}