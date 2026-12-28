import {
  BadRequestException,
  ConflictException,
  Inject,
  Injectable,
  Logger,
  ServiceUnavailableException,
  UnauthorizedException,
} from "@nestjs/common";
import { JwtService } from "@nestjs/jwt";
import { InjectRepository } from "@nestjs/typeorm";
import { createHash, randomBytes, timingSafeEqual } from "node:crypto";
import { Repository } from "typeorm";
import { DevicePubKeyEntity, RefreshTokenEntity, UserEntity } from "../database/entities";
import { newNonce, publicKeyFingerprint, sessionSignPayload, verifyEd25519 } from "./device-pop";
import {
  createPopAuditSnapshot,
  type PopAuditCounter,
  type PopAuditSnapshot,
  type PopScope,
  type RequestPopRejectionKind,
} from "./pop-audit";
import { classifyPopTriplet, isValidPopNonce } from "./pop-proof";
import {
  POP_REPLAY_STORE,
  POP_SESSION_NONCE_TTL_MS,
  type PopReplayStore,
} from "./pop-replay.store";
import type { JwtUser } from "./types";

/** 开发环境固定验证码；生产应接短信服务商。 */
const DEV_SMS_CODE = process.env.DEV_SMS_CODE ?? "123456";
/** H2：开发短信登录须显式开启（ENABLE_DEV_SMS_LOGIN=true），非 production 也默认关闭，
 *  避免 demo/staging 误暴露 123456 后门。production 由 env-guard 强制禁用。 */
const DEV_SMS_LOGIN_ENABLED = process.env.ENABLE_DEV_SMS_LOGIN === "true";
const IS_PROD = (process.env.NODE_ENV ?? "development").toLowerCase() === "production";
const ACCESS_TTL = process.env.JWT_ACCESS_TTL ?? "15m";
const REFRESH_TTL_DAYS = Number(process.env.JWT_REFRESH_TTL_DAYS ?? 30);

const logger = new Logger("AuthService");

export interface TokenPair {
  accessToken: string;
  refreshToken: string;
  expiresIn: string;
  tokenType: "Bearer";
  user: { id: string; phone: string | null; status: string };
}

/** 短会话签发入参；H3 持有证明三元组可选（REQUIRE_POP=true 时必填）。 */
export interface SessionIssueInput {
  appUserId: string;
  deviceId?: string;
  devicePubKey?: string;
  popNonce?: string;
  popSignature?: string;
}

export interface SessionIssueResult {
  accessToken: string;
  expiresIn: string;
  tokenType: "Bearer";
  scope: string;
  appUserId: string;
  nonce: string;
}

@Injectable()
export class AuthService {
  /** S5-1f：进程内 PoP 观察/拒绝计数（按 scope 分维度，单实例语义）。 */
  private readonly popAudit: PopAuditSnapshot = createPopAuditSnapshot();

  constructor(
    private readonly jwt: JwtService,
    @InjectRepository(UserEntity)
    private readonly users: Repository<UserEntity>,
    @InjectRepository(RefreshTokenEntity)
    private readonly refreshTokens: Repository<RefreshTokenEntity>,
    @InjectRepository(DevicePubKeyEntity)
    private readonly devicePubKeys: Repository<DevicePubKeyEntity>,
    @Inject(POP_REPLAY_STORE)
    private readonly popReplayStore: PopReplayStore,
  ) {}

  async loginWithPhone(input: {
    phone: string;
    code: string;
    deviceId?: string;
  }): Promise<TokenPair> {
    if (!input.phone || !/^\d{6,20}$/.test(input.phone)) {
      throw new BadRequestException("invalid phone");
    }
    // H2：生产始终禁用开发固定码短信登录；非生产须显式 ENABLE_DEV_SMS_LOGIN=true。
    if (IS_PROD) {
      throw new UnauthorizedException("sms login disabled in production");
    }
    if (!DEV_SMS_LOGIN_ENABLED) {
      throw new UnauthorizedException(
        "sms login disabled: set ENABLE_DEV_SMS_LOGIN=true for local/dev testing",
      );
    }
    // timing-safe 比对，避免验证码时序侧信道。
    const codeBuf = Buffer.from(input.code ?? "", "utf8");
    const expBuf = Buffer.from(DEV_SMS_CODE, "utf8");
    const codeMatches = codeBuf.length === expBuf.length && timingSafeEqual(codeBuf, expBuf);
    if (!codeMatches) {
      throw new UnauthorizedException("invalid sms code");
    }

    let user = await this.users.findOne({ where: { phone: input.phone } });
    if (!user) {
      user = await this.users.save(this.users.create({ phone: input.phone, status: "active" }));
    } else if (user.status !== "active") {
      throw new UnauthorizedException("user disabled");
    }

    return this.issueTokens(user, input.deviceId);
  }

