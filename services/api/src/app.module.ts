import { Module } from "@nestjs/common";
import { ConfigModule } from "@nestjs/config";
import { BullModule } from "@nestjs/bullmq";
import { TypeOrmModule } from "@nestjs/typeorm";
import { HealthModule } from "./common/health.module";
import { AuthModule } from "./auth/auth.module";
import { PatientModule } from "./modules/patient/patient.module";
import { LabModule } from "./modules/lab/lab.module";
import { ExamModule } from "./modules/exam/exam.module";
import { MedicationModule } from "./modules/medication/medication.module";
import { MedicationHistoryModule } from "./modules/medication-history/medication-history.module";
import { RecordsModule } from "./modules/records/records.module";
import { InjectionModule } from "./modules/injection/injection.module";
import { SymptomModule } from "./modules/symptom/symptom.module";
import { ParseModule } from "./modules/parse/parse.module";
import { ParseReviewModule } from "./modules/parse-review/parse-review.module";
import { ExamParseModule } from "./modules/exam-parse/exam-parse.module";
import { SkillModule } from "./modules/skill/skill.module";
import { RecipeContentModule } from "./modules/recipe-content/recipe-content.module";
import { DrugReviewModule } from "./modules/drug-review/drug-review.module";
import { GeoCommunityModule } from "./modules/geo-community/geo-community.module";
import { DoctorModule } from "./modules/doctor/doctor.module";
import { DoctorDataModule } from "./modules/doctor/doctor-data.module";
import { ReminderModule } from "./modules/reminder/reminder.module";
import { SyncModule } from "./modules/sync/sync.module";
import { PushModule } from "./modules/push/push.module";
import { StorageModule } from "./storage/storage.module";
import { dataSourceOptions } from "./database/data-source";

const redisUrl = process.env.REDIS_URL ?? "redis://localhost:6379";

@Module({
  imports: [
    ConfigModule.forRoot({ isGlobal: true }),
    TypeOrmModule.forRoot(dataSourceOptions),
    BullModule.forRoot({
      connection: { url: redisUrl },
    }),
    AuthModule,
    HealthModule,
    PatientModule,
    LabModule,
    ExamModule,
    MedicationModule,
    MedicationHistoryModule,
    RecordsModule,
    InjectionModule,
    SymptomModule,
    ParseModule,
    ParseReviewModule,
    ExamParseModule,
    SkillModule,
    RecipeContentModule,
    DrugReviewModule,
    GeoCommunityModule,
    DoctorModule,
    DoctorDataModule,
    ReminderModule,
    SyncModule,
    PushModule,
    StorageModule,
  ],
})
export class AppModule {}
