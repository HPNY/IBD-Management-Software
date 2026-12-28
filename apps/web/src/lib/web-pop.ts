/**
 * S5-1b Web 端 PoP 密钥存储与 signer 工厂。
 *
 * - 每个 appUserId 一把独立密钥，IndexedDB object store「ibd-pop-keys」以 appUserId 为 key；
 *   ParseBatch 的 ibd_web_uid 与 SkillCommunity 的 ibd_app_user_uuid 即使不同也互不串用。
 * - 首选 WebCrypto Ed25519：私钥不可导出（generateKey(..., false, ["sign"])），
 *   CryptoKey 结构化克隆后存入 IndexedDB；公钥导出 SPKI DER 取末 32 字节裸公钥。
 * - 环境不支持 Ed25519 WebCrypto 时回退到 @ibd/api-client 的 noble 软件 signer，
 *   把 32 字节随机种子以 standard base64 存入同一 store，记录用 type 字段区分。
 * - 持久化是签发前提（fail-closed）：IndexedDB 缺失、打开失败、读写/事务失败时一律显式报错，
 *   绝不返回仅在内存里的临时 signer；失败不缓存，恢复存储后下一次调用可重试。
 * - 跨标签首次创建：候选密钥生成后，在单个 readwrite 事务里原子 get-or-add；胜者落盘后才返回，
 *   未抢到的标签丢弃自己的候选并恢复胜者的持久记录，避免互相覆盖导致刷新后永久异钥 409。
 * - 可重试错误不缓存失败的 Promise，下次调用重新尝试，绝不静默改用其它 appUserId 的密钥。
 * - 安全随机源（globalThis.crypto.getRandomValues）缺失时 fail-closed：显式抛错，
 *   绝不降级 Math.random，也不假装能提供内存 signer（noble 的 nextNonce/密钥生成同样需要 CSPRNG）。
 * - 本模块只保存身份密钥，不保存 accessToken（token 仍仅存内存）。
 */
import { createEd25519PopSigner, type PopSigner } from "@ibd/api-client";

export const WEB_POP_DB_NAME = "ibd-pop";
export const WEB_POP_DB_VERSION = 1;
export const WEB_POP_STORE = "ibd-pop-keys";
export const WEB_POP_KEY_TYPE_WEB = "webcrypto" as const;
export const WEB_POP_KEY_TYPE_NOBLE = "noble" as const;

export type WebPopKeyType = typeof WEB_POP_KEY_TYPE_WEB | typeof WEB_POP_KEY_TYPE_NOBLE;

/** IndexedDB 中持久化的记录形态（以 appUserId 为外部 key）。 */
type WebCryptoStoredKey = {
  type: typeof WEB_POP_KEY_TYPE_WEB;
  privateKey: CryptoKey;
  publicKey: CryptoKey;
};
type NobleStoredKey = {
  type: typeof WEB_POP_KEY_TYPE_NOBLE;
  /** 裸 32 字节 Ed25519 私钥种子，standard base64（44 字符）。 */
  privateKeySeed: string;
};
type StoredPopKey = WebCryptoStoredKey | NobleStoredKey;

type GeneratedSigner = {
  signer: PopSigner;
  record: StoredPopKey;
};

/** Ed25519 公钥 SPKI DER 前缀（与 services/api/src/auth/device-pop.ts 一致）。 */
const ED25519_SPKI_PREFIX = new Uint8Array([
  0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00,
]);
const RAW_PUBLIC_KEY_BYTES = 32;
const ED25519_SIGNATURE_BYTES = 64;
const NONCE_BYTES = 16;
const NONCE_SHAPE = /^[A-Za-z0-9_-]{8,128}$/;

const ED25519_ALGORITHM = { name: "Ed25519" } as const;

/** 同一页面同一 appUserId 复用同一个 signer（也合并并发首次加载）。 */
const signerCache = new Map<string, Promise<PopSigner>>();

function getGlobalCrypto(): Crypto | undefined {
  try {
    return typeof globalThis.crypto !== "undefined" ? globalThis.crypto : undefined;
  } catch {
    return undefined;
  }
}

function bytesToBase64(bytes: Uint8Array): string {
  let binary = "";
  for (let i = 0; i < bytes.length; i += 1) binary += String.fromCharCode(bytes[i]);
  return btoa(binary);
}

function base64ToBytes(b64: string): Uint8Array {
  const binary = atob(b64);
  const out = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) out[i] = binary.charCodeAt(i);
  return out;
}