  async refresh(refreshToken: string, deviceId?: string): Promise<TokenPair> {
    const tokenHash = this.hash(refreshToken);
    const row = await this.refreshTokens.findOne({ where: { tokenHash } });
    if (!row || row.revokedAt || row.expiresAt.getTime() < Date.now()) {
      throw new UnauthorizedException("invalid refresh token");
    }
    // 轮转：吊销旧 token
    row.revokedAt = new Date();
    await this.refreshTokens.save(row);

    const user = await this.users.findOne({ where: { id: row.userId } });
    if (!user || user.status !== "active") {
      throw new UnauthorizedException("user not active");
    }
    return this.issueTokens(user, deviceId ?? row.deviceId ?? undefined);
  }

  async logout(refreshToken: string): Promise<{ ok: true }> {
    const tokenHash = this.hash(refreshToken);
    await this.refreshTokens.update(
      { tokenHash, revokedAt: null as never },
      { revokedAt: new Date() },
    );
    return { ok: true };
  }

  async me(userId: string) {
    const user = await this.users.findOne({ where: { id: userId } });
    if (!user) throw new UnauthorizedException();
    return {
      id: user.id,
      phone: user.phone,
      status: user.status,
      createdAt: user.createdAt,
    };
  }

  private async issueTokens(user: UserEntity, deviceId?: string): Promise<TokenPair> {
    const payload: JwtUser = {
      userId: user.id,
      phone: user.phone,
      deviceId,
      scope: "full",
    };
    const accessToken = this.jwt.sign(payload, {
      expiresIn: ACCESS_TTL as `${number}m`,
    });
    const refreshToken = randomBytes(32).toString("hex");
    const expiresAt = new Date(Date.now() + REFRESH_TTL_DAYS * 24 * 3600 * 1000);
    await this.refreshTokens.save(
      this.refreshTokens.create({
        userId: user.id,
        tokenHash: this.hash(refreshToken),
        deviceId: deviceId ?? null,
        expiresAt,
      }),
    );
    return {
      accessToken,
      refreshToken,
      expiresIn: ACCESS_TTL,
      tokenType: "Bearer",
      user: { id: user.id, phone: user.phone, status: user.status },
    };
  }

  /**
   * 解析短时会话：仅用于「同意上传」后的 PDF 解析链路，
   * 不要求长期账号；scope=parse_session。
   * 会在 users 表登记一条 session 用户，保证 patient.userId 外键可用。
   */
  async issueParseSession(input: SessionIssueInput): Promise<SessionIssueResult> {
    return this.issueScopedSession("parse_session", "30m", input);
  }

  async issueSyncSession(input: SessionIssueInput): Promise<SessionIssueResult> {
    return this.issueScopedSession("sync_ciphertext", "15m", input);
  }

  /** 推送注册短时会话（scope=push_register）：只绑 appUserId，无登录墙 */
  async issuePushSession(input: SessionIssueInput): Promise<SessionIssueResult> {
    return this.issueScopedSession("push_register", "15m", input);
  }

  async issueCommunitySession(input: SessionIssueInput): Promise<SessionIssueResult> {
    return this.issueScopedSession("community", "30m", input);
  }

