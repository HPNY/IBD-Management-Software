# S5-1 三端 PoP 自测证据 —— 现状评估（只读调查）

> 调查人：pop-audit　｜　调查日期：2026-12-22　｜　仓库：`main`，HEAD=`b8aac05`（`b8aac0580f5d469e4c0c1695066570c8ea3e59d9`）
> 性质：**只读代码分析 + 只读运行验证**（未改任何代码、未 commit/push、未写库）；本文档为唯一新增文件。
> 文中所有 `路径:行号` 均相对仓库根；代码块内为原文摘录。

---

## 0. 结论摘要（TL;DR）

| 问题 | 结论 | 一句话依据 |
|---|---|---|
| S5-1 能否关闭 | **不能（0/3 端就绪）** | 三端源码中 PoP 相关标识 grep 命中均为 0；唯一自测 `services/api/scripts/pop-smoke.ts` 是服务端库函数 + mock 仓储的离线冒烟，不含任何客户端代码 |
| 服务端契约是否就绪 | **仅「签发时可选验签」就绪；请求级校验未实现** | `auth.service.ts:225-231` 可选验签并登记公钥、`:247` 仅在验签通过时把 `popKeyHash` 写进 JWT；但 `jwt-auth.guard.ts:20-50` 只验 Bearer，`X-PoP`/`requestSignPayload` 全仓库无运行时调用方 |
| nonce 防重放 | **未实现** | 服务端不落库/不缓存已用 nonce；`:257` 返回的是**响应时新生成**的 `newNonce()`，与被签的 nonce 无关；实测同一三元组可重复换会话、跨 scope 复用 |
| `REQUIRE_POP_AUDIT` 计数在哪看 | **没有计数，只有 `logger.warn`** | 全仓 `REQUIRE_POP_AUDIT` 仅 `auth.service.ts:221`（读开关）与 `:236`（拼 warn 文案）两处；无 metrics/counter/聚合；「计数归零」目前**不可度量** |
| `REQUIRE_POP` 当前默认 | **`false`（必须保持）** | `auth.service.ts:217` `const requirePop = process.env.REQUIRE_POP === "true";`；`.env.example`、`docker-compose.yml`、`env-guard.ts` 均无 `REQUIRE_POP` 条目（grep 0 命中） |
| S5-2 / S5-3 前置 | **均不满足，只能保持 `false`** | 门禁 = 三端自测通过（S5-1）→ `REQUIRE_POP_AUDIT=true` 连续观察满 14 天且按 scope 的 would-reject 计数归零 → 才可改默认（`docs/IBDers-收尾任务树.md:130-132,172`；`docs/IBDers-remediation/B5-决策.md:27,43`；`auth.service.ts:220`） |

**三个容易被误读为「已就绪」的点，需要向 lead / 对外口径明确：**

1. `pnpm --filter @ibd/api smoke:pop` 在 CI 中**全绿**（`.github/workflows/ci.yml:49-51`，本次实测 `ok: true`），但它验证的是**服务端** `device-pop.ts` 的 Ed25519 验签/归一化/指纹与 `registerDevicePubKey` 的 409；**不调用 HTTP、不签发 JWT、不经过任何客户端**。它不能充当 B5 决策要求的「App / 小程序 / Web 三端 PoP 签名自测通过」证据。
2. `REQUIRE_POP_AUDIT` 不是「灰度发布」也不是「计数器」：它只是在缺三元组时多打一行 `logger.warn` 后**照常签发**（`auth.service.ts:234-239`，本次实测已复现）。按当前代码，无法回答「14 天里 would-reject 有多少、按 scope 分布如何、是否归零」。
3. 即便将来 S5-3 把默认改成 `true`，它堵住的是「**不带 PoP 三元组也能匿名铸短会话**」；由于 §1.5/§1.6 的缺口，它**不防** JWT 被窃取后重放（无 `X-PoP` 校验）、也**不防**同一 `(appUserId, nonce, signature)` 被无限重放换新会话。对外只能说「短会话签发要求设备持有证明」，**不能说「身份模型已完成」「令牌不可盗用」**。

---

## 1. 服务端契约

### 1.1 PoP 三元组字段名（从服务端入参确认）

服务端**没有 DTO 类 / `class-validator`**：`services/api/src` 内 `ValidationPipe|class-validator|whitelist|useGlobalPipes` grep **0 命中**，`main.ts:10-29` 也未注册全局管道。四个短会话端点的 `@Body()` 是内联 TS 类型，仅声明 `appUserId`/`deviceId`，但把 `body` **原样透传**给 service，因此运行时多出的三个字段会直达 `issueScopedSession`。权威契约在 `SessionIssueInput`：

`services/api/src/auth/auth.service.ts:41-48`
```ts
/** 短会话签发入参；H3 持有证明三元组可选（REQUIRE_POP=true 时必填）。 */
export interface SessionIssueInput {
  appUserId: string;
  deviceId?: string;
  devicePubKey?: string;
  popNonce?: string;
  popSignature?: string;
}
```

`services/api/src/auth/auth.controller.ts:59-101`（四个 `@Public()` 端点，全部 `throttleMint` 后原样透传 `body`）：
```ts
@Post("parse-session")
parseSession(
  @Body() body: { appUserId: string; deviceId?: string },
  @Req() req: Request,
) {
  this.throttleMint(req, body.appUserId);
  return this.auth.issueParseSession(body) as Promise<unknown>;
}
```
同理 `sync-session`（`:71-79`）、`push-session`（`:82-90`）、`community-session`（`:93-101`）。

| 端点 | service 方法 | scope | 有效期 | 位置 |
|---|---|---|---|---|
| `POST /api/v1/auth/parse-session` | `issueParseSession` | `parse_session` | `30m` | `auth.service.ts:182-186` |
| `POST /api/v1/auth/sync-session` | `issueSyncSession` | `sync_ciphertext` | `15m` | `auth.service.ts:188-192` |
| `POST /api/v1/auth/push-session` | `issuePushSession` | `push_register` | `15m` | `auth.service.ts:194-199` |
| `POST /api/v1/auth/community-session` | `issueCommunitySession` | `community` | `30m` | `auth.service.ts:201-205` |