function bytesToBase64UrlNoPad(bytes: Uint8Array): string {
  return bytesToBase64(bytes).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

/**
 * 请求级/会话级一次性 nonce：随机 16 字节 → base64url（无 = 填充，22 字符）。
 * 只使用 CSPRNG：crypto.getRandomValues。没有安全随机源时 fail-closed（显式抛错），
 * 不退回 Math.random；@noble/ed25519 的 utils.randomBytes 在浏览器里同样依赖该 CSPRNG。
 */
function randomWebPopNonce(): string {
  const c = getGlobalCrypto();
  if (!c || typeof c.getRandomValues !== "function") {
    throw new Error(
      "Web PoP: 当前环境缺少安全随机源 crypto.getRandomValues，无法生成 nonce；拒绝降级到弱随机",
    );
  }
  const bytes = new Uint8Array(NONCE_BYTES);
  c.getRandomValues(bytes);
  return bytesToBase64UrlNoPad(bytes);
}

function hasEd25519SpkiPrefix(der: Uint8Array): boolean {
  if (der.length !== ED25519_SPKI_PREFIX.length + RAW_PUBLIC_KEY_BYTES) return false;
  for (let i = 0; i < ED25519_SPKI_PREFIX.length; i += 1) {
    if (der[i] !== ED25519_SPKI_PREFIX[i]) return false;
  }
  return true;
}

/** 导出裸 32 字节公钥 → standard base64（44 字符，带 = 填充）。 */
async function exportRawPublicKeyB64(subtle: SubtleCrypto, publicKey: CryptoKey): Promise<string> {
  const der = new Uint8Array(await subtle.exportKey("spki", publicKey));
  if (!hasEd25519SpkiPrefix(der)) {
    throw new Error("WebCrypto Ed25519 公钥 SPKI 形态异常，拒绝导出");
  }
  return bytesToBase64(der.slice(der.length - RAW_PUBLIC_KEY_BYTES));
}

function createWebCryptoPopSigner(
  subtle: SubtleCrypto,
  privateKey: CryptoKey,
  publicKey: CryptoKey,
): PopSigner {
  let publicKeyPromise: Promise<string> | null = null;
  const publicKeyB64 = (): Promise<string> => {
    if (!publicKeyPromise) {
      publicKeyPromise = exportRawPublicKeyB64(subtle, publicKey).catch((err: unknown) => {
        publicKeyPromise = null;
        throw err;
      });
    }
    return publicKeyPromise;
  };
  const sign = async (data: string): Promise<string> => {
    const bytes = new TextEncoder().encode(data);
    const signature = new Uint8Array(await subtle.sign(ED25519_ALGORITHM, privateKey, bytes));
    if (signature.length !== ED25519_SIGNATURE_BYTES) {
      throw new Error(`WebCrypto Ed25519 签名长度异常：${signature.length}`);
    }
    return bytesToBase64(signature);
  };
  return {
    publicKeyB64,
    sign,
    nextNonce: async () => randomWebPopNonce(),
  };
}

/** noble 软件 signer 包装：统一 await 语义，并让 nextNonce 走同一 CSPRNG。 */
function wrapNoblePopSigner(inner: PopSigner): PopSigner {
  return {
    publicKeyB64: async () => await inner.publicKeyB64(),
    sign: async (data: string) => await inner.sign(data),
    nextNonce: async () => randomWebPopNonce(),
  };
}

/**
 * 生成 signer。WebCrypto 首选，任何一步失败（generateKey/exportKey/sign 抛错或形态异常）
 * 都回退 noble；只有自检通过才走 WebCrypto 路径，避免半可用状态下静默产出坏签名。
 */
async function generateSigner(): Promise<GeneratedSigner> {
  const c = getGlobalCrypto();
  const subtle = c?.subtle;
  if (
    subtle &&
    typeof subtle.generateKey === "function" &&
    typeof subtle.exportKey === "function" &&
    typeof subtle.sign === "function"
  ) {
    try {
      const pair = (await subtle.generateKey(ED25519_ALGORITHM, false, ["sign"])) as CryptoKeyPair;
      if (!pair || !pair.privateKey || !pair.publicKey) {
        throw new Error("WebCrypto 未返回 Ed25519 密钥对");
      }
      const signer = createWebCryptoPopSigner(subtle, pair.privateKey, pair.publicKey);
      // 自检：公钥必须能导出成合法裸 32B，签名必须能产出 64B。
      await signer.publicKeyB64();
      const probe = await signer.sign("ibd-pop-webcrypto-self-check");
      if (typeof probe !== "string" || probe.length !== 88) {
        throw new Error("WebCrypto Ed25519 自检失败");
      }
      return {
        signer,
        record: {
          type: WEB_POP_KEY_TYPE_WEB,
          privateKey: pair.privateKey,
          publicKey: pair.publicKey,
        },
      };
    } catch (err) {
      console.warn("[IBDers] WebCrypto Ed25519 不可用，回退到 noble 软件签名：", err);
    }
  }

  // noble 回退：自行生成 32B 随机种子（可持久化、下次导入同一把钥匙）。
  const rawCrypto = getGlobalCrypto();
  if (!rawCrypto || typeof rawCrypto.getRandomValues !== "function") {
    throw new Error(
      "Web PoP: 当前环境缺少安全随机源 crypto.getRandomValues，无法创建或持久化 PoP signer" +
        "（不用 Math.random 等弱随机降级，也不提供无法签名的内存 signer）",
    );
  }
  const seed = new Uint8Array(32);
  rawCrypto.getRandomValues(seed);
  let inner: PopSigner;
  const privateKeySeed = bytesToBase64(seed);
  try {
    // createEd25519PopSigner 会复制种子；本地临时副本用完立即清零。
    inner = createEd25519PopSigner(seed);
  } finally {
    seed.fill(0);
  }
  return {
    signer: wrapNoblePopSigner(inner),
    record: { type: WEB_POP_KEY_TYPE_NOBLE, privateKeySeed },
  };
}

function isEd25519CryptoKey(
  value: unknown,
  expectedType: "private" | "public",
): value is CryptoKey {
  if (!value || typeof value !== "object") return false;
  const key = value as { type?: unknown; algorithm?: { name?: unknown } };
  if (key.type !== expectedType) return false;
  return !!key.algorithm && key.algorithm.name === "Ed25519";
}

function corruptRecordError(appUserId: string, detail: string): Error {
  return new Error(
    `PoP 密钥记录不可用（appUserId=${appUserId}）：${detail}；拒绝静默生成新密钥覆盖既有身份`,
  );
}

/** 从 IndexedDB 记录恢复 signer；坏记录/不兼容记录显式报错，不换钥匙。 */
async function signerFromStoredRecord(appUserId: string, record: unknown): Promise<PopSigner> {
  if (!record || typeof record !== "object") {
    throw corruptRecordError(appUserId, "记录不是对象");
  }
  const type = (record as { type?: unknown }).type;
  if (type === WEB_POP_KEY_TYPE_WEB) {
    const stored = record as Partial<WebCryptoStoredKey>;
    if (
      !isEd25519CryptoKey(stored.privateKey, "private") ||
      !isEd25519CryptoKey(stored.publicKey, "public")
    ) {
      throw corruptRecordError(appUserId, "WebCrypto 密钥对字段缺失或算法不符");
    }
    const subtle = getGlobalCrypto()?.subtle;
    if (!subtle || typeof subtle.sign !== "function" || typeof subtle.exportKey !== "function") {
      throw corruptRecordError(appUserId, "已保存 WebCrypto 密钥但当前环境无法使用 WebCrypto");
    }
    return createWebCryptoPopSigner(subtle, stored.privateKey, stored.publicKey);
  }
  if (type === WEB_POP_KEY_TYPE_NOBLE) {
    const seedB64 = (record as Partial<NobleStoredKey>).privateKeySeed;
    if (typeof seedB64 !== "string") {
      throw corruptRecordError(appUserId, "noble 种子字段缺失");
    }
    let seed: Uint8Array;
    try {
      seed = base64ToBytes(seedB64);
    } catch {
      throw corruptRecordError(appUserId, "noble 种子不是合法 base64");
    }
    if (seed.length !== 32) {
      throw corruptRecordError(appUserId, `noble 种子长度应为 32 字节，实际 ${seed.length}`);
    }
    return wrapNoblePopSigner(createEd25519PopSigner(seed));
  }
  throw corruptRecordError(appUserId, `未知密钥类型 ${String(type)}`);
}

function getIndexedDbFactory(): IDBFactory | undefined {
  try {
    return typeof indexedDB !== "undefined" && indexedDB ? indexedDB : undefined;
  } catch {
    return undefined;
  }
}

function errorName(err: unknown): string {
  if (err && typeof err === "object" && "name" in err) {
    return String((err as { name?: unknown }).name ?? "");
  }
  return "";
}

function errorText(err: unknown): string {
  if (err && typeof err === "object" && "message" in err) {
    const name = errorName(err);
    const message = String((err as { message?: unknown }).message ?? "");
    return name ? `${name}: ${message}` : message;
  }
  return String(err);
}

function openPopDb(factory: IDBFactory): Promise<IDBDatabase> {
  return new Promise<IDBDatabase>((resolve, reject) => {
    let request: IDBOpenDBRequest;
    try {
      request = factory.open(WEB_POP_DB_NAME, WEB_POP_DB_VERSION);
    } catch (err) {
      reject(err);
      return;
    }
    request.onupgradeneeded = () => {
      const db = request.result;
      if (!db.objectStoreNames.contains(WEB_POP_STORE)) db.createObjectStore(WEB_POP_STORE);
    };
    request.onsuccess = () => {
      const db = request.result;
      if (!db.objectStoreNames.contains(WEB_POP_STORE)) {
        try {
          db.close();
        } catch {
          /* ignore */
        }
        reject(new Error("PoP 密钥存储缺少 object store「ibd-pop-keys」"));
        return;
      }
      db.onversionchange = () => {
        try {
          db.close();
        } catch {
          /* ignore */
        }
      };
      resolve(db);
    };
    request.onerror = () => {
      reject(request.error ?? new Error("IndexedDB 打开失败"));
    };
  });
}

function readPopRecord(db: IDBDatabase, appUserId: string): Promise<unknown> {
  return new Promise<unknown>((resolve, reject) => {
    let transaction: IDBTransaction;
    try {
      transaction = db.transaction(WEB_POP_STORE, "readonly");
      const request = transaction.objectStore(WEB_POP_STORE).get(appUserId);
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error ?? new Error("读取 PoP 密钥失败"));
      transaction.onabort = () => reject(transaction.error ?? new Error("读取 PoP 密钥事务被中止"));
    } catch (err) {
      reject(err);
    }
  });
}

