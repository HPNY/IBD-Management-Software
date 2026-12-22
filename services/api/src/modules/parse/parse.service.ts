import { Injectable, Logger, NotFoundException } from "@nestjs/common";
import { InjectQueue } from "@nestjs/bullmq";
import { InjectRepository } from "@nestjs/typeorm";
import { Queue } from "bullmq";
import { Repository } from "typeorm";
import { ParseJobEntity } from "../../database/entities";
import { ParseReviewService } from "../parse-review/parse-review.service";
import { LabService } from "../lab/lab.service";
import { PatientService } from "../patient/patient.service";
import { SkillService } from "../skill/skill.service";
import { normalizeParseEngine, resolveLabSource } from "./parse-source";
import { StorageService } from "../../storage/storage.service";
import { PARSE_QUEUE } from "./parse.constants";

export interface EnqueueParseInput {
  patientId?: string;
  objectKey?: string;
  hospitalHint?: string;
  text?: string;
  reportType?: string;
  /**
   * R14-15：这份文件是否需要人工核对（PRD §2.1.6.1）。
   * true 时 job 状态为 `awaiting_review`，并写入 `parse_review_queue`；
   * 同一 fileName 重复失败只累加 failCount，不新增行。
   */
  needsReview?: boolean;
  /** 需要核对时展示给用户的文件名（默认取 objectKey 末段）。 */
  fileName?: string;
  /** 缺失字段（如 ["解析结果"] / ["全部指标"]）。 */
  missingFields?: string[];
  /** 失败/缺失原因（原样展示，不做解读）。 */
  reason?: string;
}

export interface ConfirmParseInput {
  items: Array<{
    nameNorm: string;
    nameRaw?: string;
    value: number;
    unit?: string;
    refMin?: number;
    refMax?: number;
    flag?: "high" | "low" | null;
  }>;
  date?: string;
  deviceId?: string;
  /** 默认 true：自动生成/升版 Skill */
  generateSkill?: boolean;
  /** 默认 true：confirm 后删除云端 PDF 原件（用完即删） */
  deleteSource?: boolean;
}

export interface ParseWorkerResult {
  engine: string;
  date?: string | null;
  items?: unknown[];
  skillVersion?: string | null;
  error?: string;
  engineDetail?: string | null;
}

@Injectable()
export class ParseService {
  private readonly logger = new Logger(ParseService.name);

  constructor(
    @InjectQueue(PARSE_QUEUE)
    private readonly queue: Queue,
    @InjectRepository(ParseJobEntity)
    private readonly jobs: Repository<ParseJobEntity>,
    private readonly patients: PatientService,
    private readonly storage: StorageService,
    private readonly skills: SkillService,
    private readonly labs: LabService,
    private readonly reviews: ParseReviewService,
  ) {}

  async enqueue(userId: string, input: EnqueueParseInput): Promise<ParseJobEntity> {
    if (!input.objectKey && !input.text) {
      throw new NotFoundException("objectKey or text required");
    }
    // B5 / P0-6：patientId 必须归属当前用户（他人 patientId -> 404），
    // 否则攻击者可把任务挂到他人档案下并借此读写他人解析任务。
    const patientId = await this.patients.resolveOwnedPatientId(
      userId,
      input.patientId,
    );
    const objectKey = input.objectKey ?? `inline://${patientId}`;
    // R14-15：需要人工核对时状态直接是 awaiting_review（该枚举此前从未被赋值）。
    const entity = await this.jobs.save(
      this.jobs.create({
        patientId,
        objectKey,
        hospitalHint: input.hospitalHint ?? null,
        reportType: input.reportType ?? null,
        status: input.needsReview ? "awaiting_review" : "queued",
      }),
    );

    if (input.needsReview) {
      const fileName =
        (input.fileName ?? input.objectKey?.split("/").pop() ?? "").trim() ||
        "inline-report";
      await this.reviews.upsertQueue(userId, {
        fileName,
        parseJobId: entity.id,
        missingFields: input.missingFields ?? null,
        reason: input.reason ?? null,
        status: "pending",
      });
      this.logger.log(
        `parse job ${entity.id} awaiting_review file=${fileName}`,
      );
    }

    // 库内 Skill 优先，随任务下发给 worker
    let skill: unknown = null;
    if (input.hospitalHint && input.reportType) {
      skill = await this.skills.getActiveSkillContent(
        input.hospitalHint,
        input.reportType,
      );
    }

    try {
      await this.queue.add(
        "parsePdf",
        {
          jobId: entity.id,
          patientId,
          objectKey: input.objectKey ?? null,
          hospitalHint: input.hospitalHint ?? null,
          text: input.text ?? null,
          reportType: input.reportType ?? null,
          skill,
          storage: {
            driver: this.storage.driver,
            localDir: process.env.STORAGE_LOCAL_DIR ?? "var/uploads",
            bucket: process.env.S3_BUCKET ?? null,
            endpoint: process.env.S3_ENDPOINT ?? null,
          },
        },
        {
          jobId: entity.id,
          attempts: 2,
          removeOnComplete: 100,
          removeOnFail: 200,
        },
      );
      this.logger.log(
        `parse job ${entity.id} enqueued skill=${skill ? "db" : "none"}`,
      );
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      this.logger.error(`enqueue failed for ${entity.id}: ${message}`);
      // P0-5：入队失败意味着这个 job 永远不会被处理，原件必须立刻删，
      // 否则云端长期残留 PHI（用户看到的是「失败」，但文件还在服务器上）。
      const purged = await this.removeSourceObject(entity);
      return this.jobs.save({
        ...entity,
        status: "failed",
        error: `queue unavailable: ${message}`,
        sourceDeleted: entity.sourceDeleted || purged,
        retainSource: entity.retainSource,
      });
    }

    // R14-15：待核对的任务保持 awaiting_review，直到 confirm 闭合队列。
    return this.jobs.save({
      ...entity,
      status: input.needsReview ? "awaiting_review" : "running",
    });
  }