> 观察：controller 的内联类型未列出三元组，`openapi.yaml` 对 `auth/`、`session` grep **0 命中**（四个端点及字段均未进 OpenAPI）。运行时可用，但契约不自描述——列入建议子项 S5-1e。

### 1.2 算法与签名原文（`services/api/src/auth/device-pop.ts`）

- **算法**：Ed25519，Node 内置 `node:crypto`；`:99` `return verify(null, Buffer.from(data, "utf8"), keyObj, sig);`（`data` UTF-8、签名 base64 解码、`null` 表示纯 Ed25519 不预哈希）；异常一律 `return false`（`:100-102`）。
- **换会话被签串** `sessionSignPayload(appUserId, nonce)`，`:109-111`：
  ```ts
  export function sessionSignPayload(appUserId: string, nonce: string): string {
    return `${appUserId}|${nonce}`;
  }
  ```
- **请求级被签串** `requestSignPayload(method, path, nonce)`，`:114-120`：`return `${method.toUpperCase()}|${path}|${nonce}`;`（**无任何调用方**，见 §1.5）。
- **公钥指纹** `publicKeyFingerprint(publicKeyB64)`，`:20-24`：先 `normalizeEd25519PublicKey` 归一化，`return createHash("sha256").update(raw).digest("hex").slice(0, 32);`（= sha256 前 16 字节的 32 位 hex；归一化失败抛 `new Error("invalid ed25519 public key")`）。
- **公钥归一化** `normalizeEd25519PublicKey(publicKeyB64): Buffer | null`，`:51-61`：
  - 裸 32 字节 → 原样返回（恒等，存量指纹不变）；
  - 44 字节且前 12 字节等于 `ED25519_SPKI_PREFIX = Buffer.from("302a300506032b6570032100", "hex")`（`:41`）→ 剥头返回后 32 字节；
  - 其余（空串/非法 base64/长度不符/前缀不符）→ `null`。
- **验签可用形态**：`verifyEd25519` 同时接受 32 字节裸公钥与 44 字节 DER SPKI（归一化后补头 `toSpkiDer`，`:64-66`、`:93-97`）。
- **nonce 生成** `newNonce()`，`:123-125`：`return randomBytes(16).toString("base64url");`（仅生成，不存储）。
- **登记表**：`services/api/src/database/entities/device-pubkey.entity.ts:14-38` `@Entity("device_pubkeys")`，`@Index(["appUserId"], { unique: true })`，列 `publicKey`（text）、`pubKeyHash`（varchar 32）、`createdAt`、`lastSeenAt`；迁移 `services/api/src/database/migrations/1727500000000-AddDevicePubKeys.ts:10-24`。**表里没有任何 nonce / 挑战 / 过期列**。

### 1.3 `issueScopedSession` 真实行为（`auth.service.ts:207-259` 原文 + 本次实测）

```ts
const requirePop = process.env.REQUIRE_POP === "true";            // :217 默认 false
// B5（决策 U5）：观察模式。只记录「本应被拒」的请求、不真拒，
// 用于量化切 REQUIRE_POP=true 的爆炸半径（哪些客户端还没带 PoP 三元组）。
// 切换前必须 REQUIRE_POP_AUDIT 观察满 2 周且计数归零。              // :218-220
const auditPop = process.env.REQUIRE_POP_AUDIT === "true";         // :221 默认 false

let popKeyHash: string | undefined;                                 // :224
if (input.devicePubKey && input.popNonce && input.popSignature) {   // :225 三者须同时非空
  const data = sessionSignPayload(input.appUserId, input.popNonce); // :226
  if (!verifyEd25519(input.devicePubKey, data, input.popSignature)) {
    throw new UnauthorizedException("invalid device proof-of-possession"); // :228
  }
  popKeyHash = publicKeyFingerprint(input.devicePubKey);           // :230
  await this.registerDevicePubKey(input.appUserId, input.devicePubKey, popKeyHash); // :231
} else if (requirePop) {                                            // :232
  throw new UnauthorizedException("device proof-of-possession required"); // :233
} else if (auditPop) {                                              // :234
  logger.warn(
    `REQUIRE_POP_AUDIT: would reject ${scope} session for appUserId=${input.appUserId}` +
      `${input.deviceId ? ` deviceId=${input.deviceId}` : ""} (PoP not provided)`, // :235-238
  );
}
```

**实测探针**（只读：`node -r ts-node/register/transpile-only -e <内联脚本>`，workdir=`services/api`，2026-12-22；`Object.create(AuthService.prototype)` + 真实 `JwtService` + 内存假 `users`/`devicePubKeys` 仓储，真实 `generateKeyPairSync("ed25519")` 密钥，不写库、不写文件）：

| 场景 | 实测结果 |
|---|---|
| `REQUIRE_POP`/`REQUIRE_POP_AUDIT` 均未设，带正确三元组调 `issueParseSession` | 签发成功，`scope=parse_session`；JWT payload 键 = `userId, scope, appUserId, popKeyHash, iat, exp`；`popKeyHash` 为 32 位 hex；`device_pubkeys` 写入 1 行 |
| 响应里的 `nonce` 是否等于客户端被签的 nonce | **否**（`returnedNonceEqualsSigned: false`）——响应 nonce 是 `:257` 当场新生成的 |
| 同一 `(appUserId, nonce, signature)` **原样重放**再调 `issueParseSession` | **再次签发成功**（`replaySameNonceAccepted: true`） |
| 同一 nonce/签名换 `issueSyncSession`（跨 scope） | **再次签发成功**（`replayAcrossScopesAccepted: true`） |
| 默认 env，不带三元组调 `issueCommunitySession` | 签发成功，JWT **无** `popKeyHash` |
| `REQUIRE_POP=true`，不带三元组 | `UnauthorizedException: device proof-of-possession required` |
| `REQUIRE_POP=true`，只带两件（缺 `popSignature`） | 同上 401（部分三元组按「未提供」处理） |
| `REQUIRE_POP=true`，三元组齐全但签名错误 | `UnauthorizedException: invalid device proof-of-possession` |
| `REQUIRE_POP=true`，同一 `appUserId` 换另一把密钥签 | `ConflictException: device key already registered for this appUserId; re-bind from the old device`（409） |
| `REQUIRE_POP=false, REQUIRE_POP_AUDIT=true`，不带三元组 | 打印 `WARN [AuthService] REQUIRE_POP_AUDIT: would reject parse_session session for appUserId=app-user-aaaaaaaa deviceId=dev-1 (PoP not provided)`，**仍签发成功** |