type PopRecordClaim = {
  /** 本次事务是否写入了自己的候选记录；false 表示已有其它标签先提交的胜者记录。 */
  created: boolean;
  /** 事务完成时存储中确定存在的记录（自己的候选，或并发胜者的记录）。 */
  record: unknown;
};

/**
 * 跨标签原子 get-or-add：在同一个 readwrite 事务里先 get，缺失才 put 候选记录。
 *
 * IndexedDB 保证同一 object store 上的 readwrite 事务串行执行（前一个 complete 之后下一个才开始）。
 * 因此两个标签同时读到缺失、各自生成候选后：先获得事务的标签写入并 commit；后获得事务的标签
 * 在自己的事务里一定能读到胜者，不再 put。只有事务 oncomplete（写入确已提交）才返回 created=true；
 * 任何 get/put/事务错误/中止都 reject，绝不回退到内存密钥。
 */
function getOrAddPopRecord(
  db: IDBDatabase,
  appUserId: string,
  candidate: StoredPopKey,
): Promise<PopRecordClaim> {
  return new Promise<PopRecordClaim>((resolve, reject) => {
    let transaction: IDBTransaction;
    try {
      transaction = db.transaction(WEB_POP_STORE, "readwrite");
    } catch (err) {
      reject(err);
      return;
    }

    let settled = false;
    let stored: unknown;
    let created = false;
    const fail = (err: unknown): void => {
      if (settled) return;
      settled = true;
      reject(err);
    };

    transaction.oncomplete = () => {
      if (settled) return;
      if (stored === undefined) {
        fail(new Error("PoP 密钥读写事务已提交但未得到记录"));
        return;
      }
      settled = true;
      resolve({ created, record: stored });
    };
    transaction.onerror = () => {
      fail(transaction.error ?? new Error("PoP 密钥读写事务失败"));
    };
    transaction.onabort = () => {
      fail(transaction.error ?? new Error("PoP 密钥读写事务被中止"));
    };

    try {
      const store = transaction.objectStore(WEB_POP_STORE);
      const getRequest = store.get(appUserId);
      getRequest.onerror = () => {
        /* 由 transaction.onerror / onabort 统一 reject */
      };
      getRequest.onsuccess = () => {
        if (settled) return;
        try {
          const existing = getRequest.result;
          if (existing !== undefined) {
            // 已有记录（持久化过的旧钥，或并发标签刚提交的胜者）：不 put，事务自动提交。
            stored = existing;
            return;
          }
          // 同一事务内追加 put：只有真正 commit 后 transaction.oncomplete 才会 resolve。
          const putRequest = store.put(candidate, appUserId);
          putRequest.onerror = () => {
            /* 由 transaction.onerror / onabort 统一 reject */
          };
          putRequest.onsuccess = () => {
            stored = candidate;
            created = true;
          };
        } catch (err) {
          try {
            transaction.abort();
          } catch {
            /* ignore */
          }
          fail(err);
        }
      };
    } catch (err) {
      try {
        transaction.abort();
      } catch {
        /* ignore */
      }
      fail(err);
    }
  });
}

