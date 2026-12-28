import { createHash, createPublicKey, verify, randomBytes } from "node:crypto";

/**
 * H3（DPoP-lite）设备持有证明（Proof-of-Possession）工具。
 *
 * 客户端以 Ed25519 私钥对 `${appUserId}|${nonce}` 签名，服务端用登记的公钥验签。
 * 验签通过才签发短会话，且 JWT 内嵌公钥指纹（popKeyHash）；后续请求以 X-PoP 头
 * 对 `${method}|${path}|${nonce}` 签名，服务端验签，确保 token 被窃取也无法单独使用。
 */

/**
 * Ed25519 公钥（base64）→ 公钥指纹（sha256 前 16 字节 hex，与 entity.pubKeyHash 一致）。
 *
 * B5 / P0-6（决策 F1）：指纹必须**先归一化再算**。历史实现直接对 base64 解出的原始字节
 * 做 sha256，于是同一把密钥的 32 字节形态与 44 字节 DER SPKI 形态会算出**不同指纹**；
 * 登记侧与验签侧一旦形态不一致，就会出现「验签通过但 popKeyHash 对不上」的静默 401。
 * 归一化对 32 字节是恒等变换，因此既有 32 字节公钥的指纹**不变**，不影响存量 JWT。
 * 归一化失败直接抛错，绝不静默返回错指纹（调用点均已在 verifyEd25519 通过之后）。
 */
export function publicKeyFingerprint(publicKeyB64: string): string {
  const raw = normalizeEd25519PublicKey(publicKeyB64);
  if (!raw) throw new Error("invalid ed25519 public key");
  return createHash("sha256").update(raw).digest("hex").slice(0, 32);
}

/**
 * Ed25519 裸公钥（32 字节）补上 SubjectPublicKeyInfo 头才是 node:crypto 能解析的 DER。
 * `302a300506032b6570032100` = SEQUENCE(len=42) + AlgorithmIdentifier(id-Ed25519)
 * + BIT STRING(len=33, 0 unused bits) 的定长前缀，加上 32 字节裸公钥正好 44 字节。
 *
 * B5 / P0-6（决策 U2）：客户端（Dart Ed25519）产出的是裸 32 字节公钥，
 * 而此处此前要求 length===32 后直接把 32 字节当 DER SPKI 解析 ——
 * node 必然抛 "Failed to read asymmetric key"，**任何合法 PoP 都验签失败**，
 * 一旦 REQUIRE_POP=true 就会让全端短会话 401。
 * 现在统一为「裸 32 字节 + 12 字节头」，不需要任何客户端改导出格式。
 *
 * B5 / P0-6（决策 F1 补充）：除裸 32 字节外，**44 字节 DER SPKI 输入同样被接受**，
 * 并在归一化时剥回 32 字节 —— 避免同一把密钥两种导出形态算出不同指纹。
 * （不存在历史 44 字节存量数据：B5 之前的实现只接受 32 字节，且按旧逻辑验签必失败。）
 */
const ED25519_SPKI_PREFIX = Buffer.from("302a300506032b6570032100", "hex");
const ED25519_RAW_PUBLIC_KEY_BYTES = 32;
const ED25519_SPKI_DER_BYTES = ED25519_SPKI_PREFIX.length + ED25519_RAW_PUBLIC_KEY_BYTES;

/**
 * 归一化 Ed25519 公钥为裸 32 字节（决策 F1）：
 * - 32 字节 → 原样返回（恒等，保证既有指纹不变）；
 * - 44 字节且前 12 字节等于 Ed25519 SPKI 前缀 → 剥头返回后 32 字节；
 * - 其余（空串 / 非法 base64 / 长度不符 / 前缀不符）→ null。
 */
export function normalizeEd25519PublicKey(publicKeyB64: string): Buffer | null {
  const buf = Buffer.from(publicKeyB64 ?? "", "base64");
  if (buf.length === ED25519_RAW_PUBLIC_KEY_BYTES) return buf;
  if (
    buf.length === ED25519_SPKI_DER_BYTES &&
    buf.subarray(0, ED25519_SPKI_PREFIX.length).equals(ED25519_SPKI_PREFIX)
  ) {
    return buf.subarray(ED25519_SPKI_PREFIX.length);
  }
  return null;
}

/** node:crypto 可解析的 SPKI DER（44 字节）。 */
function toSpkiDer(raw: Buffer): Buffer {
  return Buffer.concat([ED25519_SPKI_PREFIX, raw]);
}

/** 校验 Ed25519 公钥（base64，裸 32 字节）合法性；非法格式返回 false。 */
function isValidPublicKey(publicKeyB64: string): boolean {
  try {
    const raw = normalizeEd25519PublicKey(publicKeyB64);
    if (!raw) return false;
    createPublicKey({ key: toSpkiDer(raw), format: "der", type: "spki" });
    return true;
  } catch {
    return false;
  }
}

/**
 * 验证 Ed25519 签名：data 为被签名字节，signature 为 base64 签名，publicKeyB64 为 base64 公钥。
 * 任一格式非法或验签失败均返回 false（不抛错，避免信息泄露）。
 */
export function verifyEd25519(publicKeyB64: string, data: string, signatureB64: string): boolean {
  try {
    if (!isValidPublicKey(publicKeyB64)) return false;
    const raw = normalizeEd25519PublicKey(publicKeyB64);
    if (!raw) return false;
    const keyObj = createPublicKey({
      key: toSpkiDer(raw),
      format: "der",
      type: "spki",
    });
    const sig = Buffer.from(signatureB64, "base64");
    return verify(null, Buffer.from(data, "utf8"), keyObj, sig);
  } catch {
    return false;
  }
}

/**
 * 换会话时的被签名字节：`${appUserId}|${nonce}`。
 * nonce 由服务端在上一次响应返回（或本次请求自带），防重放。
 */
export function sessionSignPayload(appUserId: string, nonce: string): string {
  return `${appUserId}|${nonce}`;
}

/** 请求级 X-PoP 被签名字节：`${method}|${path}|${nonce}`。 */
export function requestSignPayload(method: string, path: string, nonce: string): string {
  return `${method.toUpperCase()}|${path}|${nonce}`;
}

/**
 * 客户端 nonce 格式（S5-1 契约）：8–128 字符，仅 [A-Za-z0-9_-]。
 * 会话三元组 popNonce 与请求级 X-PoP nonce 共用该格式；响应里的 nonce 为 16 字节 base64url（22 字符）。
 */
export const POP_NONCE_PATTERN = /^[A-Za-z0-9_-]{8,128}$/;

export function isValidPopNonce(nonce: unknown): nonce is string {
  return typeof nonce === "string" && POP_NONCE_PATTERN.test(nonce);
}

/** 生成一次性 nonce（防重放）。 */
export function newNonce(): string {
  return randomBytes(16).toString("base64url");
}