结论：正例/负例的**验签与 409 抢注防护确实生效**（B5 的 S2 修复有效）；但 nonce 只是「被签串的一部分」，不是一次性挑战；观察模式只是日志。

### 1.4 JWT 是否嵌 `popKeyHash`

- **会嵌，但仅当三元组齐全且验签通过**：`auth.service.ts:241-250`
  ```ts
  const accessToken = this.jwt.sign(
    {
      userId: user.id,
      deviceId: input.deviceId,
      scope,
      appUserId: input.appUserId,
      ...(popKeyHash ? { popKeyHash } : {}),   // :247
    },
    { expiresIn: expiresIn as `${number}m` },
  );
  ```
- 返回值 `auth.service.ts:251-258`：`{ accessToken, expiresIn, tokenType: "Bearer", scope, appUserId, nonce: newNonce() }`（`SessionIssueResult` 定义在 `:50-57`）。
- **但无人消费**：`services/api/src/auth/types.ts:1-20` 的 `JwtUser` 没有 `popKeyHash` 字段；`jwt-auth.guard.ts:38-46` 组装 `req.user` 时只取 `userId/phone/deviceId/scope/appUserId/doctorId/role`，**不复制 `popKeyHash`**。全仓 `popKeyHash` 在 `services/api/src` 的命中只有：`device-pop.ts:7,16`（注释）、`auth.service.ts:224,230,247`、`device-pop` 内部——没有任何读取 JWT 中该字段的代码。

### 1.5 后续请求是否有 `X-PoP` 校验 —— **没有**

`services/api/src/auth/jwt-auth.guard.ts:20-50` 是全局守卫（`auth.module.ts:34-38` `{ provide: APP_GUARD, useClass: JwtAuthGuard }`），`canActivate` 只做三件事：取 `req.headers.authorization`、`this.jwt.verify<JwtUser>(token)`、组装 `req.user` 后 `return true`。**不读 `x-pop` 头、不查 `device_pubkeys`、不调用 `requestSignPayload`/`verifyEd25519`**。

其他守卫：`services/api/src/auth/scope.guard.ts:13-22` 只比对 `req.user?.scope` 是否在 `allowed` 内，与 PoP 无关。

grep 证据（全仓，排除 `node_modules`）：
- `X-PoP|x-pop` 在 `services/api/src` 仅 3 处，全是**注释**：`device-pop.ts:7-8`（`后续请求以 X-PoP 头 对 ... 签名`）、`device-pubkey.entity.ts:11,28`。
- `requestSignPayload` 全仓仅 `device-pop.ts:114` 定义处命中；`verifyEd25519` 在 `src` 内仅 `auth.service.ts:227` 调用（签发时）。
- 客户端 `packages/api-client/src/index.ts:519-527` 请求头只有 `content-type` 与 `authorization`；`apps/mobile/lib/core/api/ibd_api_client.dart:102-106` 只有 `content-type` 与 `session.authHeaders()`（`auth_session.dart:140-146` 仅 `authorization: Bearer`）。

→ 结论：**JWT 被窃取后，只要在有效期内带上 `Authorization: Bearer` 即可调用受保护接口；`popKeyHash` 目前只是写在令牌里的「死字段」**。这与 `docs/code-review-2026-10-29.md:164-169` 的 H9 判断一致，B5 只修了验签本身（H9 第 (1) 点），未实现 H9 建议的请求级守卫与 nonce 存储。

### 1.6 nonce 防重放 —— **未实现**

- 服务端没有任何「已用 nonce」存储：`newNonce` 在 `services/api/src` 的唯一调用是 `auth.service.ts:257`（生成响应 nonce）；`device_pubkeys` 表无 nonce 列（§1.2）；`services/api/src` 无 Redis/内存集合记录 nonce。
- `auth.service.ts:225-231` 对 `input.popNonce` 不做长度/格式/时效校验，也不查询是否用过；注释 `device-pop.ts:105-108` 写「nonce 由服务端在上一次响应返回（或本次请求自带），防重放」——**「防重放」仅为注释宣称，代码未落实**。
- 实测（§1.3）：同一三元组可重复换会话、可跨 scope 复用；且响应返回的 nonce 与被签 nonce 不同，客户端若按注释「用上次响应的 nonce 签下一次」与服务端当前返回逻辑并不自洽（服务端不校验来源）。

### 1.7 `REQUIRE_POP_AUDIT` 计数在哪看 —— **只有 `logger.warn`，没有计数**

- 全仓 `REQUIRE_POP_AUDIT` 在非文档代码中仅：`auth.service.ts:221`（读 env）、`:236`（warn 文案前缀）。
- `services/api/src` grep `prometheus|metrics|Metrics|StatsD|opentelemetry|auditPop|would reject` 仅 3 处命中，全部在 `auth.service.ts:221,234,236`；无任何计数器/指标端点/按 scope 聚合。
- 目前唯一观测手段：`docker compose logs api | grep REQUIRE_POP_AUDIT` 人工数日志行；且**只有「缺失三元组」才 warn**，签名错误/409 不会进入该分支（`:225-231` 直接抛错），无法统计「不匹配样本」。
- 配置面：`services/api/src/config/env-guard.ts`、`.env.example`、`docker-compose.yml` 对 `REQUIRE_POP` / `REQUIRE_POP_AUDIT` 均 **0 命中**——既无文档提示，也无生产强制校验（B5.md 曾建议的 env-guard 生产校验未落地；当前仅靠 `=== "true"` 的字面比较保持默认 `false`）。

---

## 2. 三端客户端现状（均无 PoP 实现）

总览：

