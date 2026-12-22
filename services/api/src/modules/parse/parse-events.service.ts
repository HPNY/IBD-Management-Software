import { Injectable, Logger, OnModuleDestroy, OnModuleInit } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { QueueEvents } from "bullmq";
import { ParseService, ParseWorkerResult } from "./parse.service";
import { PARSE_QUEUE } from "./parse.constants";

/**
 * 监听 Python parse-worker 的完成/失败事件，回写 Postgres。
 * 不在此进程消费任务本身，避免与 Worker 抢队列。
 */
@Injectable()
export class ParseEventsService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(ParseEventsService.name);
  private events: QueueEvents | null = null;

  constructor(
    private readonly parse: ParseService,
    private readonly config: ConfigService,
  ) {}

  onModuleInit() {
    const url = this.config.get<string>("REDIS_URL") ?? "redis://localhost:6379";
    if (this.config.get("REDIS_EVENTS") === "off") return;

    try {
      this.events = new QueueEvents(PARSE_QUEUE, {
        connection: { url },
      });

      void this.events
        .waitUntilReady()
        .then(() => {
          this.logger.log("Parse QueueEvents ready");
        })
        .catch((e: unknown) => {
          this.logger.warn(`QueueEvents not ready: ${String(e)}`);
        });

      // QueueEvents 的监听器签名是 (args) => void：直接传 async 函数会让
      // 回写失败变成未处理的 Promise 拒绝。改为同步注册 + 显式 void 调用，
      // 失败路径在下面的私有方法里各自收口。
      this.events.on("completed", ({ jobId, returnvalue }) => {
        void this.persistCompleted(jobId, returnvalue);
      });

      this.events.on("failed", ({ jobId, failedReason }) => {
        void this.persistFailed(jobId, failedReason);
      });
    } catch (err) {
      this.logger.warn(`QueueEvents disabled: ${String(err)}`);
      this.events = null;
    }
  }

  /** 完成事件回写：失败只记日志，不阻断 QueueEvents 后续事件。 */
  private async persistCompleted(jobId: string, returnvalue: unknown): Promise<void> {
    try {
      const result =
        typeof returnvalue === "string"
          ? (JSON.parse(returnvalue) as ParseWorkerResult)
          : ((returnvalue ?? {}) as ParseWorkerResult);
      await this.parse.markCompleted(jobId, result);
      this.logger.log(`job ${jobId} done engine=${result.engine ?? "?"}`);
    } catch (err) {
      this.logger.error(`failed to persist completed job ${jobId}: ${String(err)}`);
    }
  }

  /** 失败事件回写：markFailed 自身失败时同样只记日志，避免未处理拒绝。 */
  private async persistFailed(jobId: string, failedReason: string): Promise<void> {
    try {
      await this.parse.markFailed(jobId, failedReason || "worker failed");
      this.logger.warn(`job ${jobId} failed: ${failedReason}`);
    } catch (err) {
      this.logger.error(`failed to persist failed job ${jobId}: ${String(err)}`);
    }
  }

  async onModuleDestroy() {
    if (this.events) await this.events.close();
  }
}
