import { Module } from "@nestjs/common";
import { TypeOrmModule } from "@nestjs/typeorm";
import { MedicationChangeEntity, MonitoringItemEntity } from "../../database/entities";
import { MedicationChangeController } from "./medication-change.controller";
import { MonitoringItemController } from "./monitoring-item.controller";
import { MedicationHistoryService } from "./medication-history.service";

/**
 * R14-14：用药变更史（七类）+ 用药监测清单。
 * 独立于 medication 模块：变更史记「方案变化」，不改写当前用药行。
 */
@Module({
  imports: [TypeOrmModule.forFeature([MedicationChangeEntity, MonitoringItemEntity])],
  controllers: [MedicationChangeController, MonitoringItemController],
  providers: [MedicationHistoryService],
  exports: [MedicationHistoryService],
})
export class MedicationHistoryModule {}
