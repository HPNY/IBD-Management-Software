import {
  CanActivate,
  ExecutionContext,
  Inject,
  Injectable,
  Logger,
  ServiceUnavailableException,
  UnauthorizedException,
} from "@nestjs/common";
import { JwtService } from "@nestjs/jwt";
import { Reflector } from "@nestjs/core";
import { InjectRepository } from "@nestjs/typeorm";
import type { Request } from "express";
import { Repository } from "typeorm";
import { DevicePubKeyEntity } from "../database/entities";
import { AuthService } from "./auth.service";
import { requestSignPayload, verifyEd25519 } from "./device-pop";
import {
  POP_REPLAY_STORE,
  POP_REQUEST_NONCE_TTL_MS,
  type PopReplayStore,
} from "./pop-replay.store";
import { parseRequestPopHeader } from "./pop-proof";
import { IS_PUBLIC_KEY } from "./public.decorator";
import type { JwtUser } from "./types";

const logger = new Logger("JwtAuthGuard");

@Injectable()
export class JwtAuthGuard implements CanActivate {
  constructor(
    private readonly jwt: JwtService,
    private readonly reflector: Reflector,
    private readonly auth: AuthService,
    @InjectRepository(DevicePubKeyEntity)
    private readonly devicePubKeys: Repository<DevicePubKeyEntity>,
    @Inject(POP_REPLAY_STORE)
    private readonly replayStore: PopReplayStore,
  ) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const isPublic = this.reflector.getAllAndOverride<boolean>(IS_PUBLIC_KEY, [
      context.getHandler(),
      context.getClass(),
    ]);
    if (isPublic) return true;

    const req = context.switchToHttp().getRequest<Request & { user?: JwtUser }>();
    const header = req.headers.authorization;
    if (!header?.startsWith("Bearer ")) {
      throw new UnauthorizedException("missing bearer token");
    }
    const token = header.slice("Bearer ".length).trim();
    let payload: JwtUser;
    try {
      payload = this.jwt.verify<JwtUser>(token);
    } catch {
      throw new UnauthorizedException("invalid or expired token");
    }
    const extra = payload as unknown as Record<string, unknown>;
    // S5-1g：仅当 JWT 内嵌 popKeyHash（由通过 PoP 三元组签发的短会话产生）时才强制 X-PoP；
    // 不含该字段的旧 token（登录/刷新签发的 full 等）完全不受影响。
    const popKeyHash =
      typeof extra.popKeyHash === "string" && extra.popKeyHash.length > 0
        ? extra.popKeyHash
        : undefined;
    req.user = {
      userId: payload.userId,
      phone: payload.phone ?? null,
      deviceId: payload.deviceId,
      scope: payload.scope ?? "full",
      appUserId: payload.appUserId,
      ...(extra.doctorId ? { doctorId: String(extra.doctorId) } : {}),
      ...(extra.role ? { role: String(extra.role) } : {}),
      ...(popKeyHash ? { popKeyHash } : {}),
    };
    if (popKeyHash) {
      await this.verifyRequestPop(req, popKeyHash, payload);
    }
    return true;
  }

  /**
   * S5-1g 请求级持有证明：
   * - 必须带 `X-PoP: <nonce>.<signatureBase64>`（Node 将头名归一化为小写 "x-pop"）；
   * - nonce 8–128 字符 [A-Za-z0-9_-]；
   * - 按 JWT 中的 popKeyHash 查 device_pubkeys 取已登记公钥；
   * - 验签 requestSignPayload(req.method, req.path, nonce) = `METHOD|pathname|nonce`；
   * - 验签通过后才消费一次性请求 nonce（TTL 60s）；重放 → 401。
   * 任何缺失/畸形/未知公钥/验签失败/重放 → 401 "invalid proof-of-possession"，并按原因计数。
   * 验证失败绝不消费 nonce；同一时刻并发请求由存储的原子 NX 保证只有一个成功。
   */
  private async verifyRequestPop(
    req: Request,
    popKeyHash: string,
    payload: JwtUser,
  ): Promise<void> {
    const scope = String(payload.scope ?? "full");
    const reject = (
      kind: "missing" | "invalid" | "replay" | "unknownKey",
      reason: string,
    ): UnauthorizedException => {
      this.auth.recordRequestPopRejected(kind, { scope, reason });
      return new UnauthorizedException("invalid proof-of-possession");
    };

    const rawHeader = req.headers["x-pop"];
    if (rawHeader === undefined || rawHeader === "") {
      throw reject("missing", "missing_x_pop_header");
    }
    const parsed = parseRequestPopHeader(rawHeader);
    if (!parsed) {
      throw reject("invalid", "malformed_x_pop_header");
    }

    let record: DevicePubKeyEntity | null;
    try {
      record = await this.devicePubKeys.findOne({ where: { pubKeyHash: popKeyHash } });
    } catch (err) {
      logger.error(`pop key lookup failed: ${String(err)}`);
      throw new ServiceUnavailableException("pop verification unavailable");
    }
    if (!record?.publicKey) {
      throw reject("unknownKey", "unknown_pop_key");
    }

    const data = requestSignPayload(req.method, req.path, parsed.nonce);
    if (!verifyEd25519(record.publicKey, data, parsed.signature)) {
      throw reject("invalid", "request_signature_verification_failed");
    }

    let firstUse: boolean;
    try {
      firstUse = await this.replayStore.consume(
        `pop:req:${popKeyHash}:${parsed.nonce}`,
        POP_REQUEST_NONCE_TTL_MS,
      );
    } catch (err) {
      logger.error(`pop replay store unavailable: ${String(err)}`);
      throw new ServiceUnavailableException("pop replay protection unavailable");
    }
    if (!firstUse) {
      throw reject("replay", "request_nonce_already_consumed");
    }
  }
}
