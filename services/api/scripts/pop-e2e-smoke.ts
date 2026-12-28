/**
 * S5-1e/f/g PoP 服务端端到端冒烟（真实 HTTP 层，不依赖 DB / Redis / supertest）。
 *
 * 运行：pnpm --filter @ibd/api smoke:pop-e2e
 * 组成：NestFactory 装配 AuthController + 测试用受保护 GET /api/v1/pop-ping 控制器 + 真实
 *       JwtService / AuthService / JwtAuthGuard(APP_GUARD) / InMemoryPopReplayStore，仓储用
 *       内存假实现；监听 127.0.0.1 随机端口，用全局 fetch 发起真实 HTTP 请求，Ed25519 密钥
 *       与签名均来自 node:crypto。
 *
 * 覆盖：默认放行；REQUIRE_POP=true 正/负例（缺失/部分/坏签名/错误 nonce 格式/异钥 409）；
 *       REQUIRE_POP_AUDIT 观察计数（按 scope、不拒、AUDIT 未设不增、REQUIRE_POP=true 不计）；
 *       会话 nonce 一次性（同三元组重放 401）；请求级 X-PoP（缺失/畸形/坏签名/未知公钥/
 *       重放/并发重放/旧 token 不强制/查询串不进签名）。
 * 注意：本脚本只验证服务端契约，不代表任何客户端已接入 PoP。
 */
import "reflect-metadata";
import { Controller, Get, Module, type INestApplication } from "@nestjs/common";
import { APP_GUARD, NestFactory } from "@nestjs/core";
import { JwtModule, JwtService } from "@nestjs/jwt";
import { getRepositoryToken } from "@nestjs/typeorm";
import { generateKeyPairSync, randomBytes, sign } from "node:crypto";
import type { AddressInfo } from "node:net";
import { AuthController } from "../src/auth/auth.controller";
import { AuthService } from "../src/auth/auth.service";
import { publicKeyFingerprint } from "../src/auth/device-pop";
import { JwtAuthGuard } from "../src/auth/jwt-auth.guard";
import { InMemoryPopReplayStore, POP_REPLAY_STORE } from "../src/auth/pop-replay.store";
import { DevicePubKeyEntity, RefreshTokenEntity, UserEntity } from "../src/database/entities";

type AnyRecord = Record<string, any>;

// ---------------- 内存假仓储（仅实现 AuthService / JwtAuthGuard 用到的仓储方法）----------------

class FakeUserRepo {
  rows: AnyRecord[] = [];
  private seq = 0;
  async findOne(opts: { where: AnyRecord }): Promise<AnyRecord | null> {
    return this.rows.find((r) => Object.entries(opts.where).every(([k, v]) => r[k] === v)) ?? null;
  }
  create(v: AnyRecord): AnyRecord {
    return { ...v };
  }
  async save(v: AnyRecord): Promise<AnyRecord> {
    if (!v.id) {
      v.id = "user-" + ++this.seq;
      this.rows.push(v);
      return v;
    }
    const i = this.rows.findIndex((r) => r.id === v.id);
    if (i >= 0) this.rows[i] = v;
    else this.rows.push(v);
    return v;
  }
}

class FakeDevicePubKeyRepo {
  rows: AnyRecord[] = [];
  private seq = 0;
  async findOne(opts: { where: AnyRecord }): Promise<AnyRecord | null> {
    return this.rows.find((r) => Object.entries(opts.where).every(([k, v]) => r[k] === v)) ?? null;
  }
  create(v: AnyRecord): AnyRecord {
    return { ...v };
  }
  async save(v: AnyRecord): Promise<AnyRecord> {
    if (!v.id) v.id = "dpk-" + ++this.seq;
    const i = this.rows.findIndex((r) => r.appUserId === v.appUserId);
    if (i >= 0) this.rows[i] = { ...v };
    else this.rows.push({ ...v });
    return v;
  }
}

class FakeRefreshTokenRepo {
  async findOne(): Promise<null> {
    return null;
  }
  create(v: AnyRecord): AnyRecord {
    return { ...v };
  }
  async save(v: AnyRecord): Promise<AnyRecord> {
    return v;
  }
  async update(): Promise<{ affected: number }> {
    return { affected: 0 };
  }
}

// ---------------- 测试装配 ----------------

const JWT_SECRET = "pop-e2e-test-secret";
const userRepo = new FakeUserRepo();
const deviceRepo = new FakeDevicePubKeyRepo();
const refreshRepo = new FakeRefreshTokenRepo();
const replayStore = new InMemoryPopReplayStore();