async function loadOrCreateSigner(appUserId: string): Promise<PopSigner> {
  const factory = getIndexedDbFactory();
  if (!factory) {
    // fail-closed：没有持久化就不能签发。否则本次登记的 popKeyHash 刷新后无对应密钥，永久 409。
    throw new Error(
      "PoP 密钥存储不可用（IndexedDB 缺失），无法安全持久化设备密钥；未签发仅内存的临时密钥，请重试",
    );
  }

  let db: IDBDatabase;
  try {
    db = await openPopDb(factory);
  } catch (err) {
    // SecurityError（隐私模式/禁用存储）等确定性不可用与暂态错误一样 fail-closed，不发放临时钥。
    throw new Error(
      `PoP 密钥存储不可用，无法安全持久化设备密钥（未签发仅内存的临时密钥），请重试：${errorText(err)}`,
    );
  }

  try {
    let existing: unknown;
    try {
      existing = await readPopRecord(db, appUserId);
    } catch (err) {
      throw new Error(`读取 PoP 密钥失败，请重试：${errorText(err)}`);
    }
    // IndexedDB get 未命中返回 undefined；null 也视为损坏（不会由本模块写入）。
    if (existing !== undefined) return await signerFromStoredRecord(appUserId, existing);

    const generated = await generateSigner();
    let claim: PopRecordClaim;
    try {
      claim = await getOrAddPopRecord(db, appUserId, generated.record);
    } catch (err) {
      // 未确认持久化成功前绝不返回 signer；候选（含 noble 种子）随栈丢弃，下次调用重新生成并重试。
      throw new Error(`持久化 PoP 密钥失败（未签发仅内存的临时密钥），请重试：${errorText(err)}`);
    }
    if (claim.created) return generated.signer;
    // 并发标签已先提交：丢弃自己的候选（不返回它的 signer、不覆盖存储），只恢复胜者的持久记录。
    return await signerFromStoredRecord(appUserId, claim.record);
  } finally {
    try {
      db.close();
    } catch {
      /* ignore */
    }
  }
}

