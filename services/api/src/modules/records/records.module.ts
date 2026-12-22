import { Module } from "@nestjs/common";
import { TypeOrmModule } from "@nestjs/typeorm";
import {
  EncounterEntity,
  ImmunizationEntity,
  NutritionRecordEntity,
  PsychCheckEntity,
} from "../../database/entities";
import { EncounterController } from "./encounter.controller";
import { ImmunizationController } from "./immunization.controller";
import { NutritionRecordController } from "./nutrition-record.controller";
import { PsychCheckController } from "./psych-check.controller";
import { RecordsService } from "./records.service";

/**
 * R14-13：就诊 / 营养 / 疫苗与感染筛查 / 心理筛查 四组记录。
 * 独立于 medication / monitoring：这里只记患者自己填的事实与分值，不改写用药与监测。
 */
@Module({
  imports: [
    TypeOrmModule.forFeature([
      EncounterEntity,
      ImmunizationEntity,
      NutritionRecordEntity,
      PsychCheckEntity,
    ]),
  ],
  controllers: [
    EncounterController,
    ImmunizationController,
    NutritionRecordController,
    PsychCheckController,
  ],
  providers: [RecordsService],
  exports: [RecordsService],
})
export class RecordsModule {}