  /**
   * H3（DPoP-lite）统一短会话签发：验签设备持有证明 → 登记/更新公钥 → JWT 内嵌 popKeyHash。
   * REQUIRE_POP=true 时强制要求 PoP；默认（渐进迁移）允许缺省以兼容旧客户端/e2e。
   */
  private async issueScopedSession(
    scope: "parse_session" | "sync_ciphertext" | "push_register" | "community",
    expiresIn: string,
    input: SessionIssueInput,
  ): Promise<SessionIssueResult> {
    const user = await this.ensureSessionUser(input.appUserId);
    const requirePop = process.env.REQUIRE_POP === "true";
    // B5（决策 U5）/ S5-1f：观察模式。只记录「本应被拒」的请求、不真拒，
    // 用于量化切 REQUIRE_POP=true 的爆炸半径（哪些客户端还没带 PoP 三元组）。
    // 切换前必须 REQUIRE_POP_AUDIT 观察满 2 周且计数归零。REQUIRE_POP 默认保持 false。
    const auditPop = process.env.REQUIRE_POP_AUDIT === "true";

    // H3 持有证明：验签 appUserId|nonce，登记公钥并把指纹写入 JWT。
    // S5-1e 契约：三元组「全有或全无」——全缺 = 未携带 PoP；只出现 1–2 个 = 畸形证明（一律 401）。
    let popKeyHash: string | undefined;
    const presence = classifyPopTriplet(input);
    if (presence === "partial") {
      this.recordPopAudit(scope, "invalidProof", "pop.invalid_proof", "partial_triplet", input);
      throw new UnauthorizedException("invalid device proof-of-possession");
    }
    if (presence === "complete") {
      const { devicePubKey, popNonce, popSignature } = input;
      if (
        typeof devicePubKey !== "string" ||
        typeof popNonce !== "string" ||
        typeof popSignature !== "string" ||
        !isValidPopNonce(popNonce)
      ) {
        this.recordPopAudit(
          scope,
          "invalidProof",
          "pop.invalid_proof",
          "invalid_nonce_or_field_format",
          input,
        );
        throw new UnauthorizedException("invalid device proof-of-possession");
      }
      const data = sessionSignPayload(input.appUserId, popNonce);
      if (!verifyEd25519(devicePubKey, data, popSignature)) {
        this.recordPopAudit(
          scope,
          "invalidSignature",
          "pop.invalid_signature",
          "session_signature_verification_failed",
          input,
        );
        throw new UnauthorizedException("invalid device proof-of-possession");
      }
      popKeyHash = publicKeyFingerprint(devicePubKey);
      // 契约次序：异钥检测必须先于会话 nonce 消费。已登记且指纹不同 → 稳定 409，
      // 不污染 nonce 重放存储（同一异钥请求重试仍为 409，而不是 401 sessionReplay）。
      const existingKey = await this.devicePubKeys.findOne({
        where: { appUserId: input.appUserId },
      });
      if (existingKey && existingKey.pubKeyHash !== popKeyHash) {
        this.recordPopAudit(
          scope,
          "keyConflict",
          "pop.key_conflict",
          "device_key_already_registered",
          input,
        );
        throw new ConflictException(
          "device key already registered for this appUserId; re-bind from the old device",
        );
      }
      // S5-1g：会话 nonce 一次性（10 分钟 TTL，按 appUserId 隔离）。验签通过后才占用，
      // 坏签名不污染存储；同一 (appUserId, nonce) 第二次直接 401。
      let consumed: boolean;
      try {
        consumed = await this.popReplayStore.consume(
          `pop:session:${input.appUserId}:${popNonce}`,
          POP_SESSION_NONCE_TTL_MS,
        );
      } catch (err) {
        // 存储不可用（如 Redis 故障）时失败关闭：不签发会话，与请求级守卫一致返回 503。
        logger.warn(
          JSON.stringify({
            event: "pop.replay_store_unavailable",
            scope,
            reason: "consume_failed",
            appUserId: input.appUserId,
            deviceId: input.deviceId,
            error: err instanceof Error ? err.message : String(err),
          }),
        );
        throw new ServiceUnavailableException("proof-of-possession replay store unavailable");
      }
      if (!consumed) {
        this.recordPopAudit(
          scope,
          "sessionReplay",
          "pop.session_nonce_replay",
          "nonce_already_consumed",
          input,
        );
        throw new UnauthorizedException("invalid device proof-of-possession");
      }
      try {
        await this.registerDevicePubKey(input.appUserId, devicePubKey, popKeyHash);
      } catch (err) {
        // 并发窗口内可能被另一请求抢先登记异钥；register 内保留最终检查。
        if (err instanceof ConflictException) {
          this.recordPopAudit(
            scope,
            "keyConflict",
            "pop.key_conflict",
            "device_key_already_registered",
            input,
          );
        }
        throw err;
      }
    } else if (requirePop) {
      throw new UnauthorizedException("device proof-of-possession required");
    } else if (auditPop) {
      // S5-1f：观察模式只累计 wouldReject 并输出结构化 JSON 告警，仍继续签发。
      this.recordPopAudit(scope, "wouldReject", "REQUIRE_POP_AUDIT", "missing_triplet", input);
    }

    const accessToken = this.jwt.sign(
      {
        userId: user.id,
        deviceId: input.deviceId,
        scope,
        appUserId: input.appUserId,
        ...(popKeyHash ? { popKeyHash } : {}),
      },
      { expiresIn: expiresIn as `${number}m` },
    );
    return {
      accessToken,
      expiresIn,
      tokenType: "Bearer",
      scope,
      appUserId: input.appUserId,
      nonce: newNonce(),
    };
  }

