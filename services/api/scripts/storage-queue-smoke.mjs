/**
 * 直传 + BullMQ + worker 端到端冒烟（不依赖 Postgres/Nest 启动）。
 * 需可达的 Redis 与 parse-worker（消费队列）。
 *
 * B10 / S4-7（U7）：不再默认连接 redis://127.0.0.1:6379。
 * B5 已删除 docker-compose 对宿主机的 6379 端口发布，Redis 只应在 compose 网络内
 * 以 redis://:<REDIS_PASSWORD>@redis:6379 访问；从宿主机直连 127.0.0.1:6379 已不可用。
 * 必须显式设置 REDIS_URL（从当前环境可达的地址）；未设置/为空时直接报错退出（exit 2）。
 *
 * 用法（在 services/api 目录下；示例中的密码/主机请替换为真实值）：
 *   bash:       REDIS_URL='redis://:<password>@<host>:<port>' node scripts/storage-queue-smoke.mjs
 *   PowerShell: $env:REDIS_URL='redis://:<password>@<host>:<port>'; node scripts/storage-queue-smoke.mjs
 * 注意：脚本会在本机（或当前容器）的 STORAGE_LOCAL_DIR（默认系统临时目录）写入样例报告，
 * 并在任务里把同一个 localDir 交给 parse-worker 读取；因此 Redis 与 worker 必须能访问该目录。
 * 若运行环境本身在 compose 网络内（如 CI 的 job 容器），用 redis://:<REDIS_PASSWORD>@redis:6379。
 * 完整说明与实测记录见 docs/IBDers-remediation/B10.md 的「S4-7 U7」小节。
 *
 * 可选环境变量：PARSE_QUEUE（默认 parse）、STORAGE_LOCAL_DIR、SMOKE_TIMEOUT_MS（默认 20000）、
 * SMOKE_READY_TIMEOUT_MS（默认 10000，显式 REDIS_URL 不可达时避免无限重试挂起）。
 */
import { Queue, QueueEvents } from "bullmq";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, dirname } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";

// 复用编译后的 local-storage 太麻烦，这里内联最小 put
import { mkdirSync, writeFileSync, existsSync } from "node:fs";
import { randomUUID } from "node:crypto";

const SCRIPT_NAME = "storage-queue-smoke.mjs";

function requireRedisUrl() {
  const raw = (process.env.REDIS_URL ?? "").trim();
  if (!raw) {
    console.error(`[${SCRIPT_NAME}] 缺少 REDIS_URL：本脚本已移除默认值 redis://127.0.0.1:6379。`);
    console.error("  原因：B5 起 docker-compose 不再向宿主机发布 Redis 6379 端口，容器内 Redis 仅在 compose 网络内以 redis:6379 可达。");
    console.error("  请显式设置当前环境可达的 Redis 连接串（含密码时形如 redis://:<password>@<host>:<port>[/db]）：");
    console.error(`    bash:       REDIS_URL='redis://:<password>@<host>:<port>' node scripts/${SCRIPT_NAME}`);
    console.error(`    PowerShell: $env:REDIS_URL='redis://:<password>@<host>:<port>'; node scripts/${SCRIPT_NAME}`);
    console.error("  若脚本本身运行在 compose 网络内，REDIS_URL 用 redis://:<REDIS_PASSWORD>@redis:6379。");
    console.error("  完整说明见 docs/IBDers-remediation/B10.md「S4-7 U7」。");
    process.exit(2);
  }
  if (!/^rediss?:\/\//i.test(raw)) {
    console.error(`[${SCRIPT_NAME}] REDIS_URL 必须以 redis:// 或 rediss:// 开头（为免泄露口令，不打印原值）。`);
    process.exit(2);
  }
  return raw;
}

function redactRedisUrl(value) {
  try {
    const parsed = new URL(value);
    return `${parsed.protocol}//${parsed.host}`;
  } catch {
    return "(REDIS_URL)";
  }
}

const url = requireRedisUrl();
const queueName = process.env.PARSE_QUEUE ?? "parse";
const jobId = `store_${Date.now()}`;

const queue = new Queue(queueName, { connection: { url } });
const events = new QueueEvents(queueName, { connection: { url } });
// 连接失败由下方限时等待统一给出可操作报错；这里挂空监听避免 EventEmitter 因未处理 error 事件直接崩栈。
queue.on("error", () => {});
events.on("error", () => {});

const readyTimeoutMs = Math.max(1, Number(process.env.SMOKE_READY_TIMEOUT_MS ?? 10000));
let connectError;
const ready = await Promise.race([
  events.waitUntilReady().then(
    () => true,
    (err) => {
      connectError = err;
      return false;
    },
  ),
  sleep(readyTimeoutMs).then(() => false),
]);
if (!ready) {
  const reason = connectError
    ? `连接失败：${connectError?.message ?? connectError}`
    : `在 ${readyTimeoutMs}ms 内未就绪`;
  console.error(`[${SCRIPT_NAME}] Redis 不可用（${redactRedisUrl(url)}）：${reason}。`);
  console.error("  请确认 REDIS_URL 是当前环境可达的地址；compose 内网用 redis://:<REDIS_PASSWORD>@redis:6379（B5 起宿主机不再发布 6379）。");
  process.exit(1);
}

const localDir = process.env.STORAGE_LOCAL_DIR ?? mkdtempSync(join(tmpdir(), "ibd-up-"));
if (!existsSync(localDir)) mkdirSync(localDir, { recursive: true });

const objectKey = `uploads/smoke/${randomUUID()}/report.txt`;
const fullPath = join(localDir, objectKey);
mkdirSync(dirname(fullPath), { recursive: true });
const sampleText = [
  "示例三甲医院A 血常规报告",
  "采集日期: 2026/01/20",
  "白细胞计数 5.5",
  "血红蛋白 132",
].join("\n");
writeFileSync(fullPath, sampleText, "utf8");

await queue.add(
  "parsePdf",
  {
    jobId,
    patientId: "smoke",
    objectKey,
    hospitalHint: "示例三甲医院A",
    reportType: "血常规",
    text: null,
    storage: { driver: "local", localDir },
  },
  { jobId, attempts: 1, removeOnComplete: 5, removeOnFail: 5 },
);

console.log(JSON.stringify({ enqueued: true, jobId, objectKey, localDir }));

const result = await Promise.race([
  new Promise((resolve) => {
    events.on("completed", ({ jobId: id, returnvalue }) => {
      if (id !== jobId) return;
      resolve(typeof returnvalue === "string" ? JSON.parse(returnvalue) : returnvalue);
    });
    events.on("failed", ({ jobId: id, failedReason }) => {
      if (id !== jobId) return;
      resolve({ error: failedReason || "failed" });
    });
  }),
  sleep(Number(process.env.SMOKE_TIMEOUT_MS ?? 20000)).then(() => ({
    error: "timeout waiting for worker",
  })),
]);

console.log(JSON.stringify({ result }, null, 2));
await queue.close();
await events.close();
process.exit(result?.error ? 1 : 0);