| 端 | 会话端点调用点 | 请求体是否含三元组 | Ed25519 能力 | 密钥生成/持久化/登记/续期/请求级签名 |
|---|---|---|---|---|
| App（Flutter，`apps/mobile`） | `sync_api.dart:12-34`、`push_api.dart:13-23`、`auth_session.dart:27-52` | **否**，仅 `{'appUserId': ...}` | 依赖有 `cryptography: ^2.7.0`，但仅用于备份 AES-GCM；**无任何 Ed25519 使用** | **全无** |
| Web（`apps/web`） | `ParseBatch.tsx:67`、`SkillCommunity.tsx:70`（经 `@ibd/api-client`） | **否** | 无相关依赖/代码（`ed25519|Ed25519|noble|tweetnacl` grep 0） | **全无** |
| 小程序（`apps/miniapp`，Taro） | `src/lib/api.ts:68`（经 `@ibd/api-client`） | **否** | 无 `@noble/ed25519`（`package.json:11-21` 仅 `@ibd/api-client`/`@ibd/domain-types`/Taro/React） | **全无** |
| 共享 `packages/api-client`（web + 小程序） | `src/index.ts:536-561` 四个方法 | **否**，仅 `{ appUserId: this.appUserId }` | 无 | **全无** |

grep 汇总（PoP 标识）：`Ed25519|ed25519|popNonce|popSignature|devicePubKey|popKeyHash|X-PoP|REQUIRE_POP|sessionSignPayload`
- `apps/mobile/lib` → **0 命中**；`apps/mobile/test` → 0 命中；`apps/mobile` 全目录 `Ed25519|ed25519|noble|tweetnacl` → **0 命中**。
- `apps/web` → 0 命中；`apps/miniapp` → 0 命中。
- `packages/api-client/src/index.ts` → 0 命中。

### 2.1 App（`apps/mobile`）

- `apps/mobile/pubspec.yaml:28-29`：`cryptography: ^2.7.0`、`crypto: ^3.0.3`。无显式 ed25519 包；`cryptography` 包本身支持 Ed25519，但当前代码里唯一用处是 `apps/mobile/lib/core/backup/backup_crypto.dart:5` `import 'package:cryptography/cryptography.dart';` 与 `:15` `static final AesGcm _gcm = AesGcm.with256bits();`（`crypto` 包为哈希用途）。
- 换会话请求体（三处，全部只有 `appUserId`）：
  - `apps/mobile/lib/core/api/sync_api.dart:12-17`：
    ```dart
    Future<Map<String, dynamic>> parseSession(String appUserId) async {
      final res = await http.post(
        config.uri('/api/v1/auth/parse-session'),
        headers: {'content-type': 'application/json'},
        body: jsonEncode({'appUserId': appUserId}),
    ```
  - `apps/mobile/lib/core/api/sync_api.dart:24-29`：`sync-session`，`body: jsonEncode({'appUserId': appUserId}),`。
  - `apps/mobile/lib/core/api/push_api.dart:13-18`：`push-session`，`body: jsonEncode({'appUserId': appUserId}),`。
  - `apps/mobile/lib/core/auth/auth_session.dart:27-35` `mintParseSession`：`body: jsonEncode({'appUserId': appUserId}),`（无请求头 PoP）。
- **对任务描述的一处更正**：`apps/mobile/lib/core/api/ibd_api_client.dart` **并不**直接调用 parse/sync/push/community-session。它只做业务请求封装：`:102-106` 注入 `...session.authHeaders()`，`:124-127` 401 时 `session.tryRefresh()` 重试；`apps/mobile` 全目录 `/api/v1/auth/` 仅 7 处命中（上列 parse/sync/push 6 处 + `auth_session.dart:74,100,127` 的 login/refresh/logout 3 处，合计实际为 7 个端点字符串）。App 内**没有** `community-session` 调用；`community` 短会话仅 Web 使用。
- 结论：App 端 0/1 就绪；`cryptography` 依赖是唯一「近在咫尺」的资产，但需新增 `pop_signer`（Ed25519 密钥生成、安全存储、对 `appUserId|nonce` 签名、公钥裸 32 字节 base64 编码）并改 4 个调用点。

### 2.2 Web（`apps/web`）

- `apps/web/src/pages/ParseBatch.tsx:55-70` `makeClient`：`const api = createClient({ baseUrl: ..., appUserId: uid });`（`:63-66`）→ `const session = await api.parseSession();`（`:67`）→ `api.setToken(session.accessToken);`（`:68`）。uid 来自 `localStorage.getItem("ibd_web_uid")` 或 `web-${randomHex()}`（`:56-62`）。
- `apps/web/src/pages/SkillCommunity.tsx:43-48` `makeClient()` → `createClient({ baseUrl: ..., appUserId: localStorage.getItem("ibd_app_user_uuid") ?? undefined })`；`:69-73` `const s = await api.communitySession(); api.setToken(s.accessToken);`。
- `apps/web/package.json:15-24` 依赖：`@ibd/api-client`、`@ibd/domain-types`、echarts、echarts-for-react、exceljs、react、react-dom、react-router-dom——无任何密码学/ed25519 库；`apps/web` 全目录 `ed25519|Ed25519|noble|tweetnacl` 0 命中。
- 结论：Web 端 0/1 就绪；有 `crypto.subtle` 可用，但需新增密钥生命周期（生成/持久化/首登登记）与两个调用点注入。

### 2.3 小程序（`apps/miniapp`，Taro）

- 页面：`apps/miniapp/src/app.config.ts:1-7`：
  ```ts
  export default defineAppConfig({
    pages: [
      "pages/index/index",
      "pages/labs/index",
      "pages/checkin/index",
      "pages/summary/index",
    ],
  ```
  即现状 **4 页**（tabBar `:19-24` 同四页）；任务树提到的「小程序 4 页」与代码一致。
