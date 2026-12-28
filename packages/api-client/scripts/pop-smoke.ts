/**
 * S5-1a 共享 TS PoP 签名与客户端契约冒烟（零测试框架依赖，ts-node 运行）。
 *
 * 运行：pnpm --filter @ibd/api-client test:pop
 * 覆盖：RFC 8032 固定向量、node:crypto 交叉验签、篡改/错钥/错签拒绝、
 *       会话三元组格式与载荷、X-PoP 头格式与 pathname 归一化、
 *       四会话方法 body 合并（带/不带 pop）与返回字段、request 级动态 X-PoP、
 *       nextNonce 契约、种子导入/随机生成/防外部改写、异步 PopSigner 兼容。
 */
import { createPublicKey, verify as nodeCryptoVerify } from "node:crypto";
import {
  createClient,
  createEd25519PopSigner,
  createPopHeader,
  createSessionProof,
  exportEd25519PublicKey,
  generateEd25519KeyPair,
  popRequestPath,
  type IbdApiClient,
  type PopSigner,
  type SessionResponse,
} from "../src/index";
import { verifyEd25519 } from "../../../services/api/src/auth/device-pop";

let passed = 0;
const failed: string[] = [];
function check(name: string, condition: boolean, detail?: unknown): void {
  if (condition) {
    passed += 1;
    console.log(`  PASS  ${name}`);
  } else {
    failed.push(name);
    console.error(`  FAIL  ${name}${detail === undefined ? "" : ` :: ${JSON.stringify(detail)}`}`);
  }
}
function section(title: string): void {
  console.log(`\n[${title}]`);
}

// ---------- Node 侧独立验签（不经过任何被测实现） ----------
const ED25519_SPKI_PREFIX = Buffer.from("302a300506032b6570032100", "hex");
function nodeVerifyEd25519(publicKeyB64: string, data: string, signatureB64: string): boolean {
  try {
    const raw = Buffer.from(publicKeyB64, "base64");
    if (raw.length !== 32) return false;
    const key = createPublicKey({
      key: Buffer.concat([ED25519_SPKI_PREFIX, raw]),
      format: "der",
      type: "spki",
    });
    return nodeCryptoVerify(
      null,
      Buffer.from(data, "utf8"),
      key,
      Buffer.from(signatureB64, "base64"),
    );
  } catch {
    return false;
  }
}
function b64(hex: string): string {
  return Buffer.from(hex, "hex").toString("base64");
}
function tamperBase64Signature(sigB64: string): string {
  const buf = Buffer.from(sigB64, "base64");
  const out = Buffer.from(buf);
  out[0] = out[0] ^ 0x01;
  return out.toString("base64");
}

// ---------- 桩 fetch：记录每次调用的 method / url / headers / body ----------
interface RecordedCall {
  url: string;
  method: string;
  headers: Record<string, string>;
  body: unknown;
}
function makeStub(responder: (call: RecordedCall) => unknown): {
  calls: RecordedCall[];
  fetchImpl: typeof fetch;
} {
  const calls: RecordedCall[] = [];
  const fetchImpl = async (input: RequestInfo | URL, init?: RequestInit): Promise<Response> => {
    const url =
      typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
    const method = init?.method ?? "GET";
    const headers: Record<string, string> = {};
    const rawHeaders = init?.headers;
    if (rawHeaders && !Array.isArray(rawHeaders) && !(rawHeaders instanceof Headers)) {
      for (const [key, value] of Object.entries(rawHeaders as Record<string, string>)) {
        headers[key] = String(value);
      }
    }
    const body = typeof init?.body === "string" ? JSON.parse(init.body) : undefined;
    const call: RecordedCall = { url, method, headers, body };
    calls.push(call);
    const payload = responder(call);
    return new Response(JSON.stringify(payload), {
      status: 200,
      headers: { "content-type": "application/json" },
    });
  };
  return { calls, fetchImpl: fetchImpl as unknown as typeof fetch };
}
function headerValue(call: RecordedCall, name: string): string | undefined {
  const hit = Object.keys(call.headers).find((k) => k.toLowerCase() === name.toLowerCase());
  return hit === undefined ? undefined : call.headers[hit];
}
function parsePopHeader(value: string): { nonce: string; signature: string } | null {
  const dot = value.indexOf(".");
  if (dot <= 0) return null;
  return { nonce: value.slice(0, dot), signature: value.slice(dot + 1) };
}

