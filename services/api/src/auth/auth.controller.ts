import {
  Body,
  Controller,
  Get,
  HttpCode,
  HttpException,
  HttpStatus,
  Post,
  Req,
} from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import type { Request } from "express";
import { clientIp, loginLimiter, sessionMintLimiter } from "../common/rate-limit";
import { AuthService } from "./auth.service";
import { CurrentUser } from "./current-user.decorator";
import { Public } from "./public.decorator";
import type { JwtUser } from "./types";

/**
 * S5-1e：短会话签发端点显式请求体契约（与 SessionIssueInput / openapi.yaml 对齐）。
 * - appUserId 必填；deviceId 可选；
 * - devicePubKey/popNonce/popSignature 为 H3 PoP 三元组：全缺 = 未携带 PoP（沿用
 *   REQUIRE_POP / REQUIRE_POP_AUDIT / 默认放行逻辑）；只出现 1–2 个 = 畸形证明（恒 401）；
 * - 三个齐全时验签（签名原文 `${appUserId}|${popNonce}`），通过后登记公钥并把
 *   popKeyHash 写入 JWT，同时响应返回服务端新生成的 nonce。
 */
export interface SessionMintBody {
  appUserId: string;
  deviceId?: string;
  devicePubKey?: string;
  popNonce?: string;
  popSignature?: string;
}

@ApiTags("auth")
@Controller("auth")
export class AuthController {
  constructor(private readonly auth: AuthService) {}

  /** 开发环境验证码默认 123456（DEV_SMS_CODE） */
  @Public()
  @Post("login")
  login(
    @Body()
    body: {
      phone: string;
      code: string;
      deviceId?: string;
    },
    @Req() req: Request,
  ) {
    // H2：登录限流（同 IP 10 次/分钟），防暴力破解短信码。
    const ip = clientIp(req);
    const ld = loginLimiter.take(`login:${ip}`);
    if (!ld.ok) {
      throw new HttpException(
        { message: "too many login attempts", retryAfterSec: ld.retryAfterSec },
        429,
      );
    }
    return this.auth.loginWithPhone(body);
  }

  @Public()
  @Post("refresh")
  refresh(@Body() body: { refreshToken: string; deviceId?: string }) {
    return this.auth.refresh(body.refreshToken, body.deviceId);
  }

  @Public()
  @Post("logout")
  logout(@Body() body: { refreshToken: string }) {
    return this.auth.logout(body.refreshToken);
  }

  /** 本地优先：无登录解析会话（短时，仅 parse 相关） */
  @Public()
  @Post("parse-session")
  @HttpCode(HttpStatus.OK)
  parseSession(@Body() body: SessionMintBody, @Req() req: Request) {
    this.throttleMint(req, body.appUserId);
    return this.auth.issueParseSession(body) as Promise<unknown>;
  }

  /** 密文同步短时会话 */
  @Public()
  @Post("sync-session")
  @HttpCode(HttpStatus.OK)
  syncSession(@Body() body: SessionMintBody, @Req() req: Request) {
    this.throttleMint(req, body.appUserId);
    return this.auth.issueSyncSession(body) as Promise<unknown>;
  }

  /** 推送设备注册短时会话（无登录墙） */
  @Public()
  @Post("push-session")
  @HttpCode(HttpStatus.OK)
  pushSession(@Body() body: SessionMintBody, @Req() req: Request) {
    this.throttleMint(req, body.appUserId);
    return this.auth.issuePushSession(body) as Promise<unknown>;
  }

  /** Skill 社区短时会话（无登录墙） */
  @Public()
  @Post("community-session")
  @HttpCode(HttpStatus.OK)
  communitySession(@Body() body: SessionMintBody, @Req() req: Request) {
    this.throttleMint(req, body.appUserId);
    return this.auth.issueCommunitySession(body) as Promise<unknown>;
  }

  @ApiBearerAuth()
  @Get("me")
  me(@CurrentUser() user: JwtUser) {
    return this.auth.me(user.userId);
  }

  /** 短时会话签发限流：同 IP+appUserId，防刷能力凭证 */
  private throttleMint(req: Request, appUserId?: string) {
    const key = `${clientIp(req)}|${appUserId ?? ""}`;
    const d = sessionMintLimiter.take(key);
    if (!d.ok) {
      throw new HttpException(
        { message: "too many session requests", retryAfterSec: d.retryAfterSec },
        HttpStatus.TOO_MANY_REQUESTS,
      );
    }
  }
}