- `apps/miniapp/src/lib/api.ts:35-58` `api()` 用 `createClient({ baseUrl: MINIAPP_API_BASE, appUserId: getAppUserId(), fetchImpl: (input, init) => ... wx.request({ url, method, header: init?.headers ?? {}, data: ... }) })`——`header` 原样透传，api-client 不加 PoP 头，故也没有。
- `apps/miniapp/src/lib/api.ts:65-73` `apiWithSession()`：`const session = await client.parseSession(); _token = session.accessToken;`。
- `apps/miniapp/package.json:11-21` 运行时依赖无 `@noble/ed25519`（决策 U4 指定的纯 JS 库未引入）；`apps/miniapp` 全目录 ed25519/noble/tweetnacl 0 命中。
- 结论：小程序端 0/1 就绪；需引纯 JS Ed25519（`@noble/ed25519` 或 `@noble/curves/ed25519`）、密钥存 `wx.setStorageSync`（或更强存储）、`apiWithSession` 注入三元组，并验证 Taro 打包体积。

### 2.4 共享 `packages/api-client/src/index.ts`

- 四个会话方法 `:535-561`，全部只 POST `{ appUserId: this.appUserId }`：
  ```ts
  parseSession(): Promise<{ accessToken: string; expiresAt?: string }> {
    return this.request("POST", "/api/v1/auth/parse-session", {
      appUserId: this.appUserId,
    });
  }
  ```
  `syncSession()` `:543-547`、`pushSession()` `:550-554`、`communitySession()` `:557-561` 同构。
- 请求封装 `:519-533`：`headers: { ...(body != null ? { "content-type": "application/json" } : {}), ...(this.accessToken ? { authorization: `Bearer ${this.accessToken}` } : {}) }`——无 PoP 头、无签名钩子。
- 构造选项 `:147-152` `ApiClientOptions { baseUrl?; accessToken?; appUserId?; fetchImpl? }`；`createClient` `:955-957`。无密钥/签名器注入位。
- `crypto.subtle|generateKey|ed25519|Ed25519|tweetnacl|noble|KeyPair|privateKey|publicKey|X-PoP|x-pop` 在 `packages/api-client/src/index.ts` **0 命中**。
- 附带发现（低优先）：四方法返回类型声明 `{ accessToken: string; expiresAt?: string }`，服务端实际返回 `{ accessToken, expiresIn, tokenType, scope, appUserId, nonce }`（`auth.service.ts:50-57,251-258`）——类型未含 `nonce`/`scope`/`expiresIn`，改造时一并修正。
- 结论：api-client 无密钥生成、无签名、无登记调用、无续期/轮换逻辑；它是 Web 与小程序唯一会话入口，适合作为共享 PoP 改造点（但 Ed25519 实现需按端注入，见 §4.2）。

### 2.5 附：`apps/doctor-web`

`apps/doctor-web/src` 对 `IbdApiClient|parseSession|syncSession|pushSession|communitySession|Ed25519` grep **0 命中**——医生端不走短会话 PoP 链路，不在 S5-1「三端」范围（三端 = App / Web / 小程序）。

---

## 3. 现有自测：`services/api/scripts/pop-smoke.ts` 覆盖了什么

- 运行方式：`services/api/package.json:21` `"smoke:pop": "ts-node --transpile-only scripts/pop-smoke.ts"`；CI `.github/workflows/ci.yml:49-51`：
  ```yaml
  # B5 F1：Ed25519 PoP 公钥归一化（32B 裸公钥 / 44B DER SPKI 同指纹同验签）
  - name: Pop proof smoke
    run: pnpm --filter @ibd/api smoke:pop
  ```
- 文件头自述 `:1-6`：「B5 / P0-6 设备持有证明（PoP）冒烟。覆盖决策 U2（公钥格式统一为裸 32 字节 + 12 字节 SPKI 头）与 U3（抢注 409）。」

| 覆盖项 | 位置 | 是否真实 Ed25519 / 正负例 |
|---|---|---|
| 真实密钥对：`generateKeyPairSync("ed25519")`，导出 SPKI DER 后取末 32 字节为裸公钥，`sign(null, Buffer.from(data, "utf8"), privateKey)` | `:21-32` | 是（Node 真实算法） |
| 正例：裸 32 字节公钥 + 正确签名 → `verifyEd25519` 为 true（`rawPubkeyVerifies`） | `:43-51` | 正例 |
| 负例：错误签名 `wrongSignatureRejected`、错误公钥 `wrongKeyRejected`、篡改 payload `tamperedPayloadRejected` | `:53-58` | 负例 |
| 44 字节 DER SPKI 被接受且与裸形态同指纹 `derSpkiAcceptedByVerify` / `derSpkiFingerprintEqualsRaw` | `:60-66` | 正例 |
| 44 字节但前缀错 → 拒 `wrongPrefixRejected`；乱码公钥 → 拒 `garbagePubkeyRejected` | `:68-80` | 负例 |
| 指纹稳定/区分/32 字节形态与旧实现逐字节一致 `fingerprintStable` / `fingerprintDistinct` / `fingerprint32Stable` | `:82-90` | 断言 |
| 抢注 409：`Object.create(AuthService.prototype)` 注入**内存假仓储** `svc.devicePubKeys = { findOne, create, save }`，直接调私有 `registerDevicePubKey`；断言首次创建、同钥允许、异钥 `ConflictException` 且 `getStatus() === 409`、存量公钥不变 | `:92-124` | 服务端逻辑（mock 仓储，无 DB） |

**本次实际运行输出（2026-12-22，`pnpm --filter @ibd/api smoke:pop`）**：
```json
{
  "ok": true,
  "rawPubkeyVerifies": true,
  "wrongSignatureRejected": true,
  "wrongKeyRejected": true,
  "tamperedPayloadRejected": true,
  "derSpkiAcceptedByVerify": true,
  "derSpkiFingerprintEqualsRaw": true,
  "wrongPrefixRejected": true,
  "derSpkiRejected": false,
  "garbagePubkeyRejected": true,
  "fingerprintStable": true,
  "fingerprintDistinct": true,
  "fingerprint32Stable": true,
  "firstRegistrationCreates": true,
  "sameKeyAllowed": true,
  "foreignKeyRejected409": true,
  "storedKeyUnchanged": true
}
```
（`derSpkiRejected: false` 是 F1 之后的**预期值**，`:77-79` 注释说明：44 字节已被接受，若有人改回只认 32 字节该值会翻回 true 暴露回归。）