  async get(id: string): Promise<ParseJobEntity> {
    let job = await this.jobs.findOne({ where: { id } });
    if (!job) throw new NotFoundException(`parse job ${id} not found`);
    // QueueEvents 不可靠时的兜底：从 BullMQ 拉终态
    if (job.status === "queued" || job.status === "running") {
      try {
        const qJob = await this.queue.getJob(id);
        if (qJob) {
          const state = await qJob.getState();
          if (state === "completed") {
            const ret = qJob.returnvalue as ParseWorkerResult | string;
            const result =
              typeof ret === "string" ? (JSON.parse(ret) as ParseWorkerResult) : ret;
            await this.markCompleted(id, result ?? {});
            job = (await this.jobs.findOne({ where: { id } })) ?? job;
          } else if (state === "failed") {
            await this.markFailed(id, qJob.failedReason || "worker failed");
            job = (await this.jobs.findOne({ where: { id } })) ?? job;
          }
        }
      } catch (e) {
        this.logger.debug(`queue sync skip ${id}: ${String(e)}`);
      }
    }
    return job;
  }

  /** 按用户取 job（归属校验，防 IDOR） */
  async getForUser(userId: string, id: string): Promise<ParseJobEntity> {
    const job = await this.get(id);
    const patient = await this.patients.ensurePatientForUser(userId);
    if (job.patientId !== patient.id) {
      throw new NotFoundException(`parse job ${id} not found`);
    }
    return job;
  }

  async list(userId: string, patientId?: string): Promise<ParseJobEntity[]> {
    // B5 / P0-6：修复 IDOR —— 传入他人 patientId 一律 404，不再回退为「按传入值直接查」。
    const pid = await this.patients.resolveOwnedPatientId(userId, patientId);
    return this.jobs.find({
      where: { patientId: pid },
      order: { createdAt: "DESC" },
    });
  }

  /**
   * 用户确认解析结果 → 写 LabResult，并自动生成/升版 ParseSkill。
   */
  async confirm(userId: string, jobId: string, input: ConfirmParseInput) {
    const job = await this.getForUser(userId, jobId);
    if (!input.items?.length) {
      throw new NotFoundException("items required");
    }
    const date =
      input.date ||
      job.reportDate ||
      new Date().toISOString().slice(0, 10);

    const lab = await this.labs.create(userId, {
      patientId: job.patientId,
      date,
      hospital: job.hospitalHint ?? undefined,
      items: input.items,
      // T2：来源按解析任务真实引擎写入（skill|ai），不再恒写 skill；
      // 旧任务兼容回退见 parse-source.ts（旧数据不回填）。
      source: resolveLabSource(job),
      deviceId: input.deviceId || "confirm",
    });

    let skillResult: Awaited<ReturnType<SkillService["upsertFromConfirmed"]>> | null =
      null;
    if (input.generateSkill !== false && job.hospitalHint && job.reportType) {
      try {
        skillResult = await this.skills.upsertFromConfirmed({
          hospital: job.hospitalHint,
          reportType: job.reportType,
          items: input.items,
          reportDate: date,
          userId,
        });
      } catch (e) {
        this.logger.warn(`skill upsert failed: ${String(e)}`);
      }
    }

    // 裁定 2：retainSource 是「用户明确要求永久保留」的显式承诺 —— 一旦置位，
    // 后续 confirm 即使 deleteSource 走默认 true 也不再删，否则承诺无法兑现。
    const keepSource = job.retainSource || input.deleteSource === false;
    const deleteSource = !keepSource;
    let sourceDeleted = job.sourceDeleted;
    if (deleteSource && !sourceDeleted) {
      sourceDeleted = await this.removeSourceObject(job);
      if (sourceDeleted) this.logger.log(`deleted source for parse job ${job.id}`);
    }

    const updated = await this.jobs.save({
      ...job,
      confirmedItems: input.items,
      confirmedAt: new Date(),
      labResultId: lab.id,
      reportDate: date,
      skillVersionId: skillResult?.versionId ?? job.skillVersionId,
      sourceDeleted,
      retainSource: keepSource,
    });

    // R14-15：confirm 成功即闭合该 job 的待核对行（pending → manual_fixed）。
    const review = await this.reviews.resolveByJob(userId, job.id);

    return {
      job: updated,
      labResultId: lab.id,
      skill: skillResult,
      sourceDeleted,
      reviewResolved: review.resolved,
    };
  }

