/**
 * S5-1c 小程序端 PoP（Proof-of-Possession）：Ed25519 设备密钥的生成、按 appUserId 持久化、
 * 一次性会话 nonce 存取，以及供 @ibd/api-client 使用的 PopSigner。
 *
 * 约定（与 packages/api-client/src/pop.ts 实际导出保持一致）：
 * - 密钥/签名算法复用 api-client 的纯 JS 实现（@noble/ed25519 同步 API + @noble/hashes SHA-512），
 *   不依赖 WebCrypto / Node crypto；公钥是裸 32 字节的 standard base64（44 字符）。
 * - 私钥种子只保存在本机 storage（键按 appUserId 区分）与闭包内存中，绝不上传、不写日志。
 * - 随机字节（32 字节种子、16 字节请求 nonce）来自运行环境 CSPRNG：
 *   优先 globalThis.crypto.getRandomValues（Node 测试/新运行时），否则 wx.getRandomValues
 *   （微信基础库 2.15.0+）；两者都不可用时抛错，绝不降级到 Math.random。
 */
import {
  bytesToBase64,
  bytesToBase64Url,
  createEd25519PopSigner,
  type PopSigner,
} from "@ibd/api-client";

/** storage 键前缀；后接密钥种类与 appUserId，保证不同身份各自持有独立设备密钥。 */
export const POP_STORAGE_PREFIX = "ibders.pop.v1.";
export const POP_KEY_STORAGE_PREFIX = `${POP_STORAGE_PREFIX}ed25519.`;
export const POP_SESSION_NONCE_STORAGE_PREFIX = `${POP_STORAGE_PREFIX}session-nonce.`;

const ED25519_SEED_BYTES = 32;
const POP_NONCE_BYTES = 16;
/** 服务端会话 nonce 契约：8–128 个 [A-Za-z0-9_-]。 */
export const POP_NONCE_RE = /^[A-Za-z0-9_-]{8,128}$/;

/** 最小同步存储契约（与 wx.getStorageSync / setStorageSync / removeStorageSync 对应，便于单测注入）。 */
export interface PopStorage {
  get(key: string): string | null;
  set(key: string, value: string): void;
  remove(key: string): void;
}

export function popKeyStorageKey(appUserId: string): string {
  return `${POP_KEY_STORAGE_PREFIX}${appUserId}`;
}

export function popSessionNonceStorageKey(appUserId: string): string {
  return `${POP_SESSION_NONCE_STORAGE_PREFIX}${appUserId}`;
}

function assertAppUserId(appUserId: string): void {
  if (typeof appUserId !== "string" || appUserId.length === 0) {
    throw new TypeError("PoP：appUserId 不能为空（设备密钥必须按 appUserId 绑定存储）");
  }
}

/** 默认存储：现状等价物 wx.*StorageSync（与 apps/miniapp/src/lib/local_data.ts 一致）。 */
export function wxPopStorage(): PopStorage {
  if (typeof wx === "undefined") {
    throw new Error("PoP：当前环境没有 wx storage，请注入 PopStorage");
  }
  return {
    get(key) {
      try {
        const v = wx.getStorageSync(key);
        return typeof v === "string" && v.length > 0 ? v : null;
      } catch {
        return null;
      }
    },
    set(key, value) {
      // 写失败必须上抛：否则每次换会话都会生成新密钥，设备公钥与已登记的绑定不一致。
      wx.setStorageSync(key, value);
    },
    remove(key) {
      try {
        wx.removeStorageSync(key);
      } catch {
        /* 清理失败不阻断：nonce 本身一次性，服务端会拒绝重放并触发新随机 nonce 重试 */
      }
    },
  };
}

/** 纯 JS standard base64 解码（严格校验长度与字符；不依赖 Buffer / atob）。 */
export function base64ToBytes(input: string): Uint8Array {
  if (typeof input !== "string") {
    throw new TypeError("PoP：base64 必须是字符串");
  }
  const len = input.length;
  if (len === 0 || len % 4 !== 0 || !/^[A-Za-z0-9+/]*={0,2}$/.test(input)) {
    throw new Error("PoP：不是合法的 standard base64");
  }
  const pad = input.endsWith("==") ? 2 : input.endsWith("=") ? 1 : 0;
  const out = new Uint8Array((len / 4) * 3 - pad);
  let o = 0;
  const val = (ch: string): number => {
    const c = ch.charCodeAt(0);
    if (c >= 65 && c <= 90) return c - 65;
    if (c >= 97 && c <= 122) return c - 71;
    if (c >= 48 && c <= 57) return c + 4;
    return c === 43 ? 62 : 63;
  };
  for (let i = 0; i < len; i += 4) {
    const c0 = val(input.charAt(i));
    const c1 = val(input.charAt(i + 1));
    const c2 = input.charAt(i + 2) === "=" ? 0 : val(input.charAt(i + 2));
    const c3 = input.charAt(i + 3) === "=" ? 0 : val(input.charAt(i + 3));
    const n = (c0 << 18) | (c1 << 12) | (c2 << 6) | c3;
    if (o < out.length) out[o++] = (n >> 16) & 0xff;
    if (o < out.length) out[o++] = (n >> 8) & 0xff;
    if (o < out.length) out[o++] = n & 0xff;
  }
  return out;
}