  /**
   * S5-1f：按 scope 的 PoP 计数快照（深拷贝，JSON 可序列化）。
   * wouldReject 仅在 REQUIRE_POP_AUDIT=true 且 REQUIRE_POP!==true 且三元组全缺时增长；
   * invalidSignature / invalidProof / keyConflict / sessionReplay 在真实发生对应失败时增长。
   */
  getPopAuditSnapshot(): PopAuditSnapshot {
    const s = this.popAudit;
    return {
      wouldReject: { ...s.wouldReject },
      invalidSignature: { ...s.invalidSignature },
      invalidProof: { ...s.invalidProof },
      keyConflict: { ...s.keyConflict },
      sessionReplay: { ...s.sessionReplay },
      requestPopRejected: { ...s.requestPopRejected },
    };
  }

  /** S5-1g：请求级 X-PoP 守卫的 401 分类计数（同时输出结构化告警）。 */
  recordRequestPopRejected(
    kind: RequestPopRejectionKind,
    context: { scope?: string; reason?: string } = {},
  ): void {
    this.popAudit.requestPopRejected[kind] += 1;
    logger.warn(
      JSON.stringify({
        event: "pop.request_rejected",
        scope: context.scope ?? "unknown",
        reason: context.reason ?? kind,
      }),
    );
  }

  private recordPopAudit(
    scope: PopScope,
    counter: PopAuditCounter,
    event: string,
    reason: string,
    input: SessionIssueInput,
  ): void {
    this.popAudit[counter][scope] += 1;
    logger.warn(
      JSON.stringify({
        event,
        scope,
        reason,
        appUserId: input.appUserId,
        ...(input.deviceId ? { deviceId: input.deviceId } : {}),
      }),
    );
  }

  /**
   * 登记/轮换设备公钥（同 appUserId 唯一）。
   *
   * B5 / P0-6（决策 U3）：此前是纯 upsert —— 任何人只要知道 appUserId，
   * 用自己生成的公钥调一次 /auth/parse-session 就能覆盖受害者的公钥，
   * 之后受害者设备发来的 PoP 全部验签失败（拒绝服务），攻击者反而「合法」。
   * 现在：同 appUserId 已登记且公钥指纹不同 → 409，必须走换绑流程
   * （旧私钥签名 / 恢复码，见 docs/IBDers-remediation/B5.md §5 S3 设计）。
   */
  private async registerDevicePubKey(
    appUserId: string,
    publicKey: string,
    pubKeyHash: string,
  ): Promise<void> {
    const existing = await this.devicePubKeys.findOne({ where: { appUserId } });
    const now = new Date();
    if (existing) {
      if (existing.pubKeyHash !== pubKeyHash) {
        throw new ConflictException(
          "device key already registered for this appUserId; re-bind from the old device",
        );
      }
      await this.devicePubKeys.save({
        ...existing,
        publicKey,
        pubKeyHash,
        lastSeenAt: now,
      });
      return;
    } else {
      await this.devicePubKeys.save(
        this.devicePubKeys.create({
          appUserId,
          publicKey,
          pubKeyHash,
          createdAt: now,
          lastSeenAt: now,
        }),
      );
    }
  }

  private async ensureSessionUser(appUserId: string): Promise<UserEntity> {
    if (!appUserId || appUserId.length < 8) {
      throw new BadRequestException("appUserId required");
    }
    const existing = await this.users.findOne({
      where: { wechatOpenId: appUserId },
    });
    if (existing) return existing;
    return this.users.save(this.users.create({ wechatOpenId: appUserId, status: "active" }));
  }

  private hash(token: string): string {
    return createHash("sha256").update(token).digest("hex");
  }
}