/** 无 @Public 的简单受保护端点：只有通过 JWT + 请求级 X-PoP 守卫才会返回 { ok: true }。 */
@Controller("pop-ping")
class PopPingController {
  @Get()
  ping(): { ok: true } {
    return { ok: true };
  }
}

@Module({
  imports: [
    JwtModule.register({
      secret: JWT_SECRET,
      signOptions: { expiresIn: "15m" },
    }),
  ],
  controllers: [AuthController, PopPingController],
  providers: [
    AuthService,
    JwtAuthGuard,
    { provide: APP_GUARD, useClass: JwtAuthGuard },
    { provide: getRepositoryToken(UserEntity), useValue: userRepo },
    { provide: getRepositoryToken(RefreshTokenEntity), useValue: refreshRepo },
    { provide: getRepositoryToken(DevicePubKeyEntity), useValue: deviceRepo },
    { provide: POP_REPLAY_STORE, useValue: replayStore },
  ],
})
class PopE2eModule {}

// ---------------- 断言与 Ed25519 工具 ----------------

const checks: Record<string, boolean> = {};
const failures: string[] = [];
function check(name: string, ok: boolean, detail?: unknown): void {
  checks[name] = ok;
  if (!ok) {
    failures.push(detail === undefined ? name : name + ": " + JSON.stringify(detail));
  }
}

const SPKI_PREFIX = Buffer.from("302a300506032b6570032100", "hex");
interface TestKeyPair {
  pubB64: string;
  sign: (data: string) => string;
}
/** 生成一对 Ed25519 密钥；公钥导出为裸 32 字节 standard base64（客户端实际形态）。 */
function newKeyPair(): TestKeyPair {
  const { publicKey, privateKey } = generateKeyPairSync("ed25519");
  const spki = publicKey.export({ format: "der", type: "spki" }) as Buffer;
  const raw = spki.subarray(spki.length - 32);
  if (!Buffer.concat([SPKI_PREFIX, raw]).equals(spki)) {
    throw new Error("SPKI prefix assumption broken");
  }
  return {
    pubB64: raw.toString("base64"),
    sign: (data: string) => sign(null, Buffer.from(data, "utf8"), privateKey).toString("base64"),
  };
}

/** 16 字节随机 base64url（22 字符），满足 nonce 格式 [A-Za-z0-9_-]{8,128}。 */
function randomNonce(): string {
  return randomBytes(16).toString("base64url");
}

/** 会话 PoP 三元组：签 UTF-8 字符串 `${appUserId}|${nonce}`。 */
function sessionTriplet(key: TestKeyPair, appUserId: string, nonce = randomNonce()) {
  return {
    devicePubKey: key.pubB64,
    popNonce: nonce,
    popSignature: key.sign(appUserId + "|" + nonce),
  };
}

/** 请求级 X-PoP 头：`<nonce>.<signatureBase64>`，签 `${METHOD}|${pathname}|${nonce}`。 */
function xpop(key: TestKeyPair, method: string, path: string, nonce = randomNonce()): string {
  return nonce + "." + key.sign(method.toUpperCase() + "|" + path + "|" + nonce);
}

function decodeJwt(token: string): AnyRecord {
  const part = token.split(".")[1] ?? "";
  return JSON.parse(Buffer.from(part, "base64url").toString("utf8")) as AnyRecord;
}

const ENV_KEYS = ["REQUIRE_POP", "REQUIRE_POP_AUDIT"] as const;
type EnvKey = (typeof ENV_KEYS)[number];
const savedEnv: Partial<Record<EnvKey, string | undefined>> = {};
for (const k of ENV_KEYS) savedEnv[k] = process.env[k];
function setEnv(key: EnvKey, value: string | undefined): void {
  if (value === undefined) delete process.env[key];
  else process.env[key] = value;
}
function restoreEnv(): void {
  for (const k of ENV_KEYS) {
    if (savedEnv[k] === undefined) delete process.env[k];
    else process.env[k] = savedEnv[k];
  }
}