function webCryptoRandomBytes(length: number): Uint8Array | null {
  const root = globalThis as unknown as {
    crypto?: { getRandomValues?: (array: Uint8Array) => Uint8Array };
  };
  const c = root.crypto;
  if (c && typeof c.getRandomValues === "function") {
    const out = new Uint8Array(length);
    c.getRandomValues(out);
    return out;
  }
  return null;
}

function wxRandomBytes(length: number): Promise<Uint8Array> {
  return new Promise<Uint8Array>((resolve, reject) => {
    try {
      wx.getRandomValues({
        length,
        success: (res) => {
          const bytes = res && res.randomValues ? new Uint8Array(res.randomValues) : null;
          if (!bytes || bytes.length !== length) {
            reject(new Error(`PoP：wx.getRandomValues 返回长度异常（期望 ${length} 字节）`));
            return;
          }
          resolve(Uint8Array.from(bytes));
        },
        fail: (err) => {
          reject(
            new Error(
              `PoP：wx.getRandomValues 失败：${String(err && err.errMsg ? err.errMsg : err)}`,
            ),
          );
        },
      });
    } catch (e) {
      reject(e instanceof Error ? e : new Error(String(e)));
    }
  });
}

/** 取 length 字节 CSPRNG 随机数；无可用安全随机源时抛错（不降级 Math.random）。 */
export async function secureRandomBytes(length: number): Promise<Uint8Array> {
  if (!Number.isSafeInteger(length) || length <= 0) {
    throw new RangeError(`PoP：随机字节长度非法：${String(length)}`);
  }
  const web = webCryptoRandomBytes(length);
  if (web) return web;
  if (typeof wx !== "undefined" && typeof wx.getRandomValues === "function") {
    return wxRandomBytes(length);
  }
  throw new Error(
    "PoP：当前环境没有安全随机源（需要 globalThis.crypto.getRandomValues 或 wx.getRandomValues，基础库 2.15.0+）",
  );
}

/** 生成一个全新的 16 字节随机 nonce → base64url 无填充（固定 22 字符）。 */
export async function newPopNonce(): Promise<string> {
  return bytesToBase64Url(await secureRandomBytes(POP_NONCE_BYTES));
}

/**
 * 由 32 字节私钥种子创建小程序 PopSigner：
 * - publicKeyB64()：裸 32 字节公钥 standard base64；
 * - sign(data)：对 UTF-8 字符串签名，返回 64 字节签名的 standard base64；
 * - nextNonce()：每次异步取 16 字节 CSPRNG 随机 nonce（base64url，无填充）。
 * 共享 createEd25519PopSigner 的 nextNonce 依赖 globalThis.crypto，故这里显式覆盖为小程序可用的随机源。
 */
export function createMiniappPopSigner(seed: Uint8Array): PopSigner {
  const base = createEd25519PopSigner(seed);
  return {
    publicKeyB64: () => base.publicKeyB64(),
    sign: (data: string) => base.sign(data),
    nextNonce: () => newPopNonce(),
  };
}

/**
 * 同页 single-flight 缓存：按 storage 实例 + appUserId 缓存 in-flight/已解析 Promise。
 * - 注入的 storage 用 WeakMap 隔离，同一 appUserId 在不同 storage 实例间不共享密钥/缓存；
 * - 默认 wx storage 用独立 Map，按 appUserId 分区，不同身份互不串台；
 * - CSPRNG 在首个 await 前同步发起，pending 在返回前写入缓存，并发调用共享同一个 Promise；
 * - 成功（持久化完成）后保留缓存以复用同一 signer；任何拒绝/异常都清除该 uid 缓存，允许重试。
 */
