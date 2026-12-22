/**
 * 启动前配置校验：production 下禁止危险默认值。
 * 由 main.ts 在 Nest 启动前调用。
 *
 * B5 / P1-15（B5-决策.md U7、U8、U10）：
 * - 占位值判定由「逐条列字面量」改为「形态匹配」：命中 change-me / changeme /
 *   dev- / test- 前缀，或包含 change-me 子串，一律视为占位值；
 * - NODE_ENV 归一化：production 与 prod 都判定为生产，其余（含拼写错误）按非生产处理并告警；
 * - REDIS_PASSWORD 生产必填且不得为占位值。
 */

/**
 * 危险默认值判定（U7）：不再只拦 `dev-jwt-secret-change-me` 这类字面量。
 * 命中 `change-me` / `changeme` / `dev-` / `test-` 前缀，或包含 `change-me` 子串，
 * 即视为占位值 —— 覆盖 .env.example 里 `change-me-jwt-secret`、`change-me-storage-secret`、
 * docker-compose 的 `ibd-redis-change-me` 等模板值。
 */
function isPlaceholderSecret(value: string | undefined): boolean {
  const v = (value ?? "").trim().toLowerCase();
  if (!v) return true;
  if (v.startsWith("change-me") || v.startsWith("changeme")) return true;
  if (v.startsWith("dev-") || v.startsWith("test-")) return true;
  return v.includes("change-me");
}

export function assertSafeRuntimeConfig(env: NodeJS.ProcessEnv = process.env): void {
  // U8：NODE_ENV 归一化，`prod` 与 `production` 等价；其余一律按非生产处理。
  const rawNodeEnv = env.NODE_ENV ?? "development";
  const nodeEnv = rawNodeEnv.trim().toLowerCase();
  const isProd = nodeEnv === "production" || nodeEnv === "prod";
  const errors: string[] = [];
  const warnings: string[] = [];

  if (!isProd) {
    // 拼写错误（如 prd / Productionx）会静默退化成非生产配置，是最隐蔽的一类事故。
    if (nodeEnv !== "development") {
      warnings.push(
        `NODE_ENV="${rawNodeEnv}" is not a recognized value; running with non-production safeguards`,
      );
    }
    for (const w of warnings) {
      console.warn(`[config] WARNING: ${w}`);
    }
    return;
  }

  // 1) 开发验证码禁止带入生产
  const sms = (env.DEV_SMS_CODE ?? "123456").trim();
  if (!sms || sms === "123456" || sms === "dev" || sms.length < 6 || isPlaceholderSecret(sms)) {
    errors.push("DEV_SMS_CODE must not be the development default when NODE_ENV=production");
  }
  // H2: 开发短信登录开关在生产必须关闭
  if (env.ENABLE_DEV_SMS_LOGIN === "true") {
    errors.push("ENABLE_DEV_SMS_LOGIN=true is forbidden when NODE_ENV=production");
  }

  // 2) 禁止 TypeORM synchronize
  if (env.DB_SYNC === "true") {
    errors.push("DB_SYNC=true is forbidden when NODE_ENV=production");
  }

  // 2b) 医生审核管理令牌禁止默认值
  const adminToken = (env.DOCTOR_ADMIN_TOKEN ?? "").trim();
  if (!adminToken) {
    errors.push("DOCTOR_ADMIN_TOKEN is required in production");
  } else if (adminToken.length < 12 || isPlaceholderSecret(adminToken)) {
    errors.push("DOCTOR_ADMIN_TOKEN must be set to a strong non-default value in production");
  }

  // 3) 存储签名密钥
  const storageSecret = (env.STORAGE_SECRET ?? "").trim();
  if (!storageSecret) {
    errors.push("STORAGE_SECRET is required in production");
  } else if (isPlaceholderSecret(storageSecret)) {
    errors.push(
      "STORAGE_SECRET must not be a placeholder value (change-me / changeme / dev- / test-) in production",
    );
  }

  // 4) JWT
  const jwtSecret = (env.JWT_SECRET ?? "").trim();
  if (!jwtSecret) {
    errors.push("JWT_SECRET is required in production");
  } else if (isPlaceholderSecret(jwtSecret)) {
    errors.push(
      "JWT_SECRET must not be a placeholder value (change-me / changeme / dev- / test-) in production",
    );
  }

  // 5) PUBLIC_BASE_URL
  const base = (env.PUBLIC_BASE_URL ?? "").trim().toLowerCase();
  if (!base) {
    errors.push("PUBLIC_BASE_URL is required in production");
  } else if (base.includes("localhost") || base.includes("127.0.0.1")) {
    errors.push("PUBLIC_BASE_URL must not use localhost/127.0.0.1 in production");
  } else if (base.startsWith("http://") && !base.includes("127.0.0.1")) {
    warnings.push("PUBLIC_BASE_URL uses http:// in production; prefer https://");
  }

  // 6) 数据库 URL 密码强度（弱口令）
  const dbUrl = env.DATABASE_URL ?? "";
  if (/postgres:\/\/[^:]+:(ibd|password|postgres|test)@/i.test(dbUrl)) {
    warnings.push("DATABASE_URL appears to use a weak/dev password in production");
  }

  // 7) Redis 密码（U10）：生产必填且不得为占位值
  const redisPassword = (env.REDIS_PASSWORD ?? "").trim();
  if (!redisPassword) {
    errors.push("REDIS_PASSWORD is required in production");
  } else if (isPlaceholderSecret(redisPassword)) {
    errors.push(
      "REDIS_PASSWORD must not be a placeholder value (change-me / changeme / dev- / test-) in production",
    );
  }

  // 7b) REDIS_URL 内嵌占位密码（compose 会展开成 redis://:ibd-redis-change-me@redis:6379）
  if (/^rediss?:\/\/:[^@]*change-me/i.test(env.REDIS_URL ?? "")) {
    errors.push("REDIS_URL must not embed a placeholder password in production");
  }

  for (const w of warnings) {
    console.warn(`[config] WARNING: ${w}`);
  }

  if (errors.length) {
    throw new Error(`[config] Refusing to start in production:\n- ${errors.join("\n- ")}`);
  }
}