async function main(): Promise<void> {
  // =========================================================================
  section("1. RFC 8032 固定向量（TEST 1 空消息 + TEST 2 单字节 0x72）");
  // RFC 8032 §7.1 TEST 1
  const RFC_SEED_1 = "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60";
  const RFC_PUB_1 = "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a";
  const RFC_SIG_1 =
    "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b";
  // RFC 8032 §7.1 TEST 2（消息 0x72 → UTF-8 字符串 "r"）
  const RFC_SEED_2 = "4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb";
  const RFC_PUB_2 = "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c";
  const RFC_SIG_2 =
    "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00";

  const rfcSeed1 = new Uint8Array(Buffer.from(RFC_SEED_1, "hex"));
  const rfcSigner1 = createEd25519PopSigner(rfcSeed1);
  const rfcPub1 = await rfcSigner1.publicKeyB64();
  check("TEST1 公钥 = RFC 8032 期望（裸 32B base64，44 字符）", rfcPub1 === b64(RFC_PUB_1), {
    got: rfcPub1,
    expected: b64(RFC_PUB_1),
  });
  check(
    "TEST1 公钥格式：44 字符且解码为 32 字节",
    rfcPub1.length === 44 && Buffer.from(rfcPub1, "base64").length === 32,
  );
  const rfcSig1 = await rfcSigner1.sign("");
  check("TEST1 空消息签名 = RFC 8032 期望", rfcSig1 === b64(RFC_SIG_1), {
    got: rfcSig1,
    expected: b64(RFC_SIG_1),
  });
  check(
    "TEST1 签名格式：88 字符且解码为 64 字节",
    rfcSig1.length === 88 && Buffer.from(rfcSig1, "base64").length === 64,
  );
  check("TEST1 node:crypto 独立验签 true", nodeVerifyEd25519(b64(RFC_PUB_1), "", rfcSig1));
  check(
    "TEST1 服务端 verifyEd25519（node:crypto）验签 true",
    verifyEd25519(b64(RFC_PUB_1), "", rfcSig1),
  );
  check(
    "TEST1 篡改后的签名 node:crypto 验签 false",
    nodeVerifyEd25519(b64(RFC_PUB_1), "", tamperBase64Signature(rfcSig1)) === false,
  );
  check("TEST1 篡改消息后验证 false", verifyEd25519(b64(RFC_PUB_1), "x", rfcSig1) === false);
  check("TEST1 错误公钥验证 false", verifyEd25519(b64(RFC_PUB_2), "", rfcSig1) === false);

  const rfcSigner2 = createEd25519PopSigner(new Uint8Array(Buffer.from(RFC_SEED_2, "hex")));
  check("TEST2 公钥 = RFC 8032 期望", (await rfcSigner2.publicKeyB64()) === b64(RFC_PUB_2));
  const rfcSig2 = await rfcSigner2.sign("r");
  check("TEST2 消息 0x72 签名 = RFC 8032 期望", rfcSig2 === b64(RFC_SIG_2), { got: rfcSig2 });
  check("TEST2 node:crypto 独立验签 true", nodeVerifyEd25519(b64(RFC_PUB_2), "r", rfcSig2));
  check("TEST2 服务端 verifyEd25519 验签 true", verifyEd25519(b64(RFC_PUB_2), "r", rfcSig2));
  check("TEST2 篡改消息为 r2 → false", verifyEd25519(b64(RFC_PUB_2), "r2", rfcSig2) === false);

  // =========================================================================
  section("2. 辅助函数：exportEd25519PublicKey / generateEd25519KeyPair / 种子边界");
  check(
    "exportEd25519PublicKey(seed) = RFC TEST1 公钥",
    exportEd25519PublicKey(rfcSeed1) === b64(RFC_PUB_1),
  );
  const pair = generateEd25519KeyPair(new Uint8Array(Buffer.from(RFC_SEED_2, "hex")));
  check(
    "generateEd25519KeyPair: 私钥=种子 32B，公钥=32B 且匹配",
    pair.privateKey.length === 32 &&
      pair.publicKey.length === 32 &&
      Buffer.from(pair.publicKey).toString("hex") === RFC_PUB_2,
  );
  let lengthRejected = false;
  try {
    createEd25519PopSigner(new Uint8Array(31));
  } catch (err) {
    lengthRejected = err instanceof RangeError;
  }
  check("31 字节种子被拒绝（RangeError）", lengthRejected);
  const mutableSeed = new Uint8Array(Buffer.from(RFC_SEED_1, "hex"));
  const copiedSigner = createEd25519PopSigner(mutableSeed);
  mutableSeed[0] = mutableSeed[0] ^ 0xff;
  check(
    "创建后改写外部种子不影响 signer 公钥",
    (await copiedSigner.publicKeyB64()) === b64(RFC_PUB_1),
  );
  check("创建后改写外部种子不影响 signer 签名", (await copiedSigner.sign("")) === b64(RFC_SIG_1));
  const randomA = createEd25519PopSigner();
  const randomB = createEd25519PopSigner();
  const randomAPub = await randomA.publicKeyB64();
  const randomBPub = await randomB.publicKeyB64();
  check(
    "无种子创建：两把随机公钥各为 32B 裸公钥 base64 且互不相同",
    Buffer.from(randomAPub, "base64").length === 32 &&
      Buffer.from(randomBPub, "base64").length === 32 &&
      randomAPub !== randomBPub,
  );
  const randomSig = await randomA.sign("u-random|nonce-123");
  check(
    "随机密钥对的自签名可被服务端 verifyEd25519 验证",
    verifyEd25519(randomAPub, "u-random|nonce-123", randomSig) &&
      nodeVerifyEd25519(randomAPub, "u-random|nonce-123", randomSig),
  );
  check(
    "随机密钥对的签名不被另一把公钥验证",
    verifyEd25519(randomBPub, "u-random|nonce-123", randomSig) === false,
  );

  // =========================================================================
  section("3. nextNonce 契约（16 字节随机 → 22 字符 base64url 无填充）");
  const seenNonces = new Set<string>();
  let allNonceFormatOk = true;
  for (let i = 0; i < 64; i += 1) {
    const n = await randomA.nextNonce();
    if (typeof n !== "string" || !/^[A-Za-z0-9_-]{22}$/.test(n)) allNonceFormatOk = false;
    seenNonces.add(n);
  }
  check("nextNonce 连续 64 次：长度 22、字符集 [A-Za-z0-9_-]、无填充", allNonceFormatOk);
  check("nextNonce 连续 64 次互不相同（一次性随机）", seenNonces.size === 64, {
    unique: seenNonces.size,
  });
  const nonce1 = await rfcSigner1.nextNonce();
  const nonce2 = await rfcSigner1.nextNonce();
  check("同一 signer 两次 nextNonce 不同", nonce1 !== nonce2, { nonce1, nonce2 });
  check(
    "nextNonce 解码后为 16 字节随机数",
    Buffer.from(nonce1, "base64url").length === 16 &&
      Buffer.from(nonce2, "base64url").length === 16,
  );
  console.log(`  INFO  nextNonce 示例：${nonce1}（${nonce1.length} 字符）`);

  // =========================================================================
  section("4. createSessionProof：三元组格式、载荷 `appUserId|popNonce`、负例");
  const SECRET_PAYLOAD = "u1|fixed-nonce";
  const proof = await createSessionProof(rfcSigner1, "u1", "fixed-nonce");
  const proofKeys = Object.keys(proof).sort();
  check(
    "三元组仅含 devicePubKey/popNonce/popSignature 三字段",
    JSON.stringify(proofKeys) === JSON.stringify(["devicePubKey", "popNonce", "popSignature"]),
    proofKeys,
  );
  check(
    "devicePubKey = 裸 32B 公钥 standard base64（44 字符）",
    proof.devicePubKey === b64(RFC_PUB_1) &&
      Buffer.from(proof.devicePubKey, "base64").length === 32,
  );
  check("popNonce 使用调用方传入的 nonce（不消耗随机 nonce）", proof.popNonce === "fixed-nonce");
  check(
    "popSignature = 64B standard base64（88 字符）",
    proof.popSignature.length === 88 && Buffer.from(proof.popSignature, "base64").length === 64,
  );
  check(
    "服务端 verifyEd25519 验证 `u1|fixed-nonce` true",
    verifyEd25519(proof.devicePubKey, SECRET_PAYLOAD, proof.popSignature),
  );
  check(
    "node:crypto 独立验证 `u1|fixed-nonce` true",
    nodeVerifyEd25519(proof.devicePubKey, SECRET_PAYLOAD, proof.popSignature),
  );
  check(
    "篡改 nonce（u1|fixed-noncX）→ false",
    verifyEd25519(proof.devicePubKey, "u1|fixed-noncX", proof.popSignature) === false,
  );
  check(
    "篡改 appUserId（u2|fixed-nonce）→ false",
    verifyEd25519(proof.devicePubKey, "u2|fixed-nonce", proof.popSignature) === false,
  );
  check(
    "错误公钥（另一把 RFC 公钥）→ false",
    verifyEd25519(b64(RFC_PUB_2), SECRET_PAYLOAD, proof.popSignature) === false,
  );
  check(
    "错误签名（翻转账签位）→ false",
    verifyEd25519(proof.devicePubKey, SECRET_PAYLOAD, tamperBase64Signature(proof.popSignature)) ===
      false,
  );
  check(
    "错误签名（截断）→ false",
    verifyEd25519(proof.devicePubKey, SECRET_PAYLOAD, proof.popSignature.slice(0, -4)) === false,
  );
  check("空签名 → false", verifyEd25519(proof.devicePubKey, SECRET_PAYLOAD, "") === false);
  const autoProof = await createSessionProof(rfcSigner1, "u-auto");
  check(
    "未给 nonce：createSessionProof 自动调用 nextNonce（22 字符 base64url）",
    /^[A-Za-z0-9_-]{22}$/.test(autoProof.popNonce),
    { popNonce: autoProof.popNonce },
  );
  check(
    "未给 nonce：签名为 `u-auto|<popNonce>` 且可验",
    verifyEd25519(autoProof.devicePubKey, `u-auto|${autoProof.popNonce}`, autoProof.popSignature),
  );
  // 异步 PopSigner（模拟 Web/小程序异步实现）也必须被 await 正确消费
  const asyncSigner: PopSigner = {
    publicKeyB64: async () => rfcPub1,
    sign: async (data: string) => String(await rfcSigner1.sign(data)),
    nextNonce: async () => "async-supplied-nonce",
  };
  const asyncProof = await createSessionProof(asyncSigner, "u-async");
  check(
    "异步 PopSigner：createSessionProof 等待 nextNonce/publicKey/sign",
    asyncProof.popNonce === "async-supplied-nonce" &&
      asyncProof.devicePubKey === rfcPub1 &&
      verifyEd25519(rfcPub1, "u-async|async-supplied-nonce", asyncProof.popSignature),
  );

  // =========================================================================
  section("5. popRequestPath 与 createPopHeader（请求级 X-PoP）");
  check("无 query/hash：原样返回", popRequestPath("/api/v1/sync/data") === "/api/v1/sync/data");
  check(
    "去掉 ?query",
    popRequestPath("/api/v1/sync/data?from=2026-01-01&limit=10") === "/api/v1/sync/data",
  );
  check("去掉 #hash", popRequestPath("/api/v1/sync/data#section") === "/api/v1/sync/data");
  check(
    "?query 在 #hash 前：整体去掉",
    popRequestPath("/api/v1/sync/data?a=1#frag") === "/api/v1/sync/data",
  );
  check(
    "#hash 在 ?query 前：整体去掉",
    popRequestPath("/api/v1/sync/data#frag?a=1") === "/api/v1/sync/data",
  );
  const REQ_NONCE = "fixed-req-nonce";
  const header = await createPopHeader(rfcSigner1, "get", "/api/v1/x", REQ_NONCE);
  check(
    "createPopHeader 仅返回 X-PoP 一个头键",
    JSON.stringify(Object.keys(header)) === JSON.stringify(["X-PoP"]),
    Object.keys(header),
  );
  const headerValueStr = header["X-PoP"];
  const parsedHeader = parsePopHeader(headerValueStr);
  check(
    "X-PoP 值格式为 `<nonce>.<signatureBase64>`",
    parsedHeader !== null &&
      parsedHeader.nonce === REQ_NONCE &&
      parsedHeader.signature === headerValueStr.slice(REQ_NONCE.length + 1),
  );
  check(
    "X-PoP 签名解码为 64 字节",
    parsedHeader !== null && Buffer.from(parsedHeader.signature, "base64").length === 64,
  );
  check(
    "X-PoP 签名载荷为 `GET|/api/v1/x|fixed-req-nonce`（方法大写、大写方法输入同样成立）",
    parsedHeader !== null &&
      verifyEd25519(rfcPub1, `GET|/api/v1/x|${REQ_NONCE}`, parsedHeader.signature) &&
      nodeVerifyEd25519(rfcPub1, `GET|/api/v1/x|${REQ_NONCE}`, parsedHeader.signature),
  );
  check(
    "X-PoP 不可用原方法小写载荷验证（`get|/api/v1/x|...` → false）",
    parsedHeader !== null &&
      verifyEd25519(rfcPub1, `get|/api/v1/x|${REQ_NONCE}`, parsedHeader.signature) === false,
  );
  check(
    "X-PoP 错误路径载荷 → false",
    parsedHeader !== null &&
      verifyEd25519(rfcPub1, `GET|/api/v1/y|${REQ_NONCE}`, parsedHeader.signature) === false,
  );
  const queryHeader = await createPopHeader(rfcSigner1, "GET", "/api/v1/x?foo=bar#frag", REQ_NONCE);
  check(
    "带 ?query#hash 的路径：签名与无 query 路径完全一致",
    queryHeader["X-PoP"] === headerValueStr,
  );
  const autoHeader = await createPopHeader(rfcSigner1, "delete", "/api/v1/items/1?force=1");
  const autoParsed = parsePopHeader(autoHeader["X-PoP"]);
  check(
    "未给 nonce：createPopHeader 自动生成 22 字符 base64url nonce",
    autoParsed !== null && /^[A-Za-z0-9_-]{22}$/.test(autoParsed.nonce),
  );
  check(
    "未给 nonce：`DELETE|/api/v1/items/1|<nonce>` 可验",
    autoParsed !== null &&
      verifyEd25519(rfcPub1, `DELETE|/api/v1/items/1|${autoParsed.nonce}`, autoParsed.signature),
  );
  const asyncHeader = await createPopHeader(
    asyncSigner,
    "POST",
    "/api/v1/x?q=1",
    "async-req-nonce",
  );
  check(
    "异步 PopSigner：createPopHeader 正常产出可验 X-PoP",
    verifyEd25519(
      rfcPub1,
      "POST|/api/v1/x|async-req-nonce",
      asyncHeader["X-PoP"].split(".")[1] ?? "",
    ),
  );

  // =========================================================================
  section("6. IbdApiClient 四会话方法：body 合并、向后兼容、SessionResponse 字段");
  const scopeByEndpoint: Record<string, string> = {
    "/api/v1/auth/parse-session": "parse",
    "/api/v1/auth/sync-session": "sync",
    "/api/v1/auth/push-session": "push",
    "/api/v1/auth/community-session": "community",
  };
  const sessionStub = makeStub((call) => {
    const pathname = call.url.replace("http://stub.local", "");
    return {
      accessToken: `access-token-for-${scopeByEndpoint[pathname]}`,
      expiresIn: "900s",
      tokenType: "Bearer",
      scope: scopeByEndpoint[pathname],
      appUserId: "u-client",
      nonce: `server-nonce-${scopeByEndpoint[pathname]}`,
    };
  });
  const client: IbdApiClient = createClient({
    baseUrl: "http://stub.local",
    appUserId: "u-client",
    fetchImpl: sessionStub.fetchImpl,
  });
  check("未注入 popSigner 时 client.popSigner === null", client.popSigner === null);
  const sessionMethods = [
    ["parseSession", "/api/v1/auth/parse-session", "parse"],
    ["syncSession", "/api/v1/auth/sync-session", "sync"],
    ["pushSession", "/api/v1/auth/push-session", "push"],
    ["communitySession", "/api/v1/auth/community-session", "community"],
  ] as const;
  for (const [method, endpoint, scope] of sessionMethods) {
    // --- 带 pop：三字段并入 body ---
    const beforeWithPop = sessionStub.calls.length;
    const withPop: SessionResponse = await client[method](proof);
    const callWithPop = sessionStub.calls[beforeWithPop];
    check(
      `${method}(proof)：POST ${endpoint}`,
      callWithPop !== undefined &&
        callWithPop.method === "POST" &&
        callWithPop.url === `http://stub.local${endpoint}`,
      callWithPop,
    );
    const expectedBody = {
      appUserId: "u-client",
      devicePubKey: proof.devicePubKey,
      popNonce: proof.popNonce,
      popSignature: proof.popSignature,
    };
    check(
      `${method}(proof)：body 含 appUserId + 三字段且仅这四个键`,
      callWithPop !== undefined &&
        JSON.stringify(callWithPop.body) === JSON.stringify(expectedBody),
      callWithPop?.body,
    );
    check(
      `${method}(proof)：content-type=application/json，无 token 时不带 authorization/X-PoP`,
      callWithPop !== undefined &&
        headerValue(callWithPop, "content-type") === "application/json" &&
        headerValue(callWithPop, "authorization") === undefined &&
        headerValue(callWithPop, "X-PoP") === undefined,
      callWithPop?.headers,
    );
    check(
      `${method}(proof)：返回 SessionResponse 可读取 accessToken/expiresIn/tokenType/scope/appUserId/nonce`,
      withPop.accessToken === `access-token-for-${scope}` &&
        withPop.expiresIn === "900s" &&
        withPop.tokenType === "Bearer" &&
        withPop.scope === scope &&
        withPop.appUserId === "u-client" &&
        withPop.nonce === `server-nonce-${scope}`,
      withPop,
    );
    // --- 不带 pop：与旧行为一致，body 仅 { appUserId } ---
    const beforeNoPop = sessionStub.calls.length;
    const withoutPop: SessionResponse = await client[method]();
    const callNoPop = sessionStub.calls[beforeNoPop];
    const noPopBody = (callNoPop?.body ?? {}) as Record<string, unknown>;
    check(
      `${method}()：不传 pop 时 body 仅 { appUserId }，不含三字段`,
      callNoPop !== undefined &&
        JSON.stringify(noPopBody) === JSON.stringify({ appUserId: "u-client" }) &&
        !("devicePubKey" in noPopBody) &&
        !("popNonce" in noPopBody) &&
        !("popSignature" in noPopBody),
      noPopBody,
    );
    check(
      `${method}()：返回仍含 accessToken 与可选字段`,
      withoutPop.accessToken === `access-token-for-${scope}` &&
        withoutPop.scope === scope &&
        withoutPop.appUserId === "u-client" &&
        withoutPop.nonce === `server-nonce-${scope}`,
    );
  }

  // =========================================================================
  section("7. request() 级动态 X-PoP：仅 accessToken + popSigner 同时存在");
  const reqStub = makeStub((call) => {
    if (call.method === "GET") return [];
    return { skillId: "s1", versionId: "v1", version: "1.0.0", created: true };
  });
  const reqSigner = createEd25519PopSigner(new Uint8Array(Buffer.from(RFC_SEED_2, "hex")));
  const reqPub = await reqSigner.publicKeyB64();
  const reqClient: IbdApiClient = createClient({
    baseUrl: "http://stub.local",
    appUserId: "u-client",
    fetchImpl: reqStub.fetchImpl,
  });

  // 7.1 有 popSigner、无 token → 不加 X-PoP、不加 authorization
  reqClient.setPopSigner(reqSigner);
  check(
    "setPopSigner(signer) 后 client.popSigner 为注入的 signer",
    reqClient.popSigner === reqSigner,
  );
  const beforeNoToken = reqStub.calls.length;
  await reqClient.publishCommunitySkill({});
  const callNoToken = reqStub.calls[beforeNoToken];
  check(
    "无 token（即使有 popSigner）：不带 X-PoP 与 authorization",
    callNoToken !== undefined &&
      headerValue(callNoToken, "X-PoP") === undefined &&
      headerValue(callNoToken, "authorization") === undefined,
    callNoToken?.headers,
  );
  check(
    "无 token：仍保留 content-type 与 body 原样",
    callNoToken !== undefined &&
      headerValue(callNoToken, "content-type") === "application/json" &&
      JSON.stringify(callNoToken.body) === JSON.stringify({ skill: {} }),
    callNoToken,
  );

  // 7.2 有 token、无 popSigner → 只有 authorization，无 X-PoP（向后兼容）
  reqClient.setToken("jwt-token-1");
  reqClient.setPopSigner(null);
  check("setPopSigner(null) 后 client.popSigner === null", reqClient.popSigner === null);
  const beforeTokenOnly = reqStub.calls.length;
  await reqClient.publishCommunitySkill({ a: 1 });
  const callTokenOnly = reqStub.calls[beforeTokenOnly];
  check(
    "有 token 无 popSigner：带 authorization 但不带 X-PoP",
    callTokenOnly !== undefined &&
      headerValue(callTokenOnly, "authorization") === "Bearer jwt-token-1" &&
      headerValue(callTokenOnly, "X-PoP") === undefined,
    callTokenOnly?.headers,
  );

  // 7.3 有 token + 构造器注入 popSigner → 每次请求动态生成可验证 X-PoP
  const fullStub = makeStub((call) => {
    if (call.method === "GET") return [];
    return { skillId: "s1", versionId: "v1", version: "1.0.0", created: true };
  });
  const fullClient: IbdApiClient = createClient({
    baseUrl: "http://stub.local",
    appUserId: "u-client",
    accessToken: "jwt-token-2",
    popSigner: reqSigner,
    fetchImpl: fullStub.fetchImpl,
  });
  check("构造器 opts.popSigner 注入后可读取", fullClient.popSigner === reqSigner);
  const published = await fullClient.publishCommunitySkill({ name: "demo" });
  check(
    "publishCommunitySkill 正常返回业务结果",
    published.skillId === "s1" && published.created === true,
  );
  const call1 = fullStub.calls[0];
  check(
    "publishCommunitySkill：POST /api/v1/skill-community/skills",
    call1 !== undefined &&
      call1.method === "POST" &&
      call1.url === "http://stub.local/api/v1/skill-community/skills",
    call1,
  );
  check(
    "有 token + popSigner：带 authorization 与 content-type",
    call1 !== undefined &&
      headerValue(call1, "authorization") === "Bearer jwt-token-2" &&
      headerValue(call1, "content-type") === "application/json",
    call1?.headers,
  );
  const pop1Raw = call1 === undefined ? undefined : headerValue(call1, "X-PoP");
  const pop1 = pop1Raw === undefined ? null : parsePopHeader(pop1Raw);
  check(
    "request 级 X-PoP 头存在且格式 `<nonce>.<sig>`，nonce 为 22 字符 base64url",
    pop1 !== null &&
      pop1Raw === `${pop1.nonce}.${pop1.signature}` &&
      /^[A-Za-z0-9_-]{22}$/.test(pop1.nonce),
    pop1Raw,
  );
  check(
    "request 级 X-PoP 签名载荷 `POST|/api/v1/skill-community/skills|<nonce>`：verifyEd25519 true",
    pop1 !== null &&
      verifyEd25519(reqPub, `POST|/api/v1/skill-community/skills|${pop1.nonce}`, pop1.signature),
    pop1,
  );
  check(
    "request 级 X-PoP 签名：node:crypto 独立验签 true",
    pop1 !== null &&
      nodeVerifyEd25519(
        reqPub,
        `POST|/api/v1/skill-community/skills|${pop1.nonce}`,
        pop1.signature,
      ),
  );
  check(
    "request 级 X-PoP 不可用错误路径载荷验证",
    pop1 !== null &&
      verifyEd25519(
        reqPub,
        `POST|/api/v1/skill-community/skills?x=1|${pop1.nonce}`,
        pop1.signature,
      ) === false,
  );
  check(
    "request 级 body 仍为原业务负载 { skill: { name: 'demo' } }",
    call1 !== undefined &&
      JSON.stringify(call1.body) === JSON.stringify({ skill: { name: "demo" } }),
    call1?.body,
  );

  // 7.4 第二次请求：动态生成新 nonce，不复用
  await fullClient.publishCommunitySkill({ name: "demo-2" });
  const call2 = fullStub.calls[1];
  const pop2Raw = call2 === undefined ? undefined : headerValue(call2, "X-PoP");
  const pop2 = pop2Raw === undefined ? null : parsePopHeader(pop2Raw);
  check(
    "连续两次请求：X-PoP 不同且 nonce 为新值",
    pop1 !== null && pop2 !== null && pop2Raw !== pop1Raw && pop2.nonce !== pop1.nonce,
  );
  check(
    "第二次请求 X-PoP 同样可验",
    pop2 !== null &&
      verifyEd25519(reqPub, `POST|/api/v1/skill-community/skills|${pop2.nonce}`, pop2.signature),
  );

  // 7.5 带 query 的 GET：签名只看 pathname，不含 ?q=...
  await fullClient.searchCommunitySkills("克罗恩 & 测试");
  const call3 = fullStub.calls[2];
  const pop3Raw = call3 === undefined ? undefined : headerValue(call3, "X-PoP");
  const pop3 = pop3Raw === undefined ? null : parsePopHeader(pop3Raw);
  check(
    "带 query 的 GET 请求：URL 保留 ?q= 编码",
    call3 !== undefined &&
      call3.method === "GET" &&
      call3.url ===
        "http://stub.local/api/v1/skill-community/skills?q=%E5%85%8B%E7%BD%97%E6%81%A9%20%26%20%E6%B5%8B%E8%AF%95",
    call3?.url,
  );
  check(
    "带 query 的 GET 请求：X-PoP 载荷 `GET|/api/v1/skill-community/skills|<nonce>`（去 query）可验",
    pop3 !== null &&
      verifyEd25519(reqPub, `GET|/api/v1/skill-community/skills|${pop3.nonce}`, pop3.signature),
    { pop: pop3 },
  );
  check(
    "带 query 的 GET 请求：若错误包含 ?q= 则验签失败（反向证明已剥离）",
    pop3 !== null &&
      verifyEd25519(
        reqPub,
        `GET|/api/v1/skill-community/skills?q=${encodeURIComponent("克罗恩 & 测试")}|${pop3.nonce}`,
        pop3.signature,
      ) === false,
  );
  check(
    "带 query 的 GET 请求：无 body 时仍带 authorization 与 X-PoP",
    call3 !== undefined &&
      headerValue(call3, "authorization") === "Bearer jwt-token-2" &&
      pop3 !== null &&
      pop3Raw === `${pop3.nonce}.${pop3.signature}`,
  );

  // 7.6 setToken(null) 后即使仍有 popSigner 也不加 X-PoP
  fullClient.setToken(null);
  await fullClient.publishCommunitySkill({});
  const call4 = fullStub.calls[3];
  check(
    "setToken(null) 后：不带 authorization 与 X-PoP",
    call4 !== undefined &&
      headerValue(call4, "authorization") === undefined &&
      headerValue(call4, "X-PoP") === undefined,
    call4?.headers,
  );

  // 7.7 纯异步 PopSigner 也能被 request() 正确 await
  const asyncStub = makeStub(() => ({
    skillId: "s2",
    versionId: "v2",
    version: "2.0.0",
    created: true,
  }));
  let signCalls = 0;
  const asyncReqSigner: PopSigner = {
    publicKeyB64: async () => reqPub,
    sign: async (data: string) => {
      signCalls += 1;
      return String(await reqSigner.sign(data));
    },
    nextNonce: async () => `async-req-nonce-${signCalls + 1}`,
  };
  const asyncClient = createClient({
    baseUrl: "http://stub.local",
    appUserId: "u-client",
    fetchImpl: asyncStub.fetchImpl,
  });
  asyncClient.setToken("jwt-token-async");
  asyncClient.setPopSigner(asyncReqSigner);
  await asyncClient.publishCommunitySkill({});
  const asyncCall = asyncStub.calls[0];
  const asyncPopRaw = asyncCall === undefined ? undefined : headerValue(asyncCall, "X-PoP");
  check(
    "异步 PopSigner：request 等待 nextNonce/sign 后带可验 X-PoP（`POST|/api/v1/skill-community/skills|async-req-nonce-1`）",
    asyncPopRaw !== undefined &&
      asyncPopRaw ===
        `async-req-nonce-1.${await reqSigner.sign("POST|/api/v1/skill-community/skills|async-req-nonce-1")}` &&
      verifyEd25519(
        reqPub,
        "POST|/api/v1/skill-community/skills|async-req-nonce-1",
        parsePopHeader(asyncPopRaw)?.signature ?? "",
      ),
    asyncPopRaw,
  );

  // =========================================================================
  section("8. 纯 JS 声明与运行时无 WebCrypto 依赖检查");
  // 不用 node:crypto/WebCrypto 的哈希/签名路径：临时摘掉 globalThis.crypto.subtle 也应可签名、验签。
  const globalCrypto = globalThis.crypto as unknown as { subtle?: unknown };
  const savedSubtle = globalCrypto.subtle;
  let pureJsOk = false;
  try {
    Object.defineProperty(globalCrypto, "subtle", { value: undefined, configurable: true });
    const pureSigner = createEd25519PopSigner(new Uint8Array(Buffer.from(RFC_SEED_1, "hex")));
    const pureSig = await pureSigner.sign("u-pure|nonce-pure");
    pureJsOk =
      pureSig === (await rfcSigner1.sign("u-pure|nonce-pure")) &&
      verifyEd25519(b64(RFC_PUB_1), "u-pure|nonce-pure", pureSig);
  } catch (err) {
    console.error("  pure-JS check error:", err);
  } finally {
    Object.defineProperty(globalCrypto, "subtle", {
      value: savedSubtle,
      configurable: true,
      writable: true,
    });
  }
  check("globalThis.crypto.subtle 不可用时仍能纯 JS 签名并通过 node:crypto 验签", pureJsOk);

  // =========================================================================
  console.log(`\npop-smoke 汇总：PASS ${passed} 项，FAIL ${failed.length} 项`);
  if (failed.length > 0) {
    console.error("失败项：\n - " + failed.join("\n - "));
    process.exitCode = 1;
    return;
  }
  console.log("ALL POP SMOKE CHECKS PASSED");
}

main().catch((err) => {
  console.error("pop-smoke 异常终止：", err);
  process.exitCode = 1;
});