async function main(): Promise<void> {
  // 不受外部 shell 残留 env 影响：测试内显式切换/恢复。
  setEnv("REQUIRE_POP", undefined);
  setEnv("REQUIRE_POP_AUDIT", undefined);

  let app: INestApplication | undefined;
  let finalSnapshot: unknown = null;
  try {
    app = await NestFactory.create(PopE2eModule, { logger: ["error"] });
    const auth = app.get(AuthService);
    const jwt = app.get(JwtService);
    app.setGlobalPrefix("api/v1");
    await app.listen(0, "127.0.0.1");
    const addr = app.getHttpServer().address() as AddressInfo;
    const base = "http://127.0.0.1:" + addr.port;

    const post = async (path: string, body: AnyRecord) => {
      const res = await fetch(base + path, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify(body),
      });
      const text = await res.text();
      let json: AnyRecord;
      try {
        json = JSON.parse(text) as AnyRecord;
      } catch {
        json = { raw: text };
      }
      return { status: res.status, body: json };
    };

    const ping = async (token: string, popHeader?: string, suffix = "") => {
      const headers: Record<string, string> = { authorization: "Bearer " + token };
      if (popHeader !== undefined) headers["x-pop"] = popHeader;
      const res = await fetch(base + "/api/v1/pop-ping" + suffix, { headers });
      const text = await res.text();
      let json: AnyRecord;
      try {
        json = JSON.parse(text) as AnyRecord;
      } catch {
        json = { raw: text };
      }
      return { status: res.status, body: json };
    };

    // ===== 1) 默认未设 REQUIRE_POP / REQUIRE_POP_AUDIT：不带三元组仍 200，JWT 无 popKeyHash =====
    const uid1 = "pop-e2e-default-0001";
    const r1 = await post("/api/v1/auth/parse-session", {
      appUserId: uid1,
      deviceId: "dev-default",
    });
    const jwt1 = typeof r1.body.accessToken === "string" ? decodeJwt(r1.body.accessToken) : {};
    const oldToken = r1.body.accessToken as string;
    check("default_no_triplet_returns_200", r1.status === 200, r1);
    check(
      "default_response_contract",
      r1.body.tokenType === "Bearer" &&
        r1.body.scope === "parse_session" &&
        r1.body.appUserId === uid1 &&
        typeof r1.body.expiresIn === "string" &&
        typeof r1.body.nonce === "string",
      r1.body,
    );
    check("default_jwt_has_no_popKeyHash", !("popKeyHash" in jwt1), jwt1);
    check("default_require_pop_not_true", process.env.REQUIRE_POP !== "true");
    check("default_no_pubkey_registered", deviceRepo.rows.length === 0, deviceRepo.rows);

    // ===== 2) REQUIRE_POP=true + 正确三元组：200，JWT 含 popKeyHash；四端点/scope 均可用 =====
    setEnv("REQUIRE_POP", "true");
    setEnv("REQUIRE_POP_AUDIT", undefined);
    const alice = newKeyPair();
    const expectedHash = publicKeyFingerprint(alice.pubB64);
    const uid2 = "pop-e2e-valid-0002";
    const nonce2 = randomNonce();
    const r2 = await post("/api/v1/auth/parse-session", {
      appUserId: uid2,
      deviceId: "dev-valid",
      ...sessionTriplet(alice, uid2, nonce2),
    });
    const jwt2 = typeof r2.body.accessToken === "string" ? decodeJwt(r2.body.accessToken) : {};
    const aliceToken = r2.body.accessToken as string;
    check("require_pop_valid_triplet_200", r2.status === 200, r2);
    check(
      "require_pop_response_fields",
      r2.body.scope === "parse_session" &&
        r2.body.appUserId === uid2 &&
        r2.body.tokenType === "Bearer" &&
        r2.body.expiresIn === "30m",
      r2.body,
    );
    check(
      "require_pop_response_nonce_is_new_22_chars",
      typeof r2.body.nonce === "string" &&
        /^[A-Za-z0-9_-]{22}$/.test(r2.body.nonce) &&
        r2.body.nonce !== nonce2,
      r2.body.nonce,
    );
    check(
      "require_pop_jwt_contains_popKeyHash",
      jwt2.popKeyHash === expectedHash && /^[0-9a-f]{32}$/.test(String(jwt2.popKeyHash)),
      jwt2,
    );
    check(
      "require_pop_jwt_scope_and_appUserId",
      jwt2.scope === "parse_session" && jwt2.appUserId === uid2,
      jwt2,
    );
    check(
      "require_pop_registers_device_pubkey",
      deviceRepo.rows.some(
        (r) =>
          r.appUserId === uid2 && r.pubKeyHash === expectedHash && r.publicKey === alice.pubB64,
      ),
      deviceRepo.rows,
    );

    const otherEndpoints = [
      { path: "/api/v1/auth/sync-session", scope: "sync_ciphertext", ttl: "15m" },
      { path: "/api/v1/auth/push-session", scope: "push_register", ttl: "15m" },
      { path: "/api/v1/auth/community-session", scope: "community", ttl: "30m" },
    ];
    for (const ep of otherEndpoints) {
      const key = newKeyPair();
      const uid = "pop-e2e-scope-" + ep.scope;
      const r = await post(ep.path, { appUserId: uid, ...sessionTriplet(key, uid) });
      const payload = typeof r.body.accessToken === "string" ? decodeJwt(r.body.accessToken) : {};
      check(
        "scope_" + ep.scope + "_valid_triplet_200",
        r.status === 200 &&
          r.body.scope === ep.scope &&
          r.body.expiresIn === ep.ttl &&
          payload.popKeyHash === publicKeyFingerprint(key.pubB64),
        { status: r.status, body: r.body },
      );
    }

    // ===== 3) REQUIRE_POP=true 负例 =====
    const snap3 = auth.getPopAuditSnapshot();
    const r3a = await post("/api/v1/auth/parse-session", {
      appUserId: "pop-e2e-missing-0003",
      deviceId: "dev-missing",
    });
    const snap3a = auth.getPopAuditSnapshot();
    check("require_pop_missing_triplet_401", r3a.status === 401, r3a);
    check(
      "require_pop_missing_not_counted_wouldReject",
      snap3a.wouldReject.parse_session === snap3.wouldReject.parse_session,
      snap3a.wouldReject,
    );

    // 只带 devicePubKey + popNonce（缺 popSignature）→ 畸形证明 401
    const r3b = await post("/api/v1/auth/parse-session", {
      appUserId: "pop-e2e-partial-0004",
      devicePubKey: alice.pubB64,
      popNonce: randomNonce(),
    });
    const snap3b = auth.getPopAuditSnapshot();
    check("require_pop_partial_triplet_401", r3b.status === 401, r3b);
    check(
      "partial_triplet_counted_invalidProof",
      snap3b.invalidProof.parse_session === snap3.invalidProof.parse_session + 1,
      snap3b.invalidProof,
    );
    check(
      "partial_triplet_not_counted_wouldReject",
      snap3b.wouldReject.parse_session === snap3.wouldReject.parse_session,
      snap3b.wouldReject,
    );

    // 空串字段也算「出现」→ 畸形证明 401（不能被当作「未携带」绕过）
    const r3b2 = await post("/api/v1/auth/parse-session", {
      appUserId: "pop-e2e-empty-0005",
      devicePubKey: "",
    });
    const snap3b2 = auth.getPopAuditSnapshot();
    check("empty_string_triplet_field_is_malformed_401", r3b2.status === 401, r3b2);
    check(
      "empty_string_partial_counted_invalidProof",
      snap3b2.invalidProof.parse_session === snap3.invalidProof.parse_session + 2,
      snap3b2.invalidProof,
    );

    // 三元组齐全但签名错误 → 401，计入 invalidSignature；且不得消费 nonce
    const uid6 = "pop-e2e-badsig-0006";
    const nonce6 = randomNonce();
    const r3c = await post("/api/v1/auth/parse-session", {
      appUserId: uid6,
      devicePubKey: alice.pubB64,
      popNonce: nonce6,
      popSignature: alice.sign(uid6 + "|" + nonce6 + "tampered"),
    });
    const snap3c = auth.getPopAuditSnapshot();
    check("bad_signature_401", r3c.status === 401, r3c);
    check(
      "bad_signature_counted_invalidSignature",
      snap3c.invalidSignature.parse_session === snap3.invalidSignature.parse_session + 1,
      snap3c.invalidSignature,
    );
    const r3c2 = await post("/api/v1/auth/parse-session", {
      appUserId: uid6,
      ...sessionTriplet(alice, uid6, nonce6),
    });
    check("bad_signature_did_not_consume_session_nonce", r3c2.status === 200, r3c2);

    // popNonce 格式错误（过短）→ 401，计入 invalidProof
    const uid7 = "pop-e2e-badnonce-0007";
    const r3d = await post("/api/v1/auth/parse-session", {
      appUserId: uid7,
      devicePubKey: alice.pubB64,
      popNonce: "short",
      popSignature: alice.sign(uid7 + "|short"),
    });
    const snap3d = auth.getPopAuditSnapshot();
    check("invalid_nonce_format_401", r3d.status === 401, r3d);
    check(
      "invalid_nonce_counted_invalidProof",
      snap3d.invalidProof.parse_session === snap3.invalidProof.parse_session + 3,
      snap3d.invalidProof,
    );

    // ===== 4) 同一 appUserId 已登记 alice 后，换 bob 新钥 + 合法自签 → 409 并计 keyConflict =====
    const bob = newKeyPair();
    const snap4 = auth.getPopAuditSnapshot();
    const bobTriplet = sessionTriplet(bob, uid2);
    const r4 = await post("/api/v1/auth/parse-session", {
      appUserId: uid2,
      ...bobTriplet,
    });
    const snap4a = auth.getPopAuditSnapshot();
    check(
      "different_key_same_appUserId_409",
      r4.status === 409 && JSON.stringify(r4.body).includes("already registered"),
      r4,
    );
    check(
      "conflict_counted_keyConflict",
      snap4a.keyConflict.parse_session === snap4.keyConflict.parse_session + 1,
      snap4a.keyConflict,
    );
    check(
      "conflict_did_not_increment_sessionReplay",
      snap4a.sessionReplay.parse_session === snap4.sessionReplay.parse_session,
      snap4a.sessionReplay,
    );
    // 异钥冲突先于 nonce 消费：同一异钥三元组重试仍须 409（旧次序下会变 401 sessionReplay）。
    const r4retry = await post("/api/v1/auth/parse-session", {
      appUserId: uid2,
      ...bobTriplet,
    });
    const snap4b = auth.getPopAuditSnapshot();
    check(
      "conflict_retry_same_triplet_still_409",
      r4retry.status === 409 && JSON.stringify(r4retry.body).includes("already registered"),
      r4retry,
    );
    check(
      "conflict_retry_counted_keyConflict_again",
      snap4b.keyConflict.parse_session === snap4a.keyConflict.parse_session + 1,
      snap4b.keyConflict,
    );
    check(
      "conflict_retry_did_not_count_sessionReplay",
      snap4b.sessionReplay.parse_session === snap4.sessionReplay.parse_session,
      snap4b.sessionReplay,
    );
    const storedAlice = deviceRepo.rows.find((r) => r.appUserId === uid2);
    check(
      "conflict_keeps_original_pubkey",
      storedAlice?.pubKeyHash === expectedHash && storedAlice?.publicKey === alice.pubB64,
      storedAlice,
    );
    // 冲突未消费该 nonce：原公钥可用同一 popNonce 正常签发（key 按 appUserId+nonce 隔离，与公钥无关）。
    const r4original = await post("/api/v1/auth/parse-session", {
      appUserId: uid2,
      devicePubKey: alice.pubB64,
      popNonce: bobTriplet.popNonce,
      popSignature: alice.sign(uid2 + "|" + bobTriplet.popNonce),
    });
    check(
      "conflict_did_not_consume_nonce_original_key_can_use_it_200",
      r4original.status === 200,
      r4original,
    );
    const r4b = await post("/api/v1/auth/parse-session", {
      appUserId: uid2,
      ...sessionTriplet(alice, uid2),
    });
    check("same_key_new_nonce_allowed_200", r4b.status === 200, r4b);

    // ===== 5) 观察模式（AUDIT）：只计数不拒；默认/未设不增 =====
    setEnv("REQUIRE_POP", undefined);
    setEnv("REQUIRE_POP_AUDIT", undefined);
    const snap5a = auth.getPopAuditSnapshot();
    const r5a = await post("/api/v1/auth/parse-session", {
      appUserId: "pop-e2e-audit-off-0008",
    });
    const snap5a2 = auth.getPopAuditSnapshot();
    check("audit_unset_no_triplet_200", r5a.status === 200, r5a);
    check(
      "audit_unset_does_not_increment_wouldReject",
      snap5a2.wouldReject.parse_session === snap5a.wouldReject.parse_session,
      snap5a2.wouldReject,
    );
    const jwt5a = typeof r5a.body.accessToken === "string" ? decodeJwt(r5a.body.accessToken) : {};
    check("audit_unset_jwt_no_popKeyHash", !("popKeyHash" in jwt5a), jwt5a);

    setEnv("REQUIRE_POP_AUDIT", "true");
    const snap5b = auth.getPopAuditSnapshot();
    const r5b = await post("/api/v1/auth/parse-session", {
      appUserId: "pop-e2e-audit-on-0009",
      deviceId: "dev-audit",
    });
    const snap5b2 = auth.getPopAuditSnapshot();
    check("audit_on_missing_triplet_still_200", r5b.status === 200, r5b);
    check(
      "audit_on_wouldReject_parse_session_plus_one",
      snap5b2.wouldReject.parse_session === snap5b.wouldReject.parse_session + 1,
      snap5b2.wouldReject,
    );
    const jwt5b = typeof r5b.body.accessToken === "string" ? decodeJwt(r5b.body.accessToken) : {};
    check("audit_on_still_issues_without_popKeyHash", !("popKeyHash" in jwt5b), jwt5b);
    const auditToken = r5b.body.accessToken as string;

    const snap5c = auth.getPopAuditSnapshot();
    const r5c = await post("/api/v1/auth/sync-session", {
      appUserId: "pop-e2e-audit-sync-0010",
    });
    const snap5c2 = auth.getPopAuditSnapshot();
    check("audit_on_sync_session_200", r5c.status === 200, r5c);
    check(
      "audit_on_wouldReject_counted_per_scope",
      snap5c2.wouldReject.sync_ciphertext === snap5c.wouldReject.sync_ciphertext + 1 &&
        snap5c2.wouldReject.parse_session === snap5c.wouldReject.parse_session,
      snap5c2.wouldReject,
    );

    // AUDIT=true + REQUIRE_POP=true：缺失 401，不计 wouldReject
    setEnv("REQUIRE_POP", "true");
    const snap5d = auth.getPopAuditSnapshot();
    const r5d = await post("/api/v1/auth/parse-session", {
      appUserId: "pop-e2e-audit-reqpop-0011",
    });
    const snap5d2 = auth.getPopAuditSnapshot();
    check("require_pop_true_missing_401_even_with_audit", r5d.status === 401, r5d);
    check(
      "require_pop_true_missing_not_counted_wouldReject",
      snap5d2.wouldReject.parse_session === snap5d.wouldReject.parse_session,
      snap5d2.wouldReject,
    );

    // AUDIT=true（REQUIRE_POP 未开）时部分三元组仍 401，只计 invalidProof 不计 wouldReject
    setEnv("REQUIRE_POP", undefined);
    const snap5e = auth.getPopAuditSnapshot();
    const r5e = await post("/api/v1/auth/parse-session", {
      appUserId: "pop-e2e-audit-partial-0012",
      devicePubKey: alice.pubB64,
      popNonce: randomNonce(),
    });
    const snap5e2 = auth.getPopAuditSnapshot();
    check("audit_on_partial_triplet_still_401", r5e.status === 401, r5e);
    check(
      "audit_on_partial_counted_invalidProof_not_wouldReject",
      snap5e2.invalidProof.parse_session === snap5e.invalidProof.parse_session + 1 &&
        snap5e2.wouldReject.parse_session === snap5e.wouldReject.parse_session,
      { invalidProof: snap5e2.invalidProof, wouldReject: snap5e2.wouldReject },
    );

    // ===== 6) 会话 nonce 一次性：同一三元组第一次 200，第二次 401（同 scope / 跨 scope） =====
    setEnv("REQUIRE_POP", "true");
    setEnv("REQUIRE_POP_AUDIT", undefined);
    const carol = newKeyPair();
    const uid13 = "pop-e2e-replay-0013";
    const replayBody = {
      appUserId: uid13,
      deviceId: "dev-replay",
      ...sessionTriplet(carol, uid13),
    };
    const snap6 = auth.getPopAuditSnapshot();
    const r6a = await post("/api/v1/auth/parse-session", replayBody);
    const r6b = await post("/api/v1/auth/parse-session", replayBody);
    const snap6a = auth.getPopAuditSnapshot();
    check("session_nonce_first_use_200", r6a.status === 200, r6a);
    check("session_nonce_replay_same_triplet_401", r6b.status === 401, r6b);
    check(
      "session_nonce_replay_counted",
      snap6a.sessionReplay.parse_session === snap6.sessionReplay.parse_session + 1,
      snap6a.sessionReplay,
    );
    const r6c = await post("/api/v1/auth/sync-session", replayBody);
    const snap6b = auth.getPopAuditSnapshot();
    check("session_nonce_replay_across_scope_401", r6c.status === 401, r6c);
    check(
      "session_nonce_replay_across_scope_counted",
      snap6b.sessionReplay.sync_ciphertext === snap6.sessionReplay.sync_ciphertext + 1,
      snap6b.sessionReplay,
    );

    // ===== 7) 请求级 X-PoP 守卫（用场景 2 的含 popKeyHash token） =====
    const jwtAlice = decodeJwt(aliceToken);
    check("request_token_has_popKeyHash", jwtAlice.popKeyHash === expectedHash, jwtAlice);

    const snap7a = auth.getPopAuditSnapshot();
    const r7a = await ping(aliceToken);
    const snap7a2 = auth.getPopAuditSnapshot();
    check("request_missing_xpop_401", r7a.status === 401, r7a);
    check(
      "request_missing_xpop_counted",
      snap7a2.requestPopRejected.missing === snap7a.requestPopRejected.missing + 1,
      snap7a2.requestPopRejected,
    );

    // 有效 X-PoP → 200 { ok: true }
    const h1 = xpop(alice, "GET", "/api/v1/pop-ping");
    const r7b = await ping(aliceToken, h1);
    const snap7b = auth.getPopAuditSnapshot();
    check("request_valid_xpop_200", r7b.status === 200 && r7b.body.ok === true, r7b);

    // 同一 X-PoP 头第二次 → 401 replay
    const r7c = await ping(aliceToken, h1);
    const snap7c = auth.getPopAuditSnapshot();
    check("request_replay_same_xpop_401", r7c.status === 401, r7c);
    check(
      "request_replay_counted",
      snap7c.requestPopRejected.replay === snap7b.requestPopRejected.replay + 1,
      snap7c.requestPopRejected,
    );

    // 换新 nonce 重新签 → 200
    const h2 = xpop(alice, "GET", "/api/v1/pop-ping");
    const r7d = await ping(aliceToken, h2);
    check("request_new_nonce_200", r7d.status === 200 && r7d.body.ok === true, r7d);

    // 坏签名 → 401 invalid；验签失败绝不消费 nonce（同 nonce 换正确签名可 200）
    const snap7e = auth.getPopAuditSnapshot();
    const nonceBadSig = randomNonce();
    const badHeader = nonceBadSig + "." + bob.sign("GET|/api/v1/pop-ping|" + nonceBadSig);
    const r7e = await ping(aliceToken, badHeader);
    const snap7e2 = auth.getPopAuditSnapshot();
    check("request_bad_signature_401", r7e.status === 401, r7e);
    check(
      "request_bad_signature_counted_invalid",
      snap7e2.requestPopRejected.invalid === snap7e.requestPopRejected.invalid + 1,
      snap7e2.requestPopRejected,
    );
    const goodHeaderSameNonce =
      nonceBadSig + "." + alice.sign("GET|/api/v1/pop-ping|" + nonceBadSig);
    const r7f = await ping(aliceToken, goodHeaderSameNonce);
    check("request_bad_signature_did_not_consume_nonce", r7f.status === 200, r7f);

    // 畸形头（无分隔点）→ 401 invalid
    const snap7g = auth.getPopAuditSnapshot();
    const r7g = await ping(aliceToken, "malformed-header-without-dot");
    const snap7g2 = auth.getPopAuditSnapshot();
    check("request_malformed_xpop_401", r7g.status === 401, r7g);
    check(
      "request_malformed_counted_invalid",
      snap7g2.requestPopRejected.invalid === snap7g.requestPopRejected.invalid + 1,
      snap7g2.requestPopRejected,
    );

    // 非法 nonce 格式（过短）即使签名正确也 401
    const shortHeader = "short." + alice.sign("GET|/api/v1/pop-ping|short");
    const r7h = await ping(aliceToken, shortHeader);
    check("request_invalid_nonce_format_401", r7h.status === 401, r7h);

    // 签了错误 path 的 X-PoP → 401
    const wrongPathNonce = randomNonce();
    const wrongPathHeader =
      wrongPathNonce + "." + alice.sign("GET|/api/v1/other|" + wrongPathNonce);
    const r7i = await ping(aliceToken, wrongPathHeader);
    check("request_wrong_path_signature_401", r7i.status === 401, r7i);

    // popKeyHash 在 device_pubkeys 查不到 → 401 unknownKey
    const ghostToken = jwt.sign(
      {
        userId: "ghost-user",
        scope: "parse_session",
        appUserId: "pop-e2e-ghost-0099",
        popKeyHash: "0".repeat(32),
      },
      { expiresIn: "5m" },
    );
    const snap7j = auth.getPopAuditSnapshot();
    const ghostNonce = randomNonce();
    const ghostHeader = ghostNonce + "." + alice.sign("GET|/api/v1/pop-ping|" + ghostNonce);
    const r7j = await ping(ghostToken, ghostHeader);
    const snap7j2 = auth.getPopAuditSnapshot();
    check("request_unknown_popKeyHash_401", r7j.status === 401, r7j);
    check(
      "request_unknown_key_counted",
      snap7j2.requestPopRejected.unknownKey === snap7j.requestPopRejected.unknownKey + 1,
      snap7j2.requestPopRejected,
    );

    // 旧 token（无 popKeyHash）不带 X-PoP 照常 200，不计数（默认签发的 oldToken + AUDIT 签发的 auditToken）
    const snap7k = auth.getPopAuditSnapshot();
    const r7k = await ping(oldToken);
    const r7k2 = await ping(auditToken);
    const snap7k2 = auth.getPopAuditSnapshot();
    check(
      "old_token_without_popKeyHash_not_forced_200",
      r7k.status === 200 && r7k.body.ok === true,
      r7k,
    );
    check(
      "audit_token_without_popKeyHash_not_forced_200",
      r7k2.status === 200 && r7k2.body.ok === true,
      r7k2,
    );
    check(
      "old_token_request_not_counted",
      JSON.stringify(snap7k2.requestPopRejected) === JSON.stringify(snap7k.requestPopRejected),
      snap7k2.requestPopRejected,
    );

    // 查询串不参与签名：签名 pathname /api/v1/pop-ping，实际请求带 ?probe=1 仍 200
    const hQuery = xpop(alice, "GET", "/api/v1/pop-ping");
    const r7l = await ping(aliceToken, hQuery, "?probe=1");
    check(
      "request_pathname_excludes_query_string",
      r7l.status === 200 && r7l.body.ok === true,
      r7l,
    );

    // 并发重放同一 X-PoP：原子消费保证仅一个 200，另一个 401，并只计一次 replay
    const snap7m = auth.getPopAuditSnapshot();
    const hConc = xpop(alice, "GET", "/api/v1/pop-ping");
    const [rc1, rc2] = await Promise.all([ping(aliceToken, hConc), ping(aliceToken, hConc)]);
    const statuses = [rc1.status, rc2.status].sort((a, b) => a - b);
    const snap7m2 = auth.getPopAuditSnapshot();
    check("concurrent_same_xpop_only_one_200", statuses[0] === 200 && statuses[1] === 401, {
      first: rc1.status,
      second: rc2.status,
    });
    check(
      "concurrent_replay_counted_once",
      snap7m2.requestPopRejected.replay === snap7m.requestPopRejected.replay + 1,
      snap7m2.requestPopRejected,
    );

    // ===== 8) 默认 env（REQUIRE_POP / AUDIT 均未设）下部分三元组仍 401，只计 invalidProof，不计 wouldReject =====
    setEnv("REQUIRE_POP", undefined);
    setEnv("REQUIRE_POP_AUDIT", undefined);
    const snap8 = auth.getPopAuditSnapshot();
    const r8 = await post("/api/v1/auth/parse-session", {
      appUserId: "pop-e2e-default-partial-0014",
      devicePubKey: alice.pubB64,
    });
    const snap8b = auth.getPopAuditSnapshot();
    check("default_env_partial_triplet_401", r8.status === 401, r8);
    check(
      "default_env_partial_counted_invalidProof_not_wouldReject",
      snap8b.invalidProof.parse_session === snap8.invalidProof.parse_session + 1 &&
        snap8b.wouldReject.parse_session === snap8.wouldReject.parse_session,
      { invalidProof: snap8b.invalidProof, wouldReject: snap8b.wouldReject },
    );

    finalSnapshot = auth.getPopAuditSnapshot();
  } finally {
    if (app) await app.close();
    replayStore.onModuleDestroy();
    restoreEnv();
  }

  const passed = Object.values(checks).filter(Boolean).length;
  console.log(
    JSON.stringify(
      {
        ok: failures.length === 0,
        checksPassed: passed,
        checksTotal: Object.keys(checks).length,
        checks,
        finalPopAuditSnapshot: finalSnapshot,
        failures,
      },
      null,
      2,
    ),
  );
  if (failures.length > 0) process.exitCode = 1;
}

void main().catch((err: unknown) => {
  console.error(err);
  process.exitCode = 1;
});