**未覆盖（因此不等于三端自测）**：
- 不经过 `AuthController` / HTTP（无 Nest 应用、无 `supertest`），不验证 `@Body()` 透传三元组、`throttleMint` 限流；
- 不调用 `issueScopedSession`：未验证 `REQUIRE_POP=true` 的 401、`REQUIRE_POP_AUDIT=true` 的 warn 不拒、JWT 内嵌 `popKeyHash`、`REQUIRE_POP` 默认值；
- 不验证 nonce 重放（§1.3 已实测无防重放，冒烟不覆盖）；
- 不验证 `X-PoP`/`requestSignPayload`（因为服务端本就没有实现）；
- **完全不含客户端代码**：没有 Dart/Flutter、没有浏览器 `crypto.subtle`、没有小程序 `@noble/ed25519`，也没有从客户端真实产出（Dart 裸公钥、Web SPKI、小程序 base64 变体）到服务端验签的跨端互验向量；
- 不验证 `device_pubkeys` 真实落库（用内存假仓储）。

→ **`pop-smoke` = 服务端库函数 + 登记逻辑的单元级冒烟；不是「三端自测」。** B5 决策硬约束要求的是「App / 小程序 / Web 三端 PoP 签名自测通过」的证据（`docs/IBDers-remediation/B5-决策.md:43`），现有证据不满足。

另：`services/api/scripts/e2e-backup-ai.mjs:27-31,67-71` 仍以 `body: { appUserId }` 裸调 `sync-session` 与 `parse-session`（无三元组）——若今天把 `REQUIRE_POP` 打开，该 e2e 会在第一步 401（B5.md §5.3 第 6.7 条已预警，至今未改）；`e2e-fullstack.mjs:47,64,68` 走 `login/me/refresh` 不受影响。

---

## 4. 结论与建议

### 4.1 S5-1「三端 PoP 自测证据」能否关闭：**不能**

依据（按验收口径逐条对照 `docs/IBDers-收尾任务树.md:130`「补齐 App / Web / 小程序（需 @noble/ed25519）三端 PoP 签名与验签自测。验收：三端各有一条自测命令与输出」）：
1. **App**：无 PoP 签名代码、无自测命令/输出（`apps/mobile` grep 0；`pubspec.yaml:28` 的 `cryptography` 仅用于 AES-GCM）。
2. **Web**：无 PoP 签名代码、无自测命令/输出（`apps/web` grep 0；`ParseBatch.tsx:67`、`SkillCommunity.tsx:70` 仅裸取 token）。
3. **小程序**：未引入 `@noble/ed25519`（`apps/miniapp/package.json:11-21`），`src/lib/api.ts:68` 仅裸取 token，无自测。
4. 唯一可运行的 `smoke:pop` 是服务端离线冒烟（§3），不构成「三端各有一条自测命令与输出」。
5. 服务端侧还缺两项让「自测」能真正端到端成立的前置：契约未进 OpenAPI/controller 类型（§1.1）、观察模式无计数（§1.7）。

因此 S5-1 保持**未关闭**；S5-2（前置 S5-1）**不具备启动条件**；S5-3（前置 S5-1、S5-2）**不得改默认**。

### 4.2 建议拆分的可执行子项（含文件:行号、验收、粗估）

> 粗估为工程人日量级（不含真机/提审排队与产品决策等待），供 lead 排期参考，非承诺。

