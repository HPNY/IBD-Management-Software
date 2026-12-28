import { Injectable, Logger, OnModuleDestroy } from "@nestjs/common";
import Redis from "ioredis";

/** 会话换新 nonce 的一次性占用 TTL（10 分钟）。 */
export const POP_SESSION_NONCE_TTL_MS = 10 * 60_000;
/** 请求级 X-PoP nonce 的一次性占用 TTL（60 秒）。 */
export const POP_REQUEST_NONCE_TTL_MS = 60_000;

/**
 * S5-1g 一次性 nonce 存储抽象：`consume(key, ttlMs)` 返回 true 表示首次占用（成功消费），
 * 返回 false 表示 key 在 TTL 内已被消费（重放）。实现必须保证 consume 的原子性。
 */
export interface PopReplayStore {
  consume(key: string, ttlMs: number): Promise<boolean>;
}

/** Nest DI token。AuthModule 以单例 provider 提供，保证进程内跨请求共享。 */
export const POP_REPLAY_STORE = Symbol("POP_REPLAY_STORE");

/**
 * 默认实现：进程内 Map + 过期时间，惰性清理 + 定时清理（unref，不阻止进程退出）。
 * 仅单实例语义：多实例部署需设置 POP_REPLAY_STORE=redis（或网关粘性会话），否则重放窗口跨实例不共享。
 */
@Injectable()
export class InMemoryPopReplayStore implements PopReplayStore, OnModuleDestroy {
  private readonly expiries = new Map<string, number>();
  private readonly sweepTimer: ReturnType<typeof setInterval>;
  private readonly sweepEveryMs: number;

  constructor(sweepEveryMs = 60_000) {
    this.sweepEveryMs = sweepEveryMs;
    this.sweepTimer = setInterval(() => this.sweep(), this.sweepEveryMs);
    // 定时清理不应阻止进程退出（脚本/测试里只建存储时也能正常结束）。
    this.sweepTimer.unref?.();
  }

  consume(key: string, ttlMs: number): Promise<boolean> {
    const now = Date.now();
    const expiresAt = this.expiries.get(key);
    if (expiresAt !== undefined && expiresAt > now) return Promise.resolve(false);
    this.expiries.set(key, now + Math.max(1, Math.ceil(ttlMs)));
    // 惰性清理：大量写入时顺手清掉过期项，避免 Map 无界增长。
    if (this.expiries.size >= 1024) this.sweep(now);
    return Promise.resolve(true);
  }

  /** 仅诊断/测试用：当前仍保留（含未清理过期项）的键数量。 */
  size(): number {
    return this.expiries.size;
  }

  onModuleDestroy(): void {
    clearInterval(this.sweepTimer);
  }

  private sweep(now = Date.now()): void {
    for (const [key, expiresAt] of this.expiries) {
      if (expiresAt <= now) this.expiries.delete(key);
    }
  }
}

/**
 * 可选实现：Redis `SET key 1 PX ttl NX`（原子占位）。
 * 通过 POP_REPLAY_STORE=redis 启用；懒连接，只有真正 consume 时才连 Redis。
 * 固定失效策略（fail-closed）：Redis 不可用时 consume 抛错，调用方拒绝请求（不静默放行重放）。
 * 不触碰/不改变既有 BullMQ 的 Redis 配置，仅读取 REDIS_URL 建立自己的连接。
 */
export class RedisPopReplayStore implements PopReplayStore, OnModuleDestroy {
  private readonly logger = new Logger("RedisPopReplayStore");
  private readonly client: Redis;

  constructor(url: string) {
    this.client = new Redis(url, {
      lazyConnect: true,
      connectTimeout: 2_000,
      maxRetriesPerRequest: 1,
      enableOfflineQueue: true,
      retryStrategy: (times: number) => Math.min(times * 200, 2_000),
    });
    // ioredis 在连接失败时会 emit error；必须挂监听，避免未处理 error 事件让进程崩溃。
    this.client.on("error", (err: Error) => {
      this.logger.warn(`pop replay store redis error: ${err.message}`);
    });
  }

  async consume(key: string, ttlMs: number): Promise<boolean> {
    const reply = await this.client.set(key, "1", "PX", Math.max(1, Math.ceil(ttlMs)), "NX");
    if (reply === "OK") return true;
    if (reply === null) return false;
    throw new Error(`unexpected Redis SET NX reply: ${String(reply)}`);
  }

  async onModuleDestroy(): Promise<void> {
    try {
      await this.client.quit();
    } catch {
      this.client.disconnect();
    }
  }
}

/**
 * 按 POP_REPLAY_STORE 选择实现：默认 memory（不依赖 Redis，不影响默认启动与测试）；
 * `redis` 时使用 REDIS_URL（缺省 redis://localhost:6379）。未知取值直接报错，避免静默降级。
 */
export function createPopReplayStore(env: NodeJS.ProcessEnv = process.env): PopReplayStore {
  const mode = (env.POP_REPLAY_STORE ?? "memory").trim().toLowerCase();
  if (mode === "redis") {
    return new RedisPopReplayStore(env.REDIS_URL ?? "redis://localhost:6379");
  }
  if (mode === "" || mode === "memory") {
    return new InMemoryPopReplayStore();
  }
  throw new Error(
    `unsupported POP_REPLAY_STORE="${env.POP_REPLAY_STORE}" (expected "memory" or "redis")`,
  );
}
