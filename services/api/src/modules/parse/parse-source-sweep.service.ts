import { Injectable, Logger, OnModuleDestroy, OnModuleInit } from "@nestjs/common";
import { InjectRepository } from "@nestjs/typeorm";
import { In, LessThan, Repository } from "typeorm";
import { ParseJobEntity } from "../../database/entities";
import { StorageService } from "../../storage/storage.service";

/**
 * B4 裁定 1/5/6：解析原件兜底清理。
 *
 * 只做一件事：终态 job（done/failed）超过 PARSE_SOURCE_RETENTION_HOURS 仍未删原件时，
 * 删掉云端对象并把 sourceDeleted 置 true。这是「删除失败不丢数据」的兜底，不是主路径：
 * 主路径在 confirm / markCompleted(error) / markFailed（最后一次尝试）。
 *
 * 硬约束：
 * - 只扫 done/failed，**完全不碰 queued/running**（裁定 6：worker 只在任务开始时取一次
 *   对象，删掉排队中的原件会让补跑必然失败）。
 * - 跳过 retainSource=true（裁定 2：用户明确要求永久保留）。
 * - 幂等（sourceDeleted 已 true 的不选）、防重入、timer.unref()。
 * - 配置走 process.env（裁定 5：与本模块既有写法一致，不引入 ConfigService）。
 */
@Injectable()
export class ParseSourceSweepService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(ParseSourceSweepService.name);
  private timer: NodeJS.Timeout | null = null;
  private running = false;

  constructor(
    @InjectRepository(ParseJobEntity)
    private readonly jobs: Repository<ParseJobEntity>,
    private readonly storage: StorageService,
  ) {}

  onModuleInit(): void {
    if (process.env.PARSE_SOURCE_SWEEP_ENABLED === "false") {
      this.logger.log("parse source sweep disabled (PARSE_SOURCE_SWEEP_ENABLED=false)");
      return;
    }
    const intervalMs = this.positiveInt("PARSE_SOURCE_SWEEP_INTERVAL_MS", 3_600_000);
    this.timer = setInterval(() => {
      void this.sweepOnce().catch((err: unknown) => {
        this.logger.warn(`parse source sweep failed: ${String(err)}`);
      });
    }, intervalMs);
    // unref：定时器不得阻止进程退出，否则 Nest 优雅关闭会挂住。
    this.timer.unref?.();
    this.logger.log(
      `parse source sweep started intervalMs=${intervalMs} retentionHours=${this.retentionHours()}`,
    );
  }

  onModuleDestroy(): void {
    if (this.timer) {
      clearInterval(this.timer);
      this.timer = null;
    }
  }

  /**
   * 单轮兜底。定时器调用，测试与验收脚本也可直接调用。
   * 返回计数，便于日志与断言。
   */
  async sweepOnce(
    now: Date = new Date(),
  ): Promise<{ scanned: number; deleted: number; failed: number }> {
    const result = { scanned: 0, deleted: 0, failed: 0 };
    // 防重入：上一轮没跑完就跳过，避免两个 tick 抢同一批 job。
    if (this.running) {
      this.logger.debug("parse source sweep already running; skip tick");
      return result;
    }
    this.running = true;
    try {
      const cutoff = new Date(now.getTime() - this.retentionHours() * 3_600_000);
      const stale = await this.jobs.find({
        where: {
          status: In(["done", "failed"]),
          sourceDeleted: false,
          retainSource: false,
          updatedAt: LessThan(cutoff),
        },
        order: { updatedAt: "ASC" },
        take: 200,
      });
      result.scanned = stale.length;
      for (const job of stale) {
        try {
          if (!job.objectKey.startsWith("inline://")) {
            await this.storage.delete(job.objectKey);
          }
          // 用 update 而不是 save：不覆盖并发写入的其它列（例如 confirm 刚写的 labResultId）。
          await this.jobs.update({ id: job.id }, { sourceDeleted: true });
          result.deleted += 1;
        } catch (err) {
          result.failed += 1;
          this.logger.warn(`parse source sweep: delete failed for ${job.id}: ${String(err)}`);
        }
      }
      if (result.scanned > 0) {
        this.logger.log(
          `parse source sweep scanned=${result.scanned} deleted=${result.deleted} failed=${result.failed}`,
        );
      }
      return result;
    } finally {
      this.running = false;
    }
  }

  private retentionHours(): number {
    return this.positiveInt("PARSE_SOURCE_RETENTION_HOURS", 24);
  }

  private positiveInt(name: string, fallback: number): number {
    const raw = Number(process.env[name]);
    return Number.isFinite(raw) && raw > 0 ? raw : fallback;
  }
}