| 子项 | 内容与改造点（文件:行号） | 验收（可执行命令/输出） | 粗估 |
|---|---|---|---|
| **S5-1a** 共享 TS 签名能力 + 契约 | 新建 `packages/api-client/src/pop.ts`（或 `src/pop/`）：Ed25519 密钥对生成/导入、导出裸 32 字节 base64 公钥、对 `sessionSignPayload` 同格式 `${appUserId}|${nonce}` 签名；在 `packages/api-client/src/index.ts:147-152` `ApiClientOptions` 增 `popSigner?` 注入位（小程序/Web 实现不同，**不要在 api-client 内硬编码 WebCrypto**）；`:536-561` 四方法签名增可选 `pop?: { devicePubKey, popNonce, popSignature }` 并入 body；`:519-527` 预留 `X-PoP` 头（可随 S5-1g 启用）；修正四方法返回类型（`expiresIn/scope/appUserId/nonce`）。 | 新增 `packages/api-client` 单测（Node 下用 `node:crypto` 交叉验证）：固定向量（RFC 8032 测试向量或固定种子）签名结果与 Node `verifyEd25519` 互验通过；错误签名/篡改 nonce 拒绝；`parseSession({pop})` 的 fetch mock 断言 body 含三字段。`pnpm --filter @ibd/api smoke:pop` 仍全绿。 | 1–1.5 人日 |
| **S5-1b** Web 端接入 + 自测 | `apps/web/src/pages/ParseBatch.tsx:55-70`、`apps/web/src/pages/SkillCommunity.tsx:43-73` 改用带 PoP 的会话调用；新增 Web 密钥存储（推荐 `crypto.subtle.generateKey({name:"Ed25519"}, false, ["sign"])` 非提取私钥存 IndexedDB，公钥 SPKI 导出后取裸 32 字节；`appUserId` 注意 `ParseBatch` 用 `ibd_web_uid`、`SkillCommunity` 用 `ibd_app_user_uuid` 两套键需统一或分别绑定）；`apps/web/package.json:7-14` 增 `test:pop` 脚本。 | `pnpm --filter @ibd/web test:pop` 输出：生成密钥→签名→Node 侧 `verifyEd25519` 为 true；负例 false；用该三元组打 `REQUIRE_POP=true` 的本地 API 得 200 且 JWT 含 `popKeyHash`（需 S5-1e 配合或手工 curl）。 | 1–1.5 人日 |
| **S5-1c** 小程序端接入 + 自测 | `apps/miniapp/package.json:11-21` 增 `@noble/ed25519`（或 `@noble/curves`）并记录打包体积；新建 `apps/miniapp/src/lib/pop.ts`（密钥生成、`wx.setStorageSync` 持久化、签名、裸 32 字节 base64 公钥）；`apps/miniapp/src/lib/api.ts:65-73` `apiWithSession` 调 `parseSession` 时注入三元组；`package.json` 增 `test:pop`。 | `pnpm --filter @ibd/miniapp test:pop`（Node/ts-node 下直接跑 pop.ts 核心即可，不依赖微信开发者工具）输出与 Node `verifyEd25519` 互验 true + 负例 false；`pnpm --filter @ibd/miniapp build:weapp` 通过并记录体积增量；`app.config.ts:2-7` 仍 4 页不受影响。 | 1–1.5 人日 |
| **S5-1d** App（Flutter）端接入 + 自测 | 新建 `apps/mobile/lib/core/auth/pop_signer.dart`（用已有 `cryptography: ^2.7.0` 的 `Ed25519()`：生成密钥对、私钥经 `flutter_secure_storage` 保存、对 `${appUserId}|${nonce}` UTF-8 签名、公钥裸 32 字节 base64）；改 `apps/mobile/lib/core/api/sync_api.dart:12-34`、`apps/mobile/lib/core/api/push_api.dart:13-23`、`apps/mobile/lib/core/auth/auth_session.dart:27-52` 在 body 增 `devicePubKey/popNonce/popSignature`；首次会话响应里的 `nonce`（`auth.service.ts:257`）可作为下次签名 nonce 或自生成随机 nonce；新增 `apps/mobile/test/pop_signer_test.dart`。 | `cd apps/mobile; flutter test test/pop_signer_test.dart` 输出：签名可被 Node `verifyEd25519` 以同一固定向量验过（正例）、篡改 nonce 失败（负例）；`pubspec.yaml` 无需新增依赖（若 `cryptography` 版本 API 不符再评估升级）；4 个调用点 body 含三字段的 widget/单元断言。 | 1.5–2 人日 |
| **S5-1e** 服务端契约显式化 + 端到端验签用例 | `services/api/src/auth/auth.controller.ts:59-101` 四端点 body 类型显式声明 `devicePubKey?/popNonce?/popSignature?`（或建 DTO）；`openapi.yaml` 补四端点及字段；`services/api/scripts/pop-smoke.ts` 扩展（或新增 `pop-e2e-smoke`）覆盖 `issueScopedSession` 正/负路径与 HTTP 层（可用 Nest `TestingModule` + 内存仓储，或对真实实例）：正确三元组 200 且解码 JWT 含 `popKeyHash`；无三元组/部分/坏签名 401；异钥 409；AUDIT 模式不拒。 | 新增用例全绿并进 CI `.github/workflows/ci.yml:49-51`；输出含「三端任一真实产出的三元组 → 200 + popKeyHash」；`git grep -n popNonce openapi.yaml` 命中。 | 1 人日 |
| **S5-1f** 观察模式可观测性（S5-2 的硬前置） | `services/api/src/auth/auth.service.ts:234-239`：在 `logger.warn` 之外按 `scope` 累加结构化计数（最小实现：进程内 `Map<scope, number>` + 定期日志汇总/或只读端点；若要跨实例聚合再选 Redis/日志管道）；同步把「签名失败/409」与「缺失三元组」分开计数；`services/api/src/config/env-guard.ts` 与 `.env.example`、`docker-compose.yml` 增 `REQUIRE_POP_AUDIT` 说明（不改 `REQUIRE_POP` 默认）；`docs` 记录 14 天观察起止与取数方法。 | 单测：AUDIT=true 缺三元组 → 签发成功且对应 scope 计数 +1；AUDIT 未设 → 计数不增；`REQUIRE_POP=true` 下缺失 401 不计入 would-reject；能按 scope 输出计数快照供每日取数。 | 0.5–1 人日 |
| **S5-1g**（建议**单列为安全债**，不阻塞 S5-1 的三端自测，但阻塞「身份模型完成」口径）请求级 `X-PoP` 守卫 + nonce 一次性化 | 服务端：新增守卫（在 `jwt-auth.guard.ts:20-50` 之后或合并）：读 JWT `popKeyHash` → 查 `device_pubkeys` 取 `publicKey` → `verifyEd25519(publicKey, requestSignPayload(method, path, nonce), sig)`，nonce 需一次性存储（Redis `SET NX` TTL 60s 或等价）并校验时效；`auth.service.ts:225-231` 同步对换会话 nonce 做一次性/挑战-应答（如服务端下发并缓存 nonce，用后即焚）。客户端：`packages/api-client/src/index.ts:519-527`、`apps/mobile/lib/core/api/ibd_api_client.dart:93-129` 及 `sync_api.dart`/`push_api.dart` 等所有受保护请求注入 `X-PoP`。 | 窃取 JWT 后不带 `X-PoP` 调受保护接口 → 401；带一次有效 `X-PoP` → 200；同一 `X-PoP` 第二次 → 401；换会话同一三元组重放 → 401；三端各自请求签名单测通过。 | 3–5 人日（含存储选型） |

**S5-1 关闭口径建议**：S5-1a~S5-1e 完成（三端各有一条自测命令与真实输出 + 服务端端到端验签用例）即可关闭 S5-1；S5-1f 作为 S5-2 的准入项先行或并行；S5-1g 单列（可编号 S5-5「请求级 PoP / nonce 防重放」）并写入对外口径限制。合计：S5-1a~e 约 **5.5–7.5 人日**；含 f 约 **6–8.5 人日**；含 g 约 **9–13.5 人日**。

### 4.3 S5-2 / S5-3 前置是否满足

**门禁（原文）**：
- `docs/IBDers-收尾任务树.md:130-132`：S5-1 验收「三端各有一条自测命令与输出」；S5-2「生产先开 REQUIRE_POP_AUDIT=true 观察一段时间，收集不匹配样本。验收：观察期无异常或异常已定位。前置：S5-1」；S5-3「auth.service.ts:217 默认值 false → true；同步 .env.example 与 docker-compose.yml 注释。前置：S5-1、S5-2。验收：默认值 true，冒烟与三端自测通过」。
- `docs/IBDers-收尾任务树.md:172`：「`S5-1 → S5-2 → S5-3`（三端 PoP 自测证据是 `REQUIRE_POP` 改默认的前置，B5 决策硬性要求）。」
- `docs/IBDers-remediation/B5-决策.md:27`（U5）：「**保持 `false`**，新增 `REQUIRE_POP_AUDIT=true`（只记录「本应被拒」的请求，不真拒），观察 2 周后再评估切默认。」；`:43`（硬约束 1）：「**S2 的⑥不得在本批把 `REQUIRE_POP` 改成默认 `true`**，除非实施者在报告里贴出「App / 小程序 / Web 三端 PoP 签名自测通过」的证据。」
- `services/api/src/auth/auth.service.ts:220`：「切换前必须 REQUIRE_POP_AUDIT 观察满 2 周且计数归零。」；`B5.md:751-759` 前置清单：14 天 would-reject 计数为 0（按 scope）、回滚预案等。

