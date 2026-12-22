/**
 * env-guard 单元冒烟：pnpm --filter @ibd/api smoke:env
 *
 * B5 / P1-15 追加用例：
 * - 模板占位值（.env.example 的 change-me-jwt-secret / change-me-storage-secret）必须被拒（A4）；
 * - test- 前缀同样视为占位值；
 * - REDIS_PASSWORD 生产必填、占位值必拒（U10）；
 * - NODE_ENV=prod 别名必须按生产判定（A5）。
 *
 * B10 / S4-8（U8）追加用例：
 * - docker-compose.yml 的 DEV_SMS_CODE 默认值必须是非空开发固定码 123456（不再注入空串）；
 * - 该默认值在非生产放行（配合 ENABLE_DEV_SMS_LOGIN 默认 true 可启动并登录）；
 * - 生产仍拒绝 123456 / 空串 / 空白 / 过短 / dev / 占位值（env-guard 未放宽）。
 */
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { assertSafeRuntimeConfig } from "../src/config/env-guard";

function expectThrow(name: string, env: NodeJS.ProcessEnv) {
  try {
    assertSafeRuntimeConfig(env);
    throw new Error(`${name}: expected throw`);
  } catch (e) {
    if (String(e).includes("expected throw")) throw e;
    console.log(`OK ${name}`);
  }
}

function expectPass(name: string, env: NodeJS.ProcessEnv) {
  assertSafeRuntimeConfig(env);
  console.log(`OK ${name}`);
}

/** 一份「合法生产配置」基线：每个用例只改一个字段，保证报错来自该字段。 */
const VALID_PROD: NodeJS.ProcessEnv = {
  NODE_ENV: "production",
  DEV_SMS_CODE: "998877",
  DB_SYNC: "false",
  DOCTOR_ADMIN_TOKEN: "a-strong-admin-token-value",
  STORAGE_SECRET: "strong-secret-value",
  JWT_SECRET: "strong-jwt-secret-value",
  PUBLIC_BASE_URL: "https://ibders.example.com",
  DATABASE_URL: "postgres://ibd:strong-pass@db:5432/ibd",
  REDIS_PASSWORD: "a-strong-redis-password",
};

// --- 非生产：不套用生产强校验 ---
expectPass("dev-defaults-ok", { NODE_ENV: "development" });
expectPass("dev-sms-login-switch-ok", {
  NODE_ENV: "development",
  ENABLE_DEV_SMS_LOGIN: "true",
});
// 拼写错误按非生产处理（仅告警），不应崩溃
expectPass("node-env-typo-nonprod", { NODE_ENV: "prd" });

// --- 生产：原有规则 ---
expectThrow("prod-dev-sms", { ...VALID_PROD, DEV_SMS_CODE: "123456" });
expectThrow("prod-db-sync", { ...VALID_PROD, DB_SYNC: "true" });
expectThrow("prod-localhost-base", {
  ...VALID_PROD,
  PUBLIC_BASE_URL: "http://localhost:3000",
});
expectThrow("prod-default-storage", {
  ...VALID_PROD,
  STORAGE_SECRET: "dev-storage-secret",
});
expectThrow("prod-default-admin-token", {
  ...VALID_PROD,
  DOCTOR_ADMIN_TOKEN: "dev-doctor-admin",
});
expectThrow("prod-dev-sms-login-switch", {
  ...VALID_PROD,
  ENABLE_DEV_SMS_LOGIN: "true",
});

// --- 生产：B5 新增规则 ---
// A4：照抄 .env.example 起生产必须被拒
expectThrow("prod-template-jwt-secret", {
  ...VALID_PROD,
  JWT_SECRET: "change-me-jwt-secret",
});
expectThrow("prod-template-storage-secret", {
  ...VALID_PROD,
  STORAGE_SECRET: "change-me-storage-secret",
});
// test- 前缀同属占位值
expectThrow("prod-test-prefix-secret", {
  ...VALID_PROD,
  JWT_SECRET: "test-jwt-secret",
});
// U10：Redis 密码
expectThrow("prod-missing-redis-password", (() => {
  const env = { ...VALID_PROD };
  delete env.REDIS_PASSWORD;
  return env;
})());
expectThrow("prod-default-redis-password", {
  ...VALID_PROD,
  REDIS_PASSWORD: "ibd-redis-change-me",
});
expectThrow("prod-redis-url-placeholder", {
  ...VALID_PROD,
  REDIS_URL: "redis://:ibd-redis-change-me@redis:6379",
});

// --- A5：NODE_ENV=prod 别名按生产判定 ---
expectThrow("prod-alias-enforced", {
  ...VALID_PROD,
  NODE_ENV: "prod",
  DEV_SMS_CODE: "123456",
});
expectPass("prod-alias-ok", { ...VALID_PROD, NODE_ENV: "prod" });

// --- 合法生产配置必须放行 ---
expectPass("prod-ok", { ...VALID_PROD });

// --- B10 / S4-8（U8）：compose 默认 DEV_SMS_CODE 与 env-guard 的配合 ---
const composeText = readFileSync(
  resolve(__dirname, "../../../docker-compose.yml"),
  "utf8",
);
const composeSmsMatch = composeText.match(
  /^\s*DEV_SMS_CODE:\s*\$\{DEV_SMS_CODE:-([^}]*)\}\s*$/m,
);
if (!composeSmsMatch) {
  throw new Error("docker-compose.yml: 未找到 DEV_SMS_CODE 默认值");
}
const composeDefaultSms = composeSmsMatch[1];
if (composeDefaultSms !== "123456") {
  throw new Error(
    `docker-compose.yml: DEV_SMS_CODE 默认值应为 123456，实际为 "${composeDefaultSms}"`,
  );
}
console.log(`OK compose-dev-sms-default-is-123456 (${composeDefaultSms})`);
// 非生产：compose 默认值放行；开发登录开关默认 true 也放行
expectPass("dev-compose-default-sms-ok", {
  NODE_ENV: "development",
  DEV_SMS_CODE: composeDefaultSms,
  ENABLE_DEV_SMS_LOGIN: "true",
});
// 生产：compose 默认值 / 空串 / 空白 / 过短 / dev / 占位值仍全部拒绝
expectThrow("prod-compose-default-sms-rejected", {
  ...VALID_PROD,
  DEV_SMS_CODE: composeDefaultSms,
});
expectThrow("prod-empty-sms-rejected", { ...VALID_PROD, DEV_SMS_CODE: "" });
expectThrow("prod-whitespace-sms-rejected", { ...VALID_PROD, DEV_SMS_CODE: "   " });
expectThrow("prod-short-sms-rejected", { ...VALID_PROD, DEV_SMS_CODE: "12345" });
expectThrow("prod-dev-literal-sms-rejected", { ...VALID_PROD, DEV_SMS_CODE: "dev" });
expectThrow("prod-placeholder-sms-rejected", {
  ...VALID_PROD,
  DEV_SMS_CODE: "change-me-sms-code",
});
expectThrow("prod-dev-prefix-sms-rejected", {
  ...VALID_PROD,
  DEV_SMS_CODE: "dev-sms-code",
});

console.log("ALL_PASS");