/**
 * 获取指定 appUserId 的 Web PoP signer（Promise 化）。
 * - 永不把其它 appUserId 的密钥拿来兜底；空 appUserId 直接拒绝。
 * - IndexedDB 中已有记录则恢复（不生成新钥匙）；缺失才生成并持久化。
 * - 持久化失败/存储不可用/坏记录/无随机源都会 reject（绝不返回仅内存 signer），
 *   且不缓存失败的 Promise，下一次调用可重试。
 * - 跨标签首次创建由存储层 readwrite 事务原子 get-or-add 裁决，所有标签得到同一把已落盘的钥匙。
 */
export function getWebPopSigner(appUserId: string): Promise<PopSigner> {
  if (typeof appUserId !== "string" || appUserId.length === 0) {
    return Promise.reject(
      new Error("getWebPopSigner 需要非空 appUserId，拒绝为未知身份生成或复用密钥"),
    );
  }
  const cached = signerCache.get(appUserId);
  if (cached) return cached;
  const pending = loadOrCreateSigner(appUserId);
  signerCache.set(appUserId, pending);
  // 仅清理失败缓存，让下次调用重试；不吞掉调用方看到的 rejection。
  void pending.catch(() => {
    if (signerCache.get(appUserId) === pending) signerCache.delete(appUserId);
  });
  return pending;
}

/**
 * 清空页面内存中的 signer 缓存（不删除 IndexedDB 中已持久化的密钥）。
 * 用于测试模拟「刷新页面」后仍能从 IndexedDB 恢复同一把钥匙，也可在排障时调用。
 */
export function clearWebPopSignerCache(): void {
  signerCache.clear();
}

/** 供自测/排障：一次 nonce 的字符集与长度是否符合服务端契约（8–128，[A-Za-z0-9_-]）。 */
export function isWebPopNonceShape(nonce: string): boolean {
  return NONCE_SHAPE.test(nonce);
}