const inflightSignerPromisesByStorage = new WeakMap<PopStorage, Map<string, Promise<PopSigner>>>();
const inflightDefaultSignerPromises = new Map<string, Promise<PopSigner>>();

function inflightSignerPromisesFor(
  storage: PopStorage | undefined,
): Map<string, Promise<PopSigner>> {
  if (!storage) return inflightDefaultSignerPromises;
  let map = inflightSignerPromisesByStorage.get(storage);
  if (!map) {
    map = new Map<string, Promise<PopSigner>>();
    inflightSignerPromisesByStorage.set(storage, map);
  }
  return map;
}

/**
 * 读取或创建当前 appUserId 的设备密钥，并返回对应 PopSigner。
 * - 已有合法种子（storage 中 32 字节 standard base64）→ 复用，不轮换；
 * - 不存在 → 用 CSPRNG 生成 32 字节种子并写入 storage；
 * - 已存在但损坏 → 抛错（不静默轮换，避免与已登记设备公钥冲突）；
 * - 同一 storage + appUserId 的并发首次调用走 single-flight，只生成/持久化一个种子并共享同一 signer；
 *   失败/拒绝后清缓存，下一次调用可重试。
 */
export function getOrCreateMiniappPopSigner(
  appUserId: string,
  opts: { storage?: PopStorage } = {},
): Promise<PopSigner> {
  try {
    assertAppUserId(appUserId);
    const storage = opts.storage ?? wxPopStorage();
    const key = popKeyStorageKey(appUserId);
    const inflight = inflightSignerPromisesFor(opts.storage);
    const existing = inflight.get(appUserId);
    if (existing) return existing;

    const pending = (async (): Promise<PopSigner> => {
      const stored = storage.get(key);
      let seed: Uint8Array;
      if (stored === null || stored === undefined) {
        seed = await secureRandomBytes(ED25519_SEED_BYTES);
        storage.set(key, bytesToBase64(seed));
      } else {
        let decoded: Uint8Array;
        try {
          decoded = base64ToBytes(stored);
        } catch {
          throw new Error("PoP：本机存储的设备密钥已损坏（非法 base64），拒绝静默轮换");
        }
        if (decoded.length !== ED25519_SEED_BYTES) {
          throw new Error(
            `PoP：本机存储的设备密钥长度异常（期望 ${ED25519_SEED_BYTES} 字节，实际 ${decoded.length} 字节）`,
          );
        }
        seed = decoded;
      }
      return createMiniappPopSigner(seed);
    })();
    inflight.set(appUserId, pending);
    pending.catch(() => {
      // 仅清理自己写入的那一项：失败（CSPRNG/损坏种子/storage 读写异常）后下一次调用重新尝试。
      if (inflight.get(appUserId) === pending) inflight.delete(appUserId);
    });
    return pending;
  } catch (e) {
    // 保持原 async 函数契约：参数或环境错误一律以 rejected Promise 返回，而非同步抛出。
    return Promise.reject(e);
  }
}

/**
 * 取出上次会话响应保存的 nonce，并立即从存储删除（一次性消费）。
 * 不存在或格式非法返回 null，由调用方改用 signer.nextNonce() 新随机 nonce。
 */
export function takeStoredSessionNonce(
  appUserId: string,
  opts: { storage?: PopStorage } = {},
): string | null {
  assertAppUserId(appUserId);
  const storage = opts.storage ?? wxPopStorage();
  const key = popSessionNonceStorageKey(appUserId);
  const saved = storage.get(key);
  if (saved === null || saved === undefined) return null;
  storage.remove(key);
  return POP_NONCE_RE.test(saved) ? saved : null;
}

/** 保存本次会话响应下发的 nonce（仅当符合契约格式），供下一次换会话一次性使用。 */
export function saveStoredSessionNonce(
  appUserId: string,
  nonce: string | undefined | null,
  opts: { storage?: PopStorage } = {},
): void {
  assertAppUserId(appUserId);
  if (typeof nonce !== "string" || !POP_NONCE_RE.test(nonce)) return;
  const storage = opts.storage ?? wxPopStorage();
  storage.set(popSessionNonceStorageKey(appUserId), nonce);
}

/** 清除已保存的会话 nonce（登出/重置身份时使用）。 */
export function clearStoredSessionNonce(
  appUserId: string,
  opts: { storage?: PopStorage } = {},
): void {
  assertAppUserId(appUserId);
  (opts.storage ?? wxPopStorage()).remove(popSessionNonceStorageKey(appUserId));
}
