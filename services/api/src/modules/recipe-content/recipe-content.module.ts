import { Module } from "@nestjs/common";
import { TypeOrmModule } from "@nestjs/typeorm";
import {
  RecipeContentLabelCategoryEntity,
  RecipeContentLabelEntity,
  RecipeContentNutrientDictEntity,
  RecipeContentRecipeEntity,
  RecipeContentReleaseEntity,
  RecipeSubmissionEntity,
} from "../../database/entities";
import { RecipeContentAdminController } from "./recipe-content.admin.controller";
import { RecipeContentPackController } from "./recipe-content.pack.controller";
import { RecipeContentService } from "./recipe-content.service";
import { RecipeSubmissionController } from "./recipe-submission.controller";

@Module({
  imports: [
    TypeOrmModule.forFeature([
      RecipeContentRecipeEntity,
      RecipeContentLabelCategoryEntity,
      RecipeContentLabelEntity,
      RecipeContentNutrientDictEntity,
      RecipeContentReleaseEntity,
      RecipeSubmissionEntity,
    ]),
  ],
  controllers: [
    RecipeContentAdminController,
    RecipeContentPackController,
    RecipeSubmissionController,
  ],
  providers: [RecipeContentService],
  exports: [RecipeContentService],
})
export class RecipeContentModule {}