**逐项对照现状**：

| 门禁条件 | 现状 | 是否满足 |
|---|---|---|
| 三端 PoP 自测通过（S5-1） | 0/3 端有实现；唯一冒烟是服务端离线单测 | **否** |
| `REQUIRE_POP_AUDIT=true` 已上线并连续观察满 14 天（S5-2） | 代码默认 `auditPop=false`（需显式 env）；`.env.example`/`docker-compose.yml` 无该键；无部署证据、无观察起止记录 | **否**（且 S5-2 前置 S5-1 未满足，尚不能启动） |
| would-reject 计数按 scope 归零 | **没有计数器**，只有 `logger.warn`；无法给出计数，更无法证明归零；签名不匹配/409 不在审计分支内 | **否（不可度量）** |
| 异常已定位 | 无观察样本 | **否** |

**结论**：当前唯一合规状态是**保持 `REQUIRE_POP` 默认 `false`**（`auth.service.ts:217` 现状即如此），**不得**改默认值、不得在 env-guard 加生产强制、不得把 `REQUIRE_POP_AUDIT` 宣传为已灰度或已计数。S5-2 待 S5-1 关闭且 S5-1f 计数能力就绪后再启动；S5-3 待 S5-1 + S5-2 均完成（观察满 2 周 + 计数归零 + 三端自测通过）后，才可按任务树修改 `auth.service.ts:217` 默认值并同步 `.env.example`、`docker-compose.yml` 注释；届时 `e2e-backup-ai.mjs:28,68` 需先补三元组。

**对外口径建议（S7-1 可引用）**：可以说「短会话签发已支持 Ed25519 设备持有证明（可选），验签与抢注 409 已修复并有服务端冒烟」；不能说「三端 PoP 已就绪」「身份模型已完成」「令牌不可盗用」「REQUIRE_POP 已默认开启」。

---

## 5. 本次调查的证据与可复现命令

| # | 命令 / 动作 | 结果摘要 |
|---|---|---|
| E1 | `git rev-parse HEAD; git branch --show-current` | `b8aac0580f5d469e4c0c1695066570c8ea3e59d9` / `main` |
| E2 | `pnpm --filter @ibd/api smoke:pop`（workdir=仓库根） | 退出正常，输出 `ok: true` 及 16 项断言全为预期值（§3 完整 JSON） |
| E3 | 内联探针 `node -r ts-node/register/transpile-only -e <脚本>`（workdir=`services/api`） | 结果见 §1.3 表：正例 JWT 含 `popKeyHash`；响应 nonce ≠ 被签 nonce；同三元组重放/跨 scope 均再签发成功；默认无三元组可签发；`REQUIRE_POP=true` 缺失/部分/坏签名 401、异钥 409；AUDIT 模式 warn 后仍签发 |
| E4 | grep `X-PoP|x-pop|popKeyHash|requestSignPayload|REQUIRE_POP|popNonce|popSignature|devicePubKey|newNonce|sessionSignPayload|verifyEd25519|publicKeyFingerprint|normalizeEd25519PublicKey|device_pubkeys|devicePubKeys`（全仓，排除 node_modules） | `services/api/src` 内 `X-PoP` 仅注释；`requestSignPayload` 仅定义；`REQUIRE_POP_AUDIT` 仅 `auth.service.ts:221,236`；`newNonce` 仅 `auth.service.ts:257`（+ pop-smoke）；客户端目录 0 命中 |
| E5 | grep `Ed25519|ed25519|popNonce|popSignature|devicePubKey|popKeyHash|X-PoP|REQUIRE_POP|sessionSignPayload|pop_|PoP` 于 `apps/mobile/lib`、`apps/mobile/test`、`apps/web`、`apps/miniapp`、`packages/api-client/src/index.ts` | 各目录均 **0 命中**（`apps/mobile/lib` 的 `cryptography` 仅 `backup_crypto.dart:5,15` 的 AES-GCM） |
| E6 | grep `ValidationPipe|class-validator|whitelist|useGlobalPipes|useGlobalInterceptors` 于 `services/api/src` | 0 命中 |
| E7 | grep `REQUIRE_POP|POP` 于 `.env.example`、`docker-compose.yml`、`services/api/src/config/env-guard.ts` | 均 0 命中 |
| E8 | grep `prometheus|metrics|Metrics|StatsD|opentelemetry|auditPop|would reject` 于 `services/api/src` | 仅 `auth.service.ts:221,234,236` 三处 |
| E9 | grep `auth/|/auth|session` 于 `openapi.yaml` | 0 命中 |
| E10 | grep `ed25519|Ed25519|noble|tweetnacl` 于 `apps/web`、`apps/miniapp`、`apps/mobile` | 均 0 命中 |
| E11 | `apps/mobile` 全目录 `/api/v1/auth/` | 7 处：`sync_api.dart:14,26`、`push_api.dart:15`、`auth_session.dart:32,74,100,127`；无 community-session |

**只读声明**：本次未修改任何源码、配置、迁移或测试；未执行 git commit/push；未连接/写入数据库（E3 使用内存假仓储，E2 为纯内存脚本）。调查时 `git status --porcelain` 显示 `apps/mobile` 下若干**他人并行**的未提交改动（如 `lib/features/analysis/*.dart`、`lib/features/lab/lab_entry_page.dart`、`test/encounter_page_test.dart` 等），非本次产生；本次阅读的 `pubspec.yaml`、`lib/core/api/sync_api.dart`、`push_api.dart`、`auth_session.dart`、`ibd_api_client.dart` 均不在改动列表中。本文档是本次唯一写入的文件。

