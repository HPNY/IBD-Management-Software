import { isValidPopNonce, requestSignPayload, sessionSignPayload } from "./device-pop";

/**
 * S5-1 服务端 PoP 契约辅助：三元组判定与请求级 X-PoP 头解析。
 * 字段/格式约定（与客户端一致，不得擅自更改）：
 * - 会话三元组：devicePubKey（Ed25519 裸 32 字节公钥 standard base64）、
 *   popNonce（8–128 字符 [A-Za-z0-9_-]）、popSignature（对 `${appUserId}|${popNonce}` 的 Ed25519 签名 base64）。
 * - 请求级 X-PoP 头：`<nonce>.<signatureBase64>`，签名原文 `${METHOD}|${pathname}|${nonce}`。
 */
export type PopTripletPresence = "none" | "partial" | "complete";

/**
 * 三元组「全有或全无」：三个字段全缺 = 未携带 PoP；只出现 1–2 个 = 畸形证明；三个都出现 = 待验签。
 * 字段出现即算（含空串/非字符串），避免 `devicePubKey: ""` 这类畸形输入被当作「未携带」绕过 401。
 */
export function classifyPopTriplet(input: {
  devicePubKey?: unknown;
  popNonce?: unknown;
  popSignature?: unknown;
}): PopTripletPresence {
  const present = [input.devicePubKey, input.popNonce, input.popSignature].filter(
    (v) => v !== undefined && v !== null,
  ).length;
  if (present === 0) return "none";
  if (present === 3) return "complete";
  return "partial";
}

export interface ParsedRequestPopHeader {
  nonce: string;
  signature: string;
}

/**
 * 解析请求级 `X-PoP: <nonce>.<signatureBase64>`。
 * nonce 必须满足 8–128 字符 [A-Za-z0-9_-]；签名非空。任何畸形返回 null（调用方按 401 处理）。
 */
export function parseRequestPopHeader(header: unknown): ParsedRequestPopHeader | null {
  if (typeof header !== "string") return null;
  const dot = header.indexOf(".");
  if (dot <= 0 || dot !== header.lastIndexOf(".") || dot === header.length - 1) return null;
  const nonce = header.slice(0, dot);
  const signature = header.slice(dot + 1);
  if (!isValidPopNonce(nonce)) return null;
  if (!signature) return null;
  return { nonce, signature };
}

export { isValidPopNonce, requestSignPayload, sessionSignPayload };