  /** 单独删除解析原件（未 confirm 或需再次清理）。带归属校验。 */
  async deleteSource(
    userId: string,
    jobId: string,
  ): Promise<{ sourceDeleted: boolean }> {
    const job = await this.getForUser(userId, jobId);
    if (job.sourceDeleted) return { sourceDeleted: true };
    if (!job.objectKey.startsWith("inline://")) {
      await this.storage.delete(job.objectKey);
    }
    const updated = await this.jobs.save({ ...job, sourceDeleted: true });
    return { sourceDeleted: updated.sourceDeleted };
  }

  async markCompleted(jobId: string, result: ParseWorkerResult) {
    const job = await this.jobs.findOne({ where: { id: jobId } });
    if (!job) return;
    const rawDate = result.date;
    const reportDate =
      rawDate && /^\d{4}-\d{2}-\d{2}$/.test(rawDate) ? rawDate : job.reportDate;
    // P0-5：worker 正常返回但结果带 error（如 P2-8 的引擎缺失）→ job 判失败。
    // BullMQ 视角这是 completed，不会再重试，所以原件可以立刻删。
    const failed = Boolean(result.error);
    const purged = failed ? await this.removeSourceObject(job) : job.sourceDeleted;
    await this.jobs.save({
      ...job,
      status: failed ? "failed" : "done",
      items: result.items ?? [],
      skillVersionId: result.skillVersion ?? null,
      // T2：持久化真实引擎（skill|ai|ai-empty→ai），confirm 写 source 的依据
      engine: normalizeParseEngine(result.engine),
      error: result.error ?? null,
      reportDate,
      sourceDeleted: job.sourceDeleted || purged,
    });
  }

  async markFailed(jobId: string, error: string) {
    const job = await this.jobs.findOne({ where: { id: jobId } });
    if (!job) return;
    // P0-5：失败也是终点，原件必须删。但 worker 配了 attempts:2，第一次失败就删
    // 会让第二次重试必然 FileNotFoundError —— 只在「不会再重试」时删。
    const terminal = await this.isTerminalFailure(jobId);
    const purged = terminal ? await this.removeSourceObject(job) : false;
    await this.jobs.save({
      ...job,
      status: "failed",
      error,
      // 注意：purge 失败时保持原值（false），否则 sweep 会跳过、原件永久残留。
      sourceDeleted: job.sourceDeleted || purged,
      retainSource: job.retainSource,
    });
  }

  /**
   * P0-5：删除云端原件（幂等，只删对象、不落库）。
   * 返回 true 表示「原件已不存在」—— 含 inline://（无云端对象）与本来就已删。
   * 返回 false 表示删除失败：调用方**不得**把 sourceDeleted 置 true，
   * 否则兜底 sweep 会跳过这个 job，原件永久残留。
   */
  private async removeSourceObject(job: ParseJobEntity): Promise<boolean> {
    if (job.sourceDeleted || job.objectKey.startsWith("inline://")) return true;
    try {
      await this.storage.delete(job.objectKey);
      return true;
    } catch (e) {
      this.logger.warn(`delete source failed for ${job.id}: ${String(e)}`);
      return false;
    }
  }

  /**
   * worker 配了 attempts:2（enqueue）。BullMQ 只在「重试耗尽」后才把 job 置于
   * failed 状态；仍为 waiting/delayed 说明还有重试，此时删原件会让重试必然失败。
   * 队列查询本身失败时按终态处理：隐私优先，且 sweep 会在保留期后兜底。
   */
  private async isTerminalFailure(jobId: string): Promise<boolean> {
    try {
      const qJob = await this.queue.getJob(jobId);
      if (!qJob) return true; // 已被 removeOnFail 清理 → 不可能再重试
      const state = await qJob.getState();
      return state === "failed" || state === "completed";
    } catch (e) {
      this.logger.warn(`cannot resolve attempt state for ${jobId}: ${String(e)}`);
      return true;
    }
  }
}
