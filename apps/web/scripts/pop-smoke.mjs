/**
 * S5-1b Web 端 PoP 自测（零新增依赖，Node 20 运行）。
 *
 * 运行：pnpm --filter @ibd/web test:pop
 *   （等价于在 apps/web 下 node scripts/pop-smoke.mjs）
 *
 * 做法：
 * - 用 Vite（apps/web 已有 devDependency）的 SSR module runner 直接加载真实
 *   apps/web/src/lib/web-pop.ts、@ibd/api-client，以及 ParseBatch.tsx / SkillCommunity.tsx 的导出接入函数
 *   （不打包、不复制源码、不 mock 签名逻辑；仅外部化 CJS 的 react 运行时）。
 * - 用内存版 IndexedDB 垫片（结构化克隆，模拟真实浏览器持久化）覆盖 web-pop.ts 的
 *   IndexedDB 读写/升级/恢复路径；Node 20.20.2 的 WebCrypto 原生支持 Ed25519，
 *   因此真实走 WebCrypto non-extractable CryptoKey → IndexedDB 路径；随后用降级
 *   crypto 垫片额外覆盖 noble 回退路径；IndexedDB 缺失/打开失败/写入失败时断言 fail-closed，
 *   恢复存储后重试可成功；两个独立模块实例并发首次创建覆盖 WebCrypto 与 noble 两种形态的原子 get-or-add。
 * - 额外加载真实的 ParseBatch.tsx / SkillCommunity.tsx，通过它们导出的接入函数与 mock fetch/localStorage
 *   验证页面不会在持久化失败时调用 Session API，并验证成功后的会话三元组与自动 X-PoP。
 * - 验签用 node:crypto verify(null, bytes, key, sig)，公钥从裸 32 字节补 SPKI 头，
 *   与 services/api/src/auth/device-pop.ts 的 verifyEd25519 等价（Node 原生实现）。
 */
import { createPublicKey, verify as nodeVerify } from "node:crypto";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { createServer } from "vite";

const here = dirname(fileURLToPath(import.meta.url));
const webRoot = resolve(here, "..");

const DB_NAME = "ibd-pop";
const STORE_NAME = "ibd-pop-keys";
const SPKI_PREFIX = Buffer.from("302a300506032b6570032100", "hex");
const B64_PUB_RE = /^[A-Za-z0-9+/]{43}=$/;
const B64_SIG_RE = /^[A-Za-z0-9+/]{86}==$/;
const NONCE_RE = /^[A-Za-z0-9_-]{22}$/;

// ---------------------------------------------------------------------------
// 断言与输出
// ---------------------------------------------------------------------------
const passed = [];
function check(cond, message) {
  if (!cond) throw new Error("FAIL: " + message);
  passed.push(message);
}

// ---------------------------------------------------------------------------
// 内存 IndexedDB 垫片（只实现 web-pop.ts 用到的 open/upgrade/transaction/get/put）
// 读写均做 structuredClone，确保 CryptoKey 真的经过“结构化克隆持久化”路径。
// ---------------------------------------------------------------------------
/**
 * 持久化存储语义（比首轮垫片更贴近真实浏览器）：
 * - databases 是按库名共享的 backing store；每次 open 返回独立连接（两个标签各有连接，互不关闭对方的连接）。
 * - 每个库一条事务队列：只读/读写事务按创建顺序串行调度（真实 IndexedDB 对重叠 scope 的 readwrite
 *   事务串行执行，后者在前者 commit 后才会读到数据）。这样跨标签竞态可被确定性地复现与验证。
 * - 每次 get/put 都是一个异步请求；get 命中返回 structuredClone（CryptoKey 真的走结构化克隆）；put 写入
 *   structuredClone；请求失败会触发 request.onerror → transaction.onerror → transaction.onabort。
 */
function createFakeIndexedDB() {
  const databases = new Map();
  const control = {
    failNextOpen: null,
    failNextRead: null,
    failNextWrite: null,
    openCount: 0,
    readCount: 0,
    writeCount: 0,
    transactionCounts: { readonly: 0, readwrite: 0 },
  };

  function makeError(name, message) {
    const err = new Error(message || name);
    err.name = name;
    return err;
  }

  function pump(state) {
    if (state.running) return;
    const next = state.queue.shift();
    if (!next) return;
    state.running = true;
    next();
  }

  function completeTransaction(tx, state) {
    if (tx._finished) return;
    tx._finished = true;
    if (tx.oncomplete) tx.oncomplete({ target: tx });
    state.running = false;
    queueMicrotask(() => pump(state));
  }

  function abortTransaction(tx, state, error, request) {
    if (tx._finished) return;
    tx._finished = true;
    tx.error = error;
    if (request) {
      request.error = error;
      if (request.onerror) request.onerror({ target: request });
    }
    if (tx.onerror) tx.onerror({ target: tx });
    if (tx.onabort) tx.onabort({ target: tx });
    state.running = false;
    queueMicrotask(() => pump(state));
  }

  class FakeDatabase {
    constructor(name, state, version) {
      this.name = name;
      this._state = state;
      this.version = version;
      this._closed = false;
      this.onversionchange = null;
      this.objectStoreNames = {
        contains: (n) => this._state.stores.has(n),
      };
    }

    createObjectStore(name) {
      if (this._state.stores.has(name)) throw makeError("ConstraintError", "store exists");
      this._state.stores.set(name, new Map());
      return { name };
    }

    close() {
      this._closed = true;
    }

    transaction(storeName, mode = "readonly") {
      if (this._closed) throw makeError("InvalidStateError", "database is closed");
      if (mode !== "readonly" && mode !== "readwrite")
        throw makeError("TypeError", "invalid transaction mode");
      const storeMap = this._state.stores.get(storeName);
      if (!storeMap) throw makeError("NotFoundError", "object store not found");
      control.transactionCounts[mode] = (control.transactionCounts[mode] || 0) + 1;
      return enqueueTransaction(this._state, storeName, mode, storeMap);
    }
  }

  function enqueueTransaction(state, storeName, mode, storeMap) {
    const tx = {
      mode,
      oncomplete: null,
      onerror: null,
      onabort: null,
      error: null,
      _ops: [],
      _started: false,
      _finished: false,
      _aborted: false,
    };
    const makeRequest = () => ({ result: undefined, error: null, onsuccess: null, onerror: null });
    const store = {
      get(key) {
        const req = makeRequest();
        tx._ops.push({ type: "get", key, req });
        return req;
      },
      put(value, key) {
        const req = makeRequest();
        tx._ops.push({ type: "put", value, key, req });
        return req;
      },
    };
    tx.objectStore = (n) => {
      if (n !== storeName) throw makeError("NotFoundError", "object store not found");
      return store;
    };
    // 真正的 IDBTransaction.abort 是排队的：当前事件处理器返回后事务才中止并触发 onabort。
    tx.abort = () => {
      if (tx._finished || tx._aborted) return;
      tx._aborted = true;
      tx.error = makeError("AbortError", "transaction aborted");
    };

    const run = () => {
      tx._started = true;
      let index = 0;
      const step = () => {
        if (tx._finished) return;
        if (tx._aborted) {
          abortTransaction(tx, state, tx.error || makeError("AbortError", "transaction aborted"));
          return;
        }
        if (index >= tx._ops.length) {
          completeTransaction(tx, state);
          return;
        }
        const op = tx._ops[index++];
        const req = op.req;
        if (op.type === "get") {
          control.readCount += 1;
          if (control.failNextRead) {
            const err = control.failNextRead;
            control.failNextRead = null;
            abortTransaction(tx, state, err, req);
            return;
          }
          try {
            if (storeMap.has(op.key)) req.result = structuredClone(storeMap.get(op.key));
          } catch (err) {
            abortTransaction(tx, state, err, req);
            return;
          }
          if (req.onsuccess) req.onsuccess({ target: req });
          queueMicrotask(step);
          return;
        }
        // put
        control.writeCount += 1;
        if (control.failNextWrite) {
          const err = control.failNextWrite;
          control.failNextWrite = null;
          abortTransaction(tx, state, err, req);
          return;
        }
        try {
          const cloned = structuredClone(op.value);
          storeMap.set(op.key, cloned);
          req.result = op.key;
        } catch (err) {
          abortTransaction(tx, state, err, req);
          return;
        }
        if (req.onsuccess) req.onsuccess({ target: req });
        queueMicrotask(step);
      };
      queueMicrotask(step);
    };

    state.queue.push(run);
    queueMicrotask(() => pump(state));
    return tx;
  }

  const factory = {
    open(name, version = 1) {
      control.openCount += 1;
      if (control.throwOnOpen) {
        const err = control.throwOnOpen;
        control.throwOnOpen = null;
        throw err;
      }
      const req = {
        result: undefined,
        error: null,
        onsuccess: null,
        onerror: null,
        onupgradeneeded: null,
        onblocked: null,
      };
      queueMicrotask(() => {
        if (control.failNextOpen) {
          const err = control.failNextOpen;
          control.failNextOpen = null;
          req.error = err;
          if (req.onerror) req.onerror({ target: req });
          return;
        }
        let state = databases.get(name);
        const oldVersion = state ? state.version : 0;
        if (!state) {
          state = { version: 0, stores: new Map(), queue: [], running: false };
          databases.set(name, state);
        }
        if (oldVersion > version) {
          req.error = makeError("VersionError", "requested version is older than existing version");
          if (req.onerror) req.onerror({ target: req });
          return;
        }
        const connection = new FakeDatabase(name, state, oldVersion || version);
        req.result = connection;
        try {
          if (oldVersion < version) {
            state.version = version;
            connection.version = version;
            if (req.onupgradeneeded)
              req.onupgradeneeded({ target: req, oldVersion, newVersion: version });
          }
          if (req.onsuccess) req.onsuccess({ target: req });
        } catch (err) {
          req.error = err;
          if (req.onerror) req.onerror({ target: req });
        }
      });
      return req;
    },
  };

  control.factory = factory;
  control.inspect = (dbName, storeName, key) => {
    const state = databases.get(dbName);
    const store = state ? state.stores.get(storeName) : undefined;
    return store && store.has(key) ? store.get(key) : undefined;
  };
  control.inject = (dbName, storeName, key, value) => {
    const state = databases.get(dbName);
    if (!state) throw new Error("inject: database missing");
    const store = state.stores.get(storeName);
    if (!store) throw new Error("inject: store missing");
    store.set(key, structuredClone(value));
  };
  return control;
}

// ---------------------------------------------------------------------------
// 全局环境安装/恢复（Node 20 globalThis.crypto 可配置）
// ---------------------------------------------------------------------------
function installGlobal(name, value) {
  const desc = Object.getOwnPropertyDescriptor(globalThis, name);
  Object.defineProperty(globalThis, name, {
    value,
    configurable: true,
    writable: true,
    enumerable: desc ? desc.enumerable : true,
  });
  return desc;
}
function restoreGlobal(name, desc) {
  if (desc) Object.defineProperty(globalThis, name, desc);
  else delete globalThis[name];
}

function namedError(name, message) {
  const err = new Error(message || name);
  err.name = name;
  return err;
}

// ---------------------------------------------------------------------------
// node:crypto 侧验签（等价于服务端 verifyEd25519：裸 32B 公钥补 SPKI 头）
// ---------------------------------------------------------------------------
function verifyWithNode(pubB64, data, sigB64) {
  try {
    if (typeof pubB64 !== "string" || typeof sigB64 !== "string") return false;
    const raw = Buffer.from(pubB64, "base64");
    const sig = Buffer.from(sigB64, "base64");
    if (raw.length !== 32 || sig.length !== 64) return false;
    const key = createPublicKey({
      key: Buffer.concat([SPKI_PREFIX, raw]),
      format: "der",
      type: "spki",
    });
    return nodeVerify(null, Buffer.from(data, "utf8"), key, sig);
  } catch {
    return false;
  }
}

function flipFirstSigBit(sigB64) {
  const bytes = Buffer.from(sigB64, "base64");
  bytes[0] = bytes[0] ^ 0x01;
  return bytes.toString("base64");
}

function flipLastChar(nonce) {
  const last = nonce.charAt(nonce.length - 1);
  return nonce.slice(0, -1) + (last === "A" ? "B" : "A");
}

function decodeBase64UrlNoPad(str) {
  const padded = str.replace(/-/g, "+").replace(/_/g, "/") + "==";
  return Buffer.from(padded, "base64");
}

function parseXPop(value) {
  if (typeof value !== "string") return null;
  const dot = value.indexOf(".");
  if (dot <= 0 || dot !== value.lastIndexOf(".")) return null;
  return { nonce: value.slice(0, dot), signature: value.slice(dot + 1) };
}

/** 供页面导出函数运行时回归使用的内存 localStorage（只实现页面/身份代码用到的 API）。 */
function createFakeLocalStorage(initial = {}) {
  const data = new Map(Object.entries(initial).map(([k, v]) => [String(k), String(v)]));
  return {
    getItem(key) {
      const k = String(key);
      return data.has(k) ? data.get(k) : null;
    },
    setItem(key, value) {
      data.set(String(key), String(value));
    },
    removeItem(key) {
      data.delete(String(key));
    },
    clear() {
      data.clear();
    },
    key(index) {
      return Array.from(data.keys())[index] ?? null;
    },
    get length() {
      return data.size;
    },
  };
}

/** 包一层 globalThis.crypto 以计数 generateKey 调用；可强制 WebCrypto Ed25519 不支持以覆盖 noble 竞态路径。 */
function createCountingCrypto(realCrypto, state, forceUnsupported) {
  const realSubtle = realCrypto.subtle;
  const subtle = new Proxy(realSubtle, {
    get(target, prop) {
      if (prop === "generateKey") {
        return async (...args) => {
          state.generateKeyCalls += 1;
          if (forceUnsupported) {
            throw namedError(
              "NotSupportedError",
              "simulated: WebCrypto Ed25519 unsupported during race",
            );
          }
          return await target.generateKey(...args);
        };
      }
      const value = Reflect.get(target, prop, target);
      return typeof value === "function" ? value.bind(target) : value;
    },
  });
  return {
    getRandomValues: (array) => realCrypto.getRandomValues(array),
    subtle,
  };
}

// ---------------------------------------------------------------------------
// 主流程
// ---------------------------------------------------------------------------
let server;
let indexedDBDesc;
const originalCryptoDesc = Object.getOwnPropertyDescriptor(globalThis, "crypto");
let fake;

try {
  fake = createFakeIndexedDB();
  indexedDBDesc = installGlobal("indexedDB", fake.factory);

  server = await createServer({
    root: webRoot,
    configFile: false,
    logLevel: "silent",
    appType: "custom",
    server: { middlewareMode: true, hmr: false, watch: null },
    // api-client 是 TS 源码需走 Vite 转换；react/react/jsx-runtime 是 CJS，外部化交给 Node 原生 require。
    // 若整个 SSR 都 noExternal，Vite 5 会把 React 的 CJS 入口当 ESM eval 触发 `module is not defined`。
    ssr: { noExternal: ["@ibd/api-client"], external: ["react", "react/jsx-runtime"] },
    optimizeDeps: { noDiscovery: true },
  });
  const webPop = await server.ssrLoadModule("/src/lib/web-pop.ts");
  const api = await server.ssrLoadModule("@ibd/api-client");
  const { getWebPopSigner, clearWebPopSignerCache, isWebPopNonceShape } = webPop;
  const {
    createEd25519PopSigner,
    createSessionProof,
    createPopHeader,
    popRequestPath,
    createClient,
  } = api;

  check(
    typeof getWebPopSigner === "function" && typeof createEd25519PopSigner === "function",
    "通过 Vite SSR 加载真实 web-pop.ts 与 @ibd/api-client",
  );

  // ---- 0) 探测 Node 20 WebCrypto 是否原生支持 Ed25519 ----
  const realCrypto = globalThis.crypto;
  let webCryptoEd25519 = false;
  try {
    const kp = await realCrypto.subtle.generateKey({ name: "Ed25519" }, false, ["sign"]);
    const spki = new Uint8Array(await realCrypto.subtle.exportKey("spki", kp.publicKey));
    const probeSig = new Uint8Array(
      await realCrypto.subtle.sign(
        { name: "Ed25519" },
        kp.privateKey,
        new TextEncoder().encode("probe"),
      ),
    );
    webCryptoEd25519 =
      spki.length === 44 && probeSig.length === 64 && kp.privateKey.extractable === false;
  } catch {
    webCryptoEd25519 = false;
  }
  const primaryPath = webCryptoEd25519 ? "webcrypto" : "noble-fallback";
  const expectedRecordType = webCryptoEd25519 ? "webcrypto" : "noble";

  // ---- 1) 两套 appUserId 各自生成/持久化独立密钥 ----
  const uidA = "web-uid-7f3a9c2e1b4d"; // ParseBatch 的 ibd_web_uid 形态
  const uidB = "4b9e2f6a-1c3d-4e5f-8a7b-9c0d1e2f3a4b"; // SkillCommunity 的 ibd_app_user_uuid 形态
  const signerA = await getWebPopSigner(uidA);
  const signerB = await getWebPopSigner(uidB);
  const pubA = await signerA.publicKeyB64();
  const pubB = await signerB.publicKeyB64();

  check(
    B64_PUB_RE.test(pubA) && Buffer.from(pubA, "base64").length === 32,
    "Web signer 公钥为裸 32 字节 standard base64（44 字符）",
  );
  check(
    B64_PUB_RE.test(pubB) && pubA !== pubB,
    "不同 appUserId（ibd_web_uid / ibd_app_user_uuid）各自生成不同公钥",
  );
  check(
    typeof pubA === "string" &&
      typeof signerA.sign === "function" &&
      typeof signerA.nextNonce === "function" &&
      typeof signerA.publicKeyB64 === "function",
    "getWebPopSigner 返回符合 PopSigner 契约的对象",
  );

  const recA = fake.inspect(DB_NAME, STORE_NAME, uidA);
  const recB = fake.inspect(DB_NAME, STORE_NAME, uidB);
  check(!!recA && !!recB, "密钥记录按 appUserId 分别写入 IndexedDB ibd-pop-keys");
  check(
    recA.type === expectedRecordType && recB.type === expectedRecordType,
    "密钥记录带类型标记 type=" + expectedRecordType,
  );
  if (expectedRecordType === "webcrypto") {
    check(
      recA.privateKey &&
        recA.privateKey.type === "private" &&
        recA.privateKey.algorithm.name === "Ed25519",
      "WebCrypto 记录持久化了 Ed25519 私钥 CryptoKey",
    );
    check(recA.privateKey.extractable === false, "WebCrypto 私钥不可导出（extractable=false）");
    check(
      recA.publicKey && recA.publicKey.type === "public",
      "WebCrypto 记录持久化了对应公钥 CryptoKey",
    );
  } else {
    check(
      typeof recA.privateKeySeed === "string" &&
        Buffer.from(recA.privateKeySeed, "base64").length === 32,
      "noble 记录持久化了裸 32B 私钥种子（base64）",
    );
  }

  // ---- 2) 同一 appUserId 连续调用复用同一 signer/公钥；清内存缓存后从 IndexedDB 恢复 ----
  const signerA_again = await getWebPopSigner(uidA);
  check(
    signerA_again === signerA && (await signerA_again.publicKeyB64()) === pubA,
    "同一 appUserId 连续调用返回同一 signer/公钥",
  );
  const writesBeforeReload = fake.writeCount;
  clearWebPopSignerCache(); // 模拟刷新页面：仅清内存，不动 IndexedDB
  const signerA_reloaded = await getWebPopSigner(uidA);
  const pubA_reloaded = await signerA_reloaded.publicKeyB64();
  check(signerA_reloaded !== signerA, "清内存缓存后确实重新走 IndexedDB 加载（新对象）");
  check(pubA_reloaded === pubA, "刷新后从 IndexedDB 恢复同一把钥匙（同公钥）");
  check(fake.writeCount === writesBeforeReload, "已有记录恢复时不重写/不轮换密钥");
  const recA_after = fake.inspect(DB_NAME, STORE_NAME, uidA);
  check(recA_after.type === expectedRecordType, "恢复后记录类型仍为 " + expectedRecordType);

  // 并发首次调用：同一 uid 只生成一把钥匙
  const uidC = "web-uid-concurrent-" + Date.now();
  const writesBeforeC = fake.writeCount;
  const [signerC1, signerC2] = await Promise.all([getWebPopSigner(uidC), getWebPopSigner(uidC)]);
  check(signerC1 === signerC2, "并发首次 getWebPopSigner(uid) 复用同一个 Promise/signer");
  check(
    (await signerC1.publicKeyB64()).length === 44 && fake.writeCount === writesBeforeC + 1,
    "并发首次只写入一次密钥记录",
  );

  // 空 appUserId 不得生成/借用任意密钥
  let emptyRejected = false;
  try {
    await getWebPopSigner("");
  } catch (e) {
    emptyRejected = /非空 appUserId/.test(String(e && e.message));
  }
  check(emptyRejected, "空 appUserId 被拒绝（不借用其它身份密钥）");

  // ---- 3) 会话三元组：字段格式、Node 侧验签正/负例 ----
  const proof = await createSessionProof(signerA_reloaded, uidA);
  check(
    B64_PUB_RE.test(proof.devicePubKey) && proof.devicePubKey === pubA,
    "会话三元组 devicePubKey = 该 uid signer 的 32B 裸公钥 base64",
  );
  check(
    NONCE_RE.test(proof.popNonce) && decodeBase64UrlNoPad(proof.popNonce).length === 16,
    "popNonce 为 16 字节随机数的 base64url（无填充，22 字符）",
  );
  check(
    B64_SIG_RE.test(proof.popSignature) && Buffer.from(proof.popSignature, "base64").length === 64,
    "popSignature 为 64 字节 Ed25519 签名的 standard base64（88 字符）",
  );
  const sessionPayload = uidA + "|" + proof.popNonce;
  check(
    verifyWithNode(proof.devicePubKey, sessionPayload, proof.popSignature) === true,
    "node:crypto verify(null, bytes, key, sig) 验签会话三元组 → true（WebCrypto 路径）",
  );
  check(
    verifyWithNode(pubA, uidB + "|" + proof.popNonce, proof.popSignature) === false,
    "负例：换 appUserId（A 公钥验 B 的载荷）→ false",
  );
  check(
    verifyWithNode(pubA, uidA + "|" + flipLastChar(proof.popNonce), proof.popSignature) === false,
    "负例：篡改 nonce → false",
  );
  check(
    verifyWithNode(pubA, sessionPayload + "x", proof.popSignature) === false,
    "负例：篡改载荷 → false",
  );
  check(
    verifyWithNode(pubA, sessionPayload, flipFirstSigBit(proof.popSignature)) === false,
    "负例：篡改签名 → false",
  );
  check(
    verifyWithNode(pubB, sessionPayload, proof.popSignature) === false,
    "负例：换公钥（B 的公钥验 A 的签名）→ false",
  );

  const proofNext = await createSessionProof(signerA_reloaded, uidA);
  check(
    proofNext.popNonce !== proof.popNonce,
    "每次会话重新生成新随机 nonce（不复用上一次 nonce）",
  );
  check(
    verifyWithNode(pubA, uidA + "|" + proofNext.popNonce, proofNext.popSignature) === true,
    "第二次会话三元组同样通过 Node 验签",
  );

  // ---- 4) nextNonce 随机性/字符集；createPopHeader / popRequestPath 请求级签名 ----
  const n1 = await signerA_reloaded.nextNonce();
  const n2 = await signerA_reloaded.nextNonce();
  check(
    n1 !== n2 && NONCE_RE.test(n1) && NONCE_RE.test(n2),
    "nextNonce 两次不同且为 base64url 22 字符",
  );
  check(
    decodeBase64UrlNoPad(n1).length === 16 && decodeBase64UrlNoPad(n1).toString("base64url") === n1,
    "nextNonce base64url 可逆解码为 16 字节",
  );
  check(
    isWebPopNonceShape(n1) === true &&
      isWebPopNonceShape("short") === false &&
      isWebPopNonceShape("bad.char/xx") === false,
    "nonce 字符集/长度校验（8–128 [A-Za-z0-9_-]）",
  );
  check(
    popRequestPath("/api/v1/sync/data?foo=1#bar") === "/api/v1/sync/data" &&
      popRequestPath("/api/v1/x") === "/api/v1/x",
    "popRequestPath 去掉 query 与 hash",
  );

  const header1 = await createPopHeader(signerA_reloaded, "post", "/api/v1/sync/data?foo=1#bar");
  check(
    Object.keys(header1).length === 1 && typeof header1["X-PoP"] === "string",
    "createPopHeader 输出仅含 X-PoP 头",
  );
  const parsedHeader1 = parseXPop(header1["X-PoP"]);
  check(
    !!parsedHeader1 &&
      NONCE_RE.test(parsedHeader1.nonce) &&
      B64_SIG_RE.test(parsedHeader1.signature),
    "X-PoP 形态为 nonce.signatureBase64",
  );
  check(
    verifyWithNode(
      pubA,
      "POST|/api/v1/sync/data|" + parsedHeader1.nonce,
      parsedHeader1.signature,
    ) === true,
    "X-PoP 用 node:crypto 以 METHOD(pathname) 大写/nonce 验签 → true",
  );
  check(
    verifyWithNode(
      pubA,
      "get|/api/v1/sync/data|" + parsedHeader1.nonce,
      parsedHeader1.signature,
    ) === false,
    "负例：请求 X-PoP 篡改 METHOD → false",
  );
  check(
    verifyWithNode(
      pubA,
      "POST|/api/v1/sync/data?foo=1|" + parsedHeader1.nonce,
      parsedHeader1.signature,
    ) === false,
    "负例：请求 X-PoP 把 query 纳入签名载荷 → false",
  );
  check(
    verifyWithNode(
      pubA,
      "POST|/api/v1/sync/data|" + flipLastChar(parsedHeader1.nonce),
      parsedHeader1.signature,
    ) === false,
    "负例：请求 X-PoP 篡改 nonce → false",
  );
  const header2 = await createPopHeader(signerA_reloaded, "POST", "/api/v1/sync/data?x=2");
  const parsedHeader2 = parseXPop(header2["X-PoP"]);
  check(
    !!parsedHeader2 &&
      parsedHeader2.nonce !== parsedHeader1.nonce &&
      verifyWithNode(
        pubA,
        "POST|/api/v1/sync/data|" + parsedHeader2.nonce,
        parsedHeader2.signature,
      ) === true,
    "第二次请求 X-PoP 使用新 nonce 且验签通过",
  );

  // ---- 5) 通过真实 IbdApiClient + mock fetch 验证：会话 body 带三元组，带 token 的请求自动带 X-PoP ----
  const fetchCalls = [];
  function jsonResponse(obj) {
    return new Response(JSON.stringify(obj), {
      status: 200,
      headers: { "content-type": "application/json" },
    });
  }
  const mockFetch = async (input, init = {}) => {
    const url = typeof input === "string" ? input : String(input);
    fetchCalls.push({
      url,
      method: init.method,
      headers: { ...(init.headers || {}) },
      body: typeof init.body === "string" ? init.body : undefined,
    });
    if (url.endsWith("/auth/parse-session")) {
      return jsonResponse({
        accessToken: "test-access-token",
        expiresIn: "30m",
        tokenType: "Bearer",
        scope: "parse_session",
        appUserId: uidA,
        nonce: "server-issued-next-nonce",
      });
    }
    if (url.includes("/api/v1/labs")) return jsonResponse([]);
    return jsonResponse({ id: "job-1", status: "done" });
  };
  const client = createClient({
    baseUrl: "https://pop.test",
    appUserId: uidA,
    popSigner: signerA_reloaded,
    fetchImpl: mockFetch,
  });
  const sessionResp = await client.parseSession(proof);
  check(
    sessionResp.accessToken === "test-access-token" && client.popSigner === signerA_reloaded,
    "createClient({ popSigner }) 注入成功且会话 API 可解析 SessionResponse",
  );
  const call1 = fetchCalls[0];
  check(
    call1 && call1.url === "https://pop.test/api/v1/auth/parse-session" && call1.method === "POST",
    "parseSession(pop) 打到 /api/v1/auth/parse-session",
  );
  const body1 = JSON.parse(call1.body);
  check(
    body1.appUserId === uidA &&
      body1.devicePubKey === proof.devicePubKey &&
      body1.popNonce === proof.popNonce &&
      body1.popSignature === proof.popSignature,
    "会话请求 JSON body 含 appUserId + devicePubKey/popNonce/popSignature 三元组",
  );
  check(
    verifyWithNode(
      body1.devicePubKey,
      body1.appUserId + "|" + body1.popNonce,
      body1.popSignature,
    ) === true,
    "实际 HTTP body 中的三元组可被 node:crypto 验过",
  );
  check(
    !call1.headers.authorization && !call1.headers["X-PoP"],
    "无 token 的换会话请求不带 Authorization/X-PoP（X-PoP 仅用于已认证请求）",
  );
  client.setToken(sessionResp.accessToken);
  await client.getParseJob("job-1");
  await client.listLabs("p 1");
  const call2 = fetchCalls[1];
  const call3 = fetchCalls[2];
  check(
    call2 && call2.headers.authorization === "Bearer test-access-token",
    "setToken 后请求带 Bearer（token 仅存 client 内存）",
  );
  const xpop2 = parseXPop(call2 && call2.headers["X-PoP"]);
  const xpop3 = parseXPop(call3 && call3.headers["X-PoP"]);
  check(
    !!xpop2 &&
      verifyWithNode(pubA, "GET|/api/v1/parse/jobs/job-1|" + xpop2.nonce, xpop2.signature) === true,
    "带 token 的 GET /api/v1/parse/jobs/job-1 自动带可验证 X-PoP",
  );
  check(
    !!xpop3 && verifyWithNode(pubA, "GET|/api/v1/labs|" + xpop3.nonce, xpop3.signature) === true,
    "带 query 的 GET /api/v1/labs?patientId=… 的 X-PoP 只签 pathname（不含 query）",
  );
  check(xpop2.nonce !== xpop3.nonce, "每个受保护请求生成新的 X-PoP nonce");
  check(
    call2.headers["X-PoP"] !== call3.headers["X-PoP"],
    "两个受保护请求的 X-PoP 头不同（一次性随机）",
  );
  // setPopSigner 动态替换（ParseBatch/SkillCommunity 页面走 setPopSigner 注入路径）
  const client2 = createClient({
    baseUrl: "https://pop.test",
    appUserId: uidB,
    fetchImpl: mockFetch,
  });
  client2.setPopSigner(signerB);
  const popB = await createSessionProof(signerB, uidB);
  await client2.communitySession(popB);
  client2.setToken("token-b");
  await client2.getParseJob("job-b");
  const callB1 = fetchCalls[3];
  const callB2 = fetchCalls[4];
  const bodyB = JSON.parse(callB1.body);
  check(
    callB1.url === "https://pop.test/api/v1/auth/community-session" &&
      bodyB.appUserId === uidB &&
      bodyB.devicePubKey === pubB,
    "setPopSigner(signerB) + communitySession(popB) 使用 B 自己的 appUserId/公钥（不串用 A）",
  );
  check(
    verifyWithNode(pubB, uidB + "|" + bodyB.popNonce, bodyB.popSignature) === true &&
      verifyWithNode(pubA, uidB + "|" + bodyB.popNonce, bodyB.popSignature) === false,
    "B 的三元组仅能被 B 的公钥验过，A 的公钥验不过",
  );
  const xpopB = parseXPop(callB2.headers && callB2.headers["X-PoP"]);
  check(
    !!xpopB &&
      verifyWithNode(pubB, "GET|/api/v1/parse/jobs/job-b|" + xpopB.nonce, xpopB.signature) ===
        true &&
      verifyWithNode(pubA, "GET|/api/v1/parse/jobs/job-b|" + xpopB.nonce, xpopB.signature) ===
        false,
    "B 的受保护请求 X-PoP 仅由 B 公钥验过",
  );

  // ---- 6) 三端契约一致性：共享 api-client 的 noble/Node signer 与 Web signer 互验 ----
  const nobleNodeSigner = createEd25519PopSigner();
  const nobleNodePub = await nobleNodeSigner.publicKeyB64();
  const nobleNodeProof = await createSessionProof(nobleNodeSigner, "contract-node-user");
  check(
    B64_PUB_RE.test(nobleNodePub) &&
      B64_SIG_RE.test(nobleNodeProof.popSignature) &&
      (await nobleNodeProof.popNonce).length === 22,
    "共享 createEd25519PopSigner（noble/Node 路径）产出同格式三元组",
  );
  check(
    (await verifyWithNode(
      nobleNodePub,
      "contract-node-user|" + nobleNodeProof.popNonce,
      nobleNodeProof.popSignature,
    )) === true,
    "Node/noble signer 的会话三元组通过同一 node:crypto 验签",
  );
  const nobleNodeBadNonce = flipLastChar(nobleNodeProof.popNonce);
  check(
    (await verifyWithNode(
      nobleNodePub,
      "contract-node-user|" + nobleNodeBadNonce,
      nobleNodeProof.popSignature,
    )) === false,
    "负例：Node/noble 三元组篡改 nonce → false",
  );
  const nobleNodeHeader = await createPopHeader(nobleNodeSigner, "POST", "/api/v1/sync/data?x=1#y");
  const nobleNodeX = parseXPop(nobleNodeHeader["X-PoP"]);
  check(
    !!nobleNodeX &&
      verifyWithNode(
        nobleNodePub,
        "POST|/api/v1/sync/data|" + nobleNodeX.nonce,
        nobleNodeX.signature,
      ) === true,
    "共享 createPopHeader（noble 路径）输出通过同一 node:crypto 验签",
  );
  check(
    verifyWithNode(
      nobleNodePub,
      "POST|/api/v1/sync/data?x=1|" + nobleNodeX.nonce,
      nobleNodeX.signature,
    ) === false,
    "负例：共享 createPopHeader 把 query 纳入验签载荷 → false",
  );

  // ---- 7) 模拟 WebCrypto Ed25519 不可用 → noble 回退、种子持久化、刷新恢复 ----
  const noEdCrypto = {
    getRandomValues: (arr) => realCrypto.getRandomValues(arr),
    subtle: {
      generateKey: async () => {
        throw namedError("NotSupportedError", "simulated: Ed25519 WebCrypto unavailable");
      },
      exportKey: async () => {
        throw new Error("simulated: exportKey should not be reached");
      },
      sign: async () => {
        throw new Error("simulated: subtle.sign should not be reached");
      },
    },
  };
  installGlobal("crypto", noEdCrypto);
  let nobleFallbackPub;
  try {
    const uidNoble = "web-uid-noble-fallback";
    const nobleWebSigner = await getWebPopSigner(uidNoble);
    nobleFallbackPub = await nobleWebSigner.publicKeyB64();
    const recNoble = fake.inspect(DB_NAME, STORE_NAME, uidNoble);
    check(
      !!recNoble && recNoble.type === "noble",
      "WebCrypto Ed25519 不支持时回退 noble，记录标记 type=noble",
    );
    check(
      typeof recNoble.privateKeySeed === "string" &&
        /^[A-Za-z0-9+/]{43}=$/.test(recNoble.privateKeySeed) &&
        Buffer.from(recNoble.privateKeySeed, "base64").length === 32,
      "noble 回退把裸 32B 私钥种子以 base64 存入 IndexedDB",
    );
    check(
      recNoble.privateKey === undefined && recNoble.privateKeySeed !== pubA,
      "noble 记录不含可导出私钥 CryptoKey，只有种子字段",
    );
    const nobleProof = await createSessionProof(nobleWebSigner, uidNoble);
    check(
      B64_PUB_RE.test(nobleFallbackPub) && B64_SIG_RE.test(nobleProof.popSignature),
      "noble 回退路径产出同格式公钥/签名",
    );
    check(
      verifyWithNode(
        nobleFallbackPub,
        uidNoble + "|" + nobleProof.popNonce,
        nobleProof.popSignature,
      ) === true,
      "noble 回退路径会话签名通过 node:crypto 验签",
    );
    check(
      verifyWithNode(
        nobleFallbackPub,
        uidNoble + "|" + flipLastChar(nobleProof.popNonce),
        nobleProof.popSignature,
      ) === false,
      "负例：noble 回退路径篡改 nonce → false",
    );
    check(
      verifyWithNode(pubA, uidNoble + "|" + nobleProof.popNonce, nobleProof.popSignature) === false,
      "noble 回退密钥与 WebCrypto 身份 A 的公钥互相独立",
    );
    const nobleHeader = await createPopHeader(nobleWebSigner, "POST", "/api/v1/sync/data?x=1");
    const nobleX = parseXPop(nobleHeader["X-PoP"]);
    check(
      !!nobleX &&
        verifyWithNode(
          nobleFallbackPub,
          "POST|/api/v1/sync/data|" + nobleX.nonce,
          nobleX.signature,
        ) === true,
      "noble 回退路径 createPopHeader 通过 node:crypto 验签",
    );
    const nw1 = await nobleWebSigner.nextNonce();
    const nw2 = await nobleWebSigner.nextNonce();
    check(
      nw1 !== nw2 && NONCE_RE.test(nw1) && NONCE_RE.test(nw2),
      "noble 回退 signer.nextNonce 仍走 Web 随机源（两次不同，22 字符 base64url）",
    );
    clearWebPopSignerCache();
    const nobleWebSigner2 = await getWebPopSigner(uidNoble);
    check(
      nobleWebSigner2 !== nobleWebSigner &&
        (await nobleWebSigner2.publicKeyB64()) === nobleFallbackPub,
      "noble 回退种子刷新（清内存）后导入同一把钥匙（同公钥）",
    );
    const nobleProof2 = await createSessionProof(nobleWebSigner2, uidNoble);
    check(
      verifyWithNode(
        nobleFallbackPub,
        uidNoble + "|" + nobleProof2.popNonce,
        nobleProof2.popSignature,
      ) === true,
      "noble 回退恢复后的 signer 签名可通过 node:crypto 验签",
    );
  } finally {
    restoreGlobal("crypto", originalCryptoDesc);
  }

  // ---- 8) 持久化不可用/失败一律 fail-closed：不返回仅内存 signer、不写临时记录、清失败缓存可重试 ----
  // 8.1 全局 IndexedDB 缺失（无痕/被禁用）：不生成、不返回 signer，恢复后重试成功
  const uidNoDb = "web-uid-no-indexeddb";
  const writesBeforeNoDb = fake.writeCount;
  let noDbSigner = null;
  let noDbError = null;
  installGlobal("indexedDB", undefined);
  try {
    try {
      noDbSigner = await getWebPopSigner(uidNoDb);
    } catch (e) {
      noDbError = e;
    }
  } finally {
    installGlobal("indexedDB", fake.factory);
  }
  check(
    noDbSigner === null &&
      noDbError instanceof Error &&
      /IndexedDB 缺失/.test(noDbError.message) &&
      /未签发仅内存的临时密钥/.test(noDbError.message) &&
      /请重试/.test(noDbError.message),
    "IndexedDB 缺失时 getWebPopSigner 显式 reject（fail-closed），不返回仅内存 signer",
  );
  check(
    fake.writeCount === writesBeforeNoDb &&
      fake.inspect(DB_NAME, STORE_NAME, uidNoDb) === undefined,
    "IndexedDB 缺失时不生成/不写入任何临时密钥记录",
  );
  const noDbRetrySigner = await getWebPopSigner(uidNoDb);
  const noDbRetryPub = await noDbRetrySigner.publicKeyB64();
  const noDbRetryProof = await createSessionProof(noDbRetrySigner, uidNoDb);
  check(
    B64_PUB_RE.test(noDbRetryPub) &&
      fake.inspect(DB_NAME, STORE_NAME, uidNoDb)?.type === expectedRecordType &&
      verifyWithNode(
        noDbRetryPub,
        uidNoDb + "|" + noDbRetryProof.popNonce,
        noDbRetryProof.popSignature,
      ) === true,
    "IndexedDB 恢复后同一 uid 重试成功（失败 Promise 已清缓存），得到已持久化且通过 node:crypto 验签的 signer",
  );

  // 8.2 open 抛 SecurityError（隐私模式/禁用存储类）：同样不退回内存 signer，恢复后可重试
  const uidSecurity = "web-uid-security-error";
  fake.failNextOpen = namedError("SecurityError", "simulated private mode");
  let securitySigner = null;
  let securityError = null;
  try {
    securitySigner = await getWebPopSigner(uidSecurity);
  } catch (e) {
    securityError = e;
  }
  check(
    securitySigner === null &&
      securityError instanceof Error &&
      /PoP 密钥存储不可用/.test(securityError.message) &&
      /SecurityError/.test(securityError.message) &&
      /未签发仅内存的临时密钥/.test(securityError.message) &&
      /请重试/.test(securityError.message),
    "IndexedDB open 抛 SecurityError（隐私模式类）同样 fail-closed，不退回内存 signer",
  );
  check(
    fake.failNextOpen === null && fake.inspect(DB_NAME, STORE_NAME, uidSecurity) === undefined,
    "open SecurityError 后未生成/写入任何密钥记录",
  );
  const securityRetrySigner = await getWebPopSigner(uidSecurity);
  const securityRetryPub = await securityRetrySigner.publicKeyB64();
  const securityRetryProof = await createSessionProof(securityRetrySigner, uidSecurity);
  check(
    fake.inspect(DB_NAME, STORE_NAME, uidSecurity)?.type === expectedRecordType &&
      B64_PUB_RE.test(securityRetryPub) &&
      verifyWithNode(
        securityRetryPub,
        uidSecurity + "|" + securityRetryProof.popNonce,
        securityRetryProof.popSignature,
      ) === true,
    "open SecurityError 恢复后同一 uid 重试成功，只有持久化后的 signer 才会返回",
  );

  // 8.3 安全随机源缺失：fail-closed（不降级弱随机、不生成 signer）；恢复 crypto 后可重试
  const noRandomCrypto = {
    subtle: {
      generateKey: async () => {
        throw namedError("NotSupportedError", "simulated: no WebCrypto Ed25519");
      },
      exportKey: async () => {
        throw new Error("simulated: exportKey unreachable");
      },
      sign: async () => {
        throw new Error("simulated: subtle.sign unreachable");
      },
    },
  };
  installGlobal("crypto", noRandomCrypto);
  try {
    const uidNoRandom = "web-uid-no-csprng";
    let noRandomErr = null;
    try {
      await getWebPopSigner(uidNoRandom);
    } catch (e) {
      noRandomErr = e;
    }
    check(
      noRandomErr instanceof Error &&
        /缺少安全随机源 crypto\.getRandomValues/.test(noRandomErr.message),
      "缺少 crypto.getRandomValues 时 getWebPopSigner 显式 fail-closed（说明无安全随机源）",
    );
    check(
      fake.inspect(DB_NAME, STORE_NAME, uidNoRandom) === undefined,
      "fail-closed 时没有生成/写入任何弱随机密钥记录",
    );
    let noNonceErr = null;
    try {
      await signerA_reloaded.nextNonce();
    } catch (e) {
      noNonceErr = e;
    }
    check(
      noNonceErr instanceof Error &&
        /缺少安全随机源 crypto\.getRandomValues/.test(noNonceErr.message),
      "已有 WebCrypto signer 在缺少 CSPRNG 时 nextNonce 也显式 fail-closed，不降级 Math.random",
    );
  } finally {
    restoreGlobal("crypto", originalCryptoDesc);
  }
  const noRandomRetrySigner = await getWebPopSigner("web-uid-no-csprng");
  const noRandomRetryPub = await noRandomRetrySigner.publicKeyB64();
  const noRandomRetryProof = await createSessionProof(noRandomRetrySigner, "web-uid-no-csprng");
  check(
    fake.inspect(DB_NAME, STORE_NAME, "web-uid-no-csprng")?.type === expectedRecordType &&
      B64_PUB_RE.test(noRandomRetryPub) &&
      verifyWithNode(
        noRandomRetryPub,
        "web-uid-no-csprng|" + noRandomRetryProof.popNonce,
        noRandomRetryProof.popSignature,
      ) === true,
    "缺少随机源失败后恢复 crypto，重试得到已持久化且可验签的独立 signer（失败缓存已清）",
  );

  // 8.4 暂态 open 错误（UnknownError）：第一次显式失败，第二次重试成功，失败的 Promise 未被缓存
  fake.failNextOpen = namedError("UnknownError", "simulated transient open failure");
  const uidRetry = "web-uid-transient-retry";
  let transientError = null;
  let transientSigner = null;
  try {
    transientSigner = await getWebPopSigner(uidRetry);
  } catch (e) {
    transientError = e;
  }
  check(
    transientSigner === null &&
      transientError instanceof Error &&
      /PoP 密钥存储不可用/.test(transientError.message) &&
      /未签发仅内存的临时密钥/.test(transientError.message) &&
      /请重试/.test(transientError.message) &&
      /UnknownError/.test(transientError.message),
    "IndexedDB 暂态打开错误显式 reject 并提示可重试（不静默吞错、不返回内存 signer）",
  );
  check(
    fake.inspect(DB_NAME, STORE_NAME, uidRetry) === undefined,
    "暂态 open 失败没有留下密钥记录",
  );
  const retrySigner = await getWebPopSigner(uidRetry);
  const retryPub = await retrySigner.publicKeyB64();
  check(
    B64_PUB_RE.test(retryPub) &&
      fake.inspect(DB_NAME, STORE_NAME, uidRetry).type === expectedRecordType,
    "暂态失败后下一次 getWebPopSigner 重试成功并持久化正确类型记录",
  );
  const retryProof = await createSessionProof(retrySigner, uidRetry);
  check(
    verifyWithNode(retryPub, uidRetry + "|" + retryProof.popNonce, retryProof.popSignature) ===
      true,
    "重试得到的 signer 签名可通过 node:crypto 验签",
  );

  // 8.5 暂态 read 错误：不得误判为未命中而生成新钥匙；重试后恢复同一公钥
  const writesBeforeReadError = fake.writeCount;
  clearWebPopSignerCache(); // 清掉 retrySigner 的内存缓存，强制下一次调用真实读 IndexedDB
  fake.failNextRead = namedError("UnknownError", "simulated transient read failure");
  let readError = null;
  let readErrSigner = null;
  try {
    readErrSigner = await getWebPopSigner(uidRetry);
  } catch (e) {
    readError = e;
  }
  check(
    readErrSigner === null &&
      readError instanceof Error &&
      /读取 PoP 密钥失败，请重试/.test(readError.message),
    "IndexedDB 暂态读取错误显式 reject 并提示可重试",
  );
  check(fake.writeCount === writesBeforeReadError, "读取失败时没有生成/覆盖新密钥");
  const recoveredSigner = await getWebPopSigner(uidRetry);
  check(
    recoveredSigner !== retrySigner && (await recoveredSigner.publicKeyB64()) === retryPub,
    "读取失败重试后恢复原持久化密钥（同公钥，不轮换身份）",
  );

  // 8.6 put 失败（QuotaExceededError）：事务中止、无记录、不返回 signer；恢复后可重试
  const uidWriteFail = "web-uid-write-fail";
  const writesBeforeWriteError = fake.writeCount;
  fake.failNextWrite = namedError("QuotaExceededError", "simulated quota");
  let writeFailSigner = null;
  let writeFailError = null;
  try {
    writeFailSigner = await getWebPopSigner(uidWriteFail);
  } catch (e) {
    writeFailError = e;
  }
  check(
    writeFailSigner === null &&
      writeFailError instanceof Error &&
      /持久化 PoP 密钥失败/.test(writeFailError.message) &&
      /未签发仅内存的临时密钥/.test(writeFailError.message) &&
      /QuotaExceededError/.test(writeFailError.message) &&
      /请重试/.test(writeFailError.message),
    "IndexedDB 写入失败（QuotaExceededError）显式 reject，绝不返回仅内存 signer",
  );
  check(
    fake.failNextWrite === null &&
      fake.writeCount === writesBeforeWriteError + 1 &&
      fake.inspect(DB_NAME, STORE_NAME, uidWriteFail) === undefined,
    "写入失败事务已中止，没有留下半成品/临时密钥记录",
  );
  const writeRetrySigner = await getWebPopSigner(uidWriteFail);
  const writeRetryPub = await writeRetrySigner.publicKeyB64();
  const writeRetryProof = await createSessionProof(writeRetrySigner, uidWriteFail);
  check(
    fake.inspect(DB_NAME, STORE_NAME, uidWriteFail)?.type === expectedRecordType &&
      B64_PUB_RE.test(writeRetryPub) &&
      verifyWithNode(
        writeRetryPub,
        uidWriteFail + "|" + writeRetryProof.popNonce,
        writeRetryProof.popSignature,
      ) === true,
    "写入失败恢复存储后同一 uid 重试成功，得到已持久化且可验签的新 signer",
  );

  // 8.7 同页同 uid 并发调用共享同一持久化失败：两个调用者都 reject、候选不返回/不写入，重试后均可恢复
  const uidWriteFailShared = "web-uid-write-fail-shared";
  const writesBeforeSharedWrite = fake.writeCount;
  fake.failNextWrite = namedError("QuotaExceededError", "simulated quota shared");
  const sharedOutcomes = await Promise.allSettled([
    getWebPopSigner(uidWriteFailShared),
    getWebPopSigner(uidWriteFailShared),
  ]);
  const sharedBothRejected = sharedOutcomes.every((o) => o.status === "rejected");
  check(
    sharedBothRejected &&
      sharedOutcomes[0].reason instanceof Error &&
      /持久化 PoP 密钥失败/.test(sharedOutcomes[0].reason.message) &&
      sharedOutcomes[0].reason === sharedOutcomes[1].reason,
    "同页并发调用共享同一持久化失败：两个调用者都 reject，不返回候选 signer",
  );
  check(
    fake.writeCount === writesBeforeSharedWrite + 1 &&
      fake.inspect(DB_NAME, STORE_NAME, uidWriteFailShared) === undefined,
    "并发失败只尝试一次 put，存储中无记录",
  );
  const sharedRetrySigner1 = await getWebPopSigner(uidWriteFailShared);
  const sharedRetrySigner2 = await getWebPopSigner(uidWriteFailShared);
  check(
    sharedRetrySigner1 === sharedRetrySigner2 &&
      fake.inspect(DB_NAME, STORE_NAME, uidWriteFailShared)?.type === expectedRecordType &&
      B64_PUB_RE.test(await sharedRetrySigner1.publicKeyB64()),
    "并发失败清缓存后重试成功、同 uid 恢复复用同一持久化 signer",
  );

  // 损坏记录：显式拒绝，绝不静默换成新钥匙或覆盖既有记录
  const uidCorrupt = "web-uid-corrupt-record";
  fake.inject(DB_NAME, STORE_NAME, uidCorrupt, {
    type: "noble",
    privateKeySeed: "not-a-32-byte-seed!!",
  });
  let corruptErr1 = null;
  try {
    await getWebPopSigner(uidCorrupt);
  } catch (e) {
    corruptErr1 = e;
  }
  check(
    corruptErr1 instanceof Error && /拒绝静默生成新密钥/.test(corruptErr1.message),
    "损坏的密钥记录显式报错（不静默生成/借用新钥匙）",
  );
  check(
    fake.inspect(DB_NAME, STORE_NAME, uidCorrupt).privateKeySeed === "not-a-32-byte-seed!!",
    "损坏记录未被覆盖或静默轮换",
  );
  let corruptErr2 = null;
  try {
    await getWebPopSigner(uidCorrupt);
  } catch (e) {
    corruptErr2 = e;
  }
  check(
    corruptErr2 instanceof Error && /拒绝静默生成新密钥/.test(corruptErr2.message),
    "失败结果未缓存为可用 signer，重试仍显式失败",
  );

  // 未知类型记录同样拒绝
  const uidUnknown = "web-uid-unknown-type";
  fake.inject(DB_NAME, STORE_NAME, uidUnknown, { type: "weird", privateKeySeed: "x" });
  let unknownErr = null;
  try {
    await getWebPopSigner(uidUnknown);
  } catch (e) {
    unknownErr = e;
  }
  check(
    unknownErr instanceof Error && /拒绝静默生成新密钥/.test(unknownErr.message),
    "未知密钥类型记录显式拒绝而非猜类型",
  );

  // 最后再确认：恢复真实 crypto 后，A 的 webcrypto 记录（若平台支持）仍恢复同一把钥匙
  clearWebPopSignerCache();
  const finalSignerA = await getWebPopSigner(uidA);
  check(
    (await finalSignerA.publicKeyB64()) === pubA,
    "测试结束前再次从 IndexedDB 恢复 A，公钥仍与首次一致",
  );

  // ---- 9) 跨标签首次创建：两个独立标签（独立 web-pop 模块实例与 signerCache）同时首次加载同 uid ----
  // 存储垫片按库名共享 backing store，每次 open 返回独立连接，同一 store 的 readwrite 事务串行执行（同真实 IndexedDB）。
  const tabA = await server.ssrLoadModule("/src/lib/web-pop.ts?tab=race-a");
  const tabB = await server.ssrLoadModule("/src/lib/web-pop.ts?tab=race-b");
  check(
    tabA.getWebPopSigner !== getWebPopSigner &&
      tabB.getWebPopSigner !== getWebPopSigner &&
      tabA.getWebPopSigner !== tabB.getWebPopSigner,
    "跨标签回归使用两个独立 web-pop 模块实例（各自 signerCache，模拟两个浏览器标签）",
  );

  // 9.1 主路径（Node 20 WebCrypto Ed25519 可用时即非导出 CryptoKey → IndexedDB 路径）
  const raceCounts = { generateKeyCalls: 0 };
  installGlobal("crypto", createCountingCrypto(realCrypto, raceCounts, false));
  try {
    const uidRace = "web-uid-cross-tab-race-web";
    const writesBeforeRace = fake.writeCount;
    const [raceSignerA, raceSignerB] = await Promise.all([
      tabA.getWebPopSigner(uidRace),
      tabB.getWebPopSigner(uidRace),
    ]);
    const racePubA = await raceSignerA.publicKeyB64();
    const racePubB = await raceSignerB.publicKeyB64();
    const raceRecord = fake.inspect(DB_NAME, STORE_NAME, uidRace);
    check(
      raceCounts.generateKeyCalls === 2,
      "跨标签并发首次创建时两标签都各自生成了候选密钥（generateKey 实际调用 2 次，真实竞争窗口）",
    );
    check(
      raceSignerA !== raceSignerB && fake.writeCount === writesBeforeRace + 1,
      "竞争后只发生一次 put（败者未覆盖胜者记录）",
    );
    check(
      !!raceRecord &&
        raceRecord.type === expectedRecordType &&
        B64_PUB_RE.test(racePubA) &&
        racePubA === racePubB,
      "两个标签最终得到同一把钥匙（同公钥），只留下一份类型正确的持久记录（" +
        expectedRecordType +
        "）",
    );
    const raceProofA = await createSessionProof(raceSignerA, uidRace);
    const raceProofB = await createSessionProof(raceSignerB, uidRace);
    check(
      raceProofA.popNonce !== raceProofB.popNonce &&
        verifyWithNode(racePubA, uidRace + "|" + raceProofA.popNonce, raceProofA.popSignature) ===
          true &&
        verifyWithNode(racePubB, uidRace + "|" + raceProofB.popNonce, raceProofB.popSignature) ===
          true,
      "争抢后两标签返回的 signer 都能签出被同一公钥通过 node:crypto 验证的会话三元组",
    );
    tabA.clearWebPopSignerCache();
    const raceReloaded = await tabA.getWebPopSigner(uidRace);
    const raceReloadedPub = await raceReloaded.publicKeyB64();
    check(
      raceReloaded !== raceSignerA && raceReloadedPub === racePubA,
      "清内存缓存重读胜者落盘记录，恢复出的公钥与两调用者返回值一致（落盘钥即签发钥，胜者先持久化后才返回）",
    );
  } finally {
    restoreGlobal("crypto", originalCryptoDesc);
  }

  // 9.2 noble 回退路径（强制 WebCrypto generateKey 抛 NotSupportedError）：同样只保留/返回胜者种子，本次两个标签都实际生成软件候选
  const nobleRaceCounts = { generateKeyCalls: 0 };
  installGlobal("crypto", createCountingCrypto(realCrypto, nobleRaceCounts, true));
  try {
    const uidRaceNoble = "web-uid-cross-tab-race-noble";
    const writesBeforeNobleRace = fake.writeCount;
    const [nobleRaceSignerA, nobleRaceSignerB] = await Promise.all([
      tabA.getWebPopSigner(uidRaceNoble),
      tabB.getWebPopSigner(uidRaceNoble),
    ]);
    const nobleRacePubA = await nobleRaceSignerA.publicKeyB64();
    const nobleRacePubB = await nobleRaceSignerB.publicKeyB64();
    const nobleRaceRecord = fake.inspect(DB_NAME, STORE_NAME, uidRaceNoble);
    check(
      nobleRaceCounts.generateKeyCalls === 2,
      "noble 回退首次创建争抢：两标签都先尝试 WebCrypto（各 1 次 generateKey 抛不支持）再各自生成软件候选",
    );
    check(
      nobleRaceSignerA !== nobleRaceSignerB &&
        fake.writeCount === writesBeforeNobleRace + 1 &&
        !!nobleRaceRecord &&
        nobleRaceRecord.type === "noble" &&
        typeof nobleRaceRecord.privateKeySeed === "string" &&
        Buffer.from(nobleRaceRecord.privateKeySeed, "base64").length === 32,
      "noble 回退跨标签只留下一份 32B 种子持久记录（一次 put，败者不覆盖）",
    );
    check(
      B64_PUB_RE.test(nobleRacePubA) && nobleRacePubA === nobleRacePubB,
      "noble 回退争抢后两标签返回同一公钥（败者丢弃自己的候选种子并恢复胜者）",
    );
    const nobleRaceProofA = await createSessionProof(nobleRaceSignerA, uidRaceNoble);
    const nobleRaceProofB = await createSessionProof(nobleRaceSignerB, uidRaceNoble);
    check(
      nobleRaceProofA.popNonce !== nobleRaceProofB.popNonce &&
        verifyWithNode(
          nobleRacePubA,
          uidRaceNoble + "|" + nobleRaceProofA.popNonce,
          nobleRaceProofA.popSignature,
        ) === true &&
        verifyWithNode(
          nobleRacePubB,
          uidRaceNoble + "|" + nobleRaceProofB.popNonce,
          nobleRaceProofB.popSignature,
        ) === true,
      "noble 回退争抢后两标签的会话签名都能以胜者公钥通过 node:crypto 验签",
    );
    tabA.clearWebPopSignerCache();
    const nobleRaceReloaded = await tabA.getWebPopSigner(uidRaceNoble);
    check(
      nobleRaceReloaded !== nobleRaceSignerA &&
        (await nobleRaceReloaded.publicKeyB64()) === nobleRacePubA,
      "noble 回退落盘种子清缓存重载后恢复同一公钥（刷新后不换钥）",
    );
  } finally {
    restoreGlobal("crypto", originalCryptoDesc);
  }

  // ---- 10) 页面真实接入函数运行时回归：ParseBatch.tsx / SkillCommunity.tsx ----
  const parseBatchPage = await server.ssrLoadModule("/src/pages/ParseBatch.tsx");
  const skillPage = await server.ssrLoadModule("/src/pages/SkillCommunity.tsx");
  check(
    typeof parseBatchPage.makeParseBatchClient === "function" &&
      typeof skillPage.ensureCommunityAuth === "function" &&
      typeof skillPage.communityAppUserId === "function",
    "通过 Vite SSR 加载真实 ParseBatch.tsx / SkillCommunity.tsx（导出函数即页面使用的接入路径）",
  );

  // 10.0 SkillCommunity 首次缺失 ibd_app_user_uuid：生成 UUID v4 写回同一键，之后复用
  const identityProbeStorage = createFakeLocalStorage({});
  const identityProbeDesc = installGlobal("localStorage", identityProbeStorage);
  try {
    const generatedUid = skillPage.communityAppUserId();
    const generatedUidAgain = skillPage.communityAppUserId();
    check(
      /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(generatedUid) &&
        generatedUid === generatedUidAgain &&
        identityProbeStorage.getItem("ibd_app_user_uuid") === generatedUid,
      "SkillCommunity 首次缺失 ibd_app_user_uuid 时生成 UUID v4 并写回同键，随后复用该 appUserId",
    );
  } finally {
    restoreGlobal("localStorage", identityProbeDesc);
  }

  // 10.1 驱动页面实际导出函数的 fake 环境：localStorage 两个 uid 同时存在；fetch 仅记录/返回本地 mock，不访问网络
  const parsePageUid = "web-uid-page-parse-8f2c7d61a4e3";
  const communityPageUid = "91b1c2d3-e4f5-4a6b-8c7d-9e0f1a2b3c4d";
  const PARSE_PAGE_TOKEN = "page-parse-access-token";
  const COMMUNITY_PAGE_TOKEN = "page-community-access-token";
  const pageCalls = [];
  const pageJson = (obj) =>
    new Response(JSON.stringify(obj), {
      status: 200,
      headers: { "content-type": "application/json" },
    });
  const pageFetch = async (input, init = {}) => {
    const url =
      typeof input === "string" ? input : input instanceof URL ? input.href : String(input);
    const rawHeaders = init.headers || {};
    const headers = {};
    if (typeof rawHeaders.forEach === "function" && !Array.isArray(rawHeaders)) {
      rawHeaders.forEach((value, key) => {
        headers[String(key)] = String(value);
      });
    } else if (Array.isArray(rawHeaders)) {
      for (const [key, value] of rawHeaders) headers[String(key)] = String(value);
    } else {
      for (const [key, value] of Object.entries(rawHeaders)) headers[key] = String(value);
    }
    let parsedBody;
    if (typeof init.body === "string") {
      try {
        parsedBody = JSON.parse(init.body);
      } catch {
        parsedBody = undefined;
      }
    }
    pageCalls.push({
      url,
      method: String(init.method || "GET").toUpperCase(),
      headers,
      body: parsedBody,
    });
    if (url.endsWith("/api/v1/auth/parse-session")) {
      const b = parsedBody || {};
      return pageJson({
        accessToken: PARSE_PAGE_TOKEN,
        expiresIn: "30m",
        tokenType: "Bearer",
        scope: "parse_session",
        appUserId: b.appUserId,
        nonce: "server-parse-next-nonce",
      });
    }
    if (url.endsWith("/api/v1/auth/community-session")) {
      const b = parsedBody || {};
      return pageJson({
        accessToken: COMMUNITY_PAGE_TOKEN,
        expiresIn: "30m",
        tokenType: "Bearer",
        scope: "community_session",
        appUserId: b.appUserId,
        nonce: "server-community-next-nonce",
      });
    }
    if (url.includes("/api/v1/parse/jobs/"))
      return pageJson({ id: "job-page", status: "done", items: [] });
    if (url.includes("/api/v1/skill-community/skills")) return pageJson([]);
    return pageJson({});
  };
  const headerOf = (call, name) => {
    if (!call) return undefined;
    const key = Object.keys(call.headers).find((k) => k.toLowerCase() === name.toLowerCase());
    return key ? call.headers[key] : undefined;
  };
  const pageStorage = createFakeLocalStorage({
    ibd_web_uid: parsePageUid,
    ibd_app_user_uuid: communityPageUid,
  });
  const originalLocalStorageDesc = installGlobal("localStorage", pageStorage);
  const originalFetchDesc = installGlobal("fetch", pageFetch);
  try {
    // 10.2 ParseBatch：IndexedDB 缺失 → 打开 SecurityError → 写入 QuotaExceededError，均不上抛调用方的会话/注册请求
    pageCalls.length = 0;
    installGlobal("indexedDB", undefined);
    let pageNoDbError = null;
    let pageNoDbClient = null;
    try {
      pageNoDbClient = await parseBatchPage.makeParseBatchClient();
    } catch (e) {
      pageNoDbError = e;
    } finally {
      installGlobal("indexedDB", fake.factory);
    }
    check(
      pageNoDbClient === null &&
        pageNoDbError instanceof Error &&
        /IndexedDB 缺失/.test(pageNoDbError.message) &&
        /未签发仅内存的临时密钥/.test(pageNoDbError.message),
      "ParseBatch.makeParseBatchClient 在 IndexedDB 缺失时 fail-closed（不返回临时 signer）",
    );
    check(
      pageCalls.length === 0 &&
        fake.inspect(DB_NAME, STORE_NAME, parsePageUid) === undefined &&
        pageStorage.getItem("ibd_web_uid") === parsePageUid,
      "ParseBatch 持久化不可用时未调用 parse-session、未写密钥记录，并保留既有 ibd_web_uid",
    );

    pageCalls.length = 0;
    fake.failNextOpen = namedError("SecurityError", "simulated page private mode");
    let pageOpenError = null;
    let pageOpenClient = null;
    try {
      pageOpenClient = await parseBatchPage.makeParseBatchClient();
    } catch (e) {
      pageOpenError = e;
    }
    check(
      pageOpenClient === null &&
        pageOpenError instanceof Error &&
        /PoP 密钥存储不可用/.test(pageOpenError.message) &&
        /SecurityError/.test(pageOpenError.message) &&
        pageCalls.length === 0 &&
        fake.failNextOpen === null &&
        fake.inspect(DB_NAME, STORE_NAME, parsePageUid) === undefined,
      "ParseBatch 在 IndexedDB open 失败（SecurityError）时同样不签发会话、不落盘临时钥",
    );

    pageCalls.length = 0;
    const pageWritesBefore = fake.writeCount;
    fake.failNextWrite = namedError("QuotaExceededError", "simulated page quota");
    let pageWriteError = null;
    let pageWriteClient = null;
    try {
      pageWriteClient = await parseBatchPage.makeParseBatchClient();
    } catch (e) {
      pageWriteError = e;
    }
    check(
      pageWriteClient === null &&
        pageWriteError instanceof Error &&
        /持久化 PoP 密钥失败/.test(pageWriteError.message) &&
        /未签发仅内存的临时密钥/.test(pageWriteError.message) &&
        /QuotaExceededError/.test(pageWriteError.message),
      "ParseBatch 在密钥写入失败（QuotaExceededError）时 fail-closed，不拿仅内存 signer 继续 parseSession",
    );
    check(
      pageCalls.length === 0 &&
        fake.inspect(DB_NAME, STORE_NAME, parsePageUid) === undefined &&
        fake.writeCount === pageWritesBefore + 1 &&
        fake.failNextWrite === null,
      "ParseBatch 写入失败事务未持久化任何记录，且未发出 parse-session 请求（服务端未登记临时 popKeyHash）",
    );

    // 10.3 ParseBatch：存储恢复后同一 uid 重试成功；真实会话 body 验签、signer 注入、受保护请求自动 X-PoP、刷新后同钥
    pageCalls.length = 0;
    const parsePageApi = await parseBatchPage.makeParseBatchClient();
    const parsePageSigner = parsePageApi.popSigner;
    const parsePub = parsePageSigner ? await parsePageSigner.publicKeyB64() : "";
    const parseSessionCalls = pageCalls.filter((c) => c.url.endsWith("/api/v1/auth/parse-session"));
    const parseSessionCall = parseSessionCalls[0];
    const parseSessionBody = parseSessionCall ? parseSessionCall.body || {} : {};
    check(
      parsePageApi.appUserId === parsePageUid &&
        parsePageSigner !== null &&
        pageCalls.length === 1 &&
        parseSessionCalls.length === 1,
      "ParseBatch 存储恢复后重试成功：同一 uid 获得注入 signer 的 client，且仅先发一次 parse-session",
    );
    check(
      parseSessionCall &&
        parseSessionCall.method === "POST" &&
        parseSessionBody.appUserId === parsePageUid &&
        parseSessionBody.devicePubKey === parsePub &&
        B64_PUB_RE.test(parsePub) &&
        NONCE_RE.test(parseSessionBody.popNonce) &&
        B64_SIG_RE.test(parseSessionBody.popSignature),
      "ParseBatch 会话请求 body 带真实 uid 与 devicePubKey/popNonce/popSignature，公钥即注入 client 的 signer 公钥",
    );
    check(
      !!parseSessionCall &&
        verifyWithNode(
          parsePub,
          parsePageUid + "|" + parseSessionBody.popNonce,
          parseSessionBody.popSignature,
        ) === true &&
        !headerOf(parseSessionCall, "authorization") &&
        !headerOf(parseSessionCall, "x-pop") &&
        fake.inspect(DB_NAME, STORE_NAME, parsePageUid)?.type === expectedRecordType,
      "ParseBatch 会话三元组通过 node:crypto 验签且已持久化；换会话请求本身不带 Authorization/X-PoP",
    );

    pageCalls.length = 0;
    await parsePageApi.getParseJob("job-page");
    await parsePageApi.getParseJob("job-page");
    const jobCalls = pageCalls.filter((c) => c.url === "/api/v1/parse/jobs/job-page");
    const jobX1 = parseXPop(headerOf(jobCalls[0], "x-pop"));
    const jobX2 = parseXPop(headerOf(jobCalls[1], "x-pop"));
    check(
      jobCalls.length === 2 &&
        jobCalls[0].method === "GET" &&
        headerOf(jobCalls[0], "authorization") === "Bearer " + PARSE_PAGE_TOKEN &&
        headerOf(jobCalls[1], "authorization") === "Bearer " + PARSE_PAGE_TOKEN,
      "ParseBatch 返回的 client 已持有内存 token，后续受保护请求自动带 Bearer",
    );
    check(
      !!jobX1 &&
        !!jobX2 &&
        verifyWithNode(
          parsePub,
          "GET|/api/v1/parse/jobs/job-page|" + jobX1.nonce,
          jobX1.signature,
        ) === true &&
        verifyWithNode(
          parsePub,
          "GET|/api/v1/parse/jobs/job-page|" + jobX2.nonce,
          jobX2.signature,
        ) === true &&
        jobX1.nonce !== jobX2.nonce &&
        jobX1.signature !== jobX2.signature,
      "ParseBatch client 的每个受保护请求自动带可被该 uid 公钥验过的 X-PoP，nonce/签名每请求不同",
    );

    pageCalls.length = 0;
    clearWebPopSignerCache(); // 模拟刷新：仅清内存 signer，IndexedDB 与 localStorage 保留
    const parsePageApiReloaded = await parseBatchPage.makeParseBatchClient();
    const parseReloadedCall = pageCalls.find((c) => c.url.endsWith("/api/v1/auth/parse-session"));
    const parseReloadedBody = parseReloadedCall ? parseReloadedCall.body || {} : {};
    check(
      parsePageApiReloaded.popSigner !== parsePageApi.popSigner &&
        parseReloadedBody.devicePubKey === parsePub &&
        parseReloadedBody.popNonce !== parseSessionBody.popNonce &&
        verifyWithNode(
          parsePub,
          parsePageUid + "|" + parseReloadedBody.popNonce,
          parseReloadedBody.popSignature,
        ) === true,
      "ParseBatch 刷新（清 signer 内存缓存）后仍从 IndexedDB 恢复同一 uid 公钥；新会话 nonce 不复用且验签通过",
    );

    // 10.4 SkillCommunity.ensureCommunityAuth：IndexedDB 缺失 / 写入失败时同样 fail-closed，不设置 signer、不调用会话 API
    pageCalls.length = 0;
    const skillNoDbApi = createClient({ baseUrl: "", appUserId: communityPageUid });
    installGlobal("indexedDB", undefined);
    let skillNoDbError = null;
    let skillNoDbResult = null;
    try {
      skillNoDbResult = await skillPage.ensureCommunityAuth(skillNoDbApi);
    } catch (e) {
      skillNoDbError = e;
    } finally {
      installGlobal("indexedDB", fake.factory);
    }
    check(
      skillNoDbResult === null &&
        skillNoDbError instanceof Error &&
        /IndexedDB 缺失/.test(skillNoDbError.message) &&
        pageCalls.length === 0 &&
        skillNoDbApi.popSigner === null &&
        fake.inspect(DB_NAME, STORE_NAME, communityPageUid) === undefined,
      "SkillCommunity.ensureCommunityAuth 在 IndexedDB 缺失时 fail-closed：不设置 signer、不调用 community-session、无密钥记录",
    );

    pageCalls.length = 0;
    const skillWriteFailApi = createClient({ baseUrl: "", appUserId: communityPageUid });
    const writesBeforeSkillFail = fake.writeCount;
    fake.failNextWrite = namedError("QuotaExceededError", "simulated community page quota");
    let skillWriteError = null;
    let skillWriteResult = null;
    try {
      skillWriteResult = await skillPage.ensureCommunityAuth(skillWriteFailApi);
    } catch (e) {
      skillWriteError = e;
    }
    check(
      skillWriteResult === null &&
        skillWriteError instanceof Error &&
        /持久化 PoP 密钥失败/.test(skillWriteError.message) &&
        /QuotaExceededError/.test(skillWriteError.message) &&
        /未签发仅内存的临时密钥/.test(skillWriteError.message),
      "SkillCommunity.ensureCommunityAuth 在密钥写入失败时同样 fail-closed（不 catch 忽略继续签发）",
    );
    check(
      pageCalls.length === 0 &&
        skillWriteFailApi.popSigner === null &&
        fake.inspect(DB_NAME, STORE_NAME, communityPageUid) === undefined &&
        fake.writeCount === writesBeforeSkillFail + 1 &&
        fake.failNextWrite === null,
      "SkillCommunity 写入失败后未设置 signer、未发 community-session、无临时密钥记录，服务端不会登记临时 popKeyHash",
    );

    // 10.5 SkillCommunity：恢复后以 localStorage 的 ibd_app_user_uuid 获取专属 signer，会话与受保护请求都带正确 PoP
    pageCalls.length = 0;
    const communityClientBefore = createClient({
      baseUrl: "",
      appUserId: skillPage.communityAppUserId(),
    });
    check(
      communityClientBefore.appUserId === communityPageUid &&
        pageStorage.getItem("ibd_app_user_uuid") === communityPageUid,
      "SkillCommunity 从既有 localStorage 键 ibd_app_user_uuid 读取社区 appUserId",
    );
    const communityApi = await skillPage.ensureCommunityAuth(communityClientBefore);
    const communitySigner = communityApi.popSigner;
    const communityPub = communitySigner ? await communitySigner.publicKeyB64() : "";
    const communitySessionCalls = pageCalls.filter((c) =>
      c.url.endsWith("/api/v1/auth/community-session"),
    );
    const communitySessionCall = communitySessionCalls[0];
    const communitySessionBody = communitySessionCall ? communitySessionCall.body || {} : {};
    check(
      communityApi === communityClientBefore &&
        communitySessionCalls.length === 1 &&
        pageCalls.length === 1 &&
        communitySessionBody.appUserId === communityPageUid &&
        communitySessionBody.devicePubKey === communityPub &&
        B64_PUB_RE.test(communityPub) &&
        NONCE_RE.test(communitySessionBody.popNonce) &&
        B64_SIG_RE.test(communitySessionBody.popSignature) &&
        verifyWithNode(
          communityPub,
          communityPageUid + "|" + communitySessionBody.popNonce,
          communitySessionBody.popSignature,
        ) === true,
      "SkillCommunity 恢复后以 ibd_app_user_uuid 获取专属 signer，community-session body 带可验签三元组",
    );
    check(
      communityApi.popSigner === communitySigner &&
        communitySigner !== null &&
        !headerOf(communitySessionCall, "authorization") &&
        !headerOf(communitySessionCall, "x-pop") &&
        fake.inspect(DB_NAME, STORE_NAME, communityPageUid)?.type === expectedRecordType,
      "SkillCommunity 给 client 设置了该 uid 的持久化 signer；换会话请求不带 Authorization/X-PoP",
    );

    pageCalls.length = 0;
    const communityList = await communityApi.searchCommunitySkills("贫血 & 炎症");
    const communityListCall = pageCalls[0];
    const communityListX = parseXPop(headerOf(communityListCall, "x-pop"));
    check(
      Array.isArray(communityList) &&
        pageCalls.length === 1 &&
        communityListCall.method === "GET" &&
        communityListCall.url.includes("?q=") &&
        headerOf(communityListCall, "authorization") === "Bearer " + COMMUNITY_PAGE_TOKEN,
      "SkillCommunity client 查询社区列表时自动带刚换来的内存 token（GET 带 query 参数）",
    );
    check(
      !!communityListX &&
        NONCE_RE.test(communityListX.nonce) &&
        verifyWithNode(
          communityPub,
          "GET|/api/v1/skill-community/skills|" + communityListX.nonce,
          communityListX.signature,
        ) === true &&
        verifyWithNode(
          communityPub,
          "GET|/api/v1/skill-community/skills?q=x|" + communityListX.nonce,
          communityListX.signature,
        ) === false &&
        communityListX.nonce !== communitySessionBody.popNonce,
      "SkillCommunity 受保护请求自动带 X-PoP，仅签 pathname（query 不参与），nonce 与会话 nonce 不同",
    );

    pageCalls.length = 0;
    clearWebPopSignerCache();
    const communityApiReloaded = await skillPage.ensureCommunityAuth(
      createClient({ baseUrl: "", appUserId: communityPageUid }),
    );
    const communityReloadedSigner = communityApiReloaded.popSigner;
    const communityReloadedPub = communityReloadedSigner
      ? await communityReloadedSigner.publicKeyB64()
      : "";
    const communityReloadedCall = pageCalls.find((c) =>
      c.url.endsWith("/api/v1/auth/community-session"),
    );
    const communityReloadedBody = communityReloadedCall ? communityReloadedCall.body || {} : {};
    check(
      communityReloadedPub === communityPub &&
        communityReloadedSigner !== communitySigner &&
        communityReloadedBody.devicePubKey === communityPub &&
        communityReloadedBody.popNonce !== communitySessionBody.popNonce &&
        verifyWithNode(
          communityPub,
          communityPageUid + "|" + communityReloadedBody.popNonce,
          communityReloadedBody.popSignature,
        ) === true,
      "SkillCommunity 刷新（清 signer 内存缓存）后仍从 IndexedDB 恢复同一公钥，新会话 nonce 不复用且验签通过",
    );

    check(
      communityPub !== parsePub &&
        verifyWithNode(
          parsePub,
          communityPageUid + "|" + communitySessionBody.popNonce,
          communitySessionBody.popSignature,
        ) === false &&
        verifyWithNode(
          communityPub,
          parsePageUid + "|" + parseSessionBody.popNonce,
          parseSessionBody.popSignature,
        ) === false &&
        fake.inspect(DB_NAME, STORE_NAME, parsePageUid) &&
        fake.inspect(DB_NAME, STORE_NAME, communityPageUid),
      "ParseBatch 与 SkillCommunity 两套 appUserId 持久化各自的密钥；A 公钥验不过 B 的会话签名（反之亦然）",
    );
  } finally {
    restoreGlobal("fetch", originalFetchDesc);
    restoreGlobal("localStorage", originalLocalStorageDesc);
  }

  const summary = {
    ok: true,
    checksPassed: passed.length,
    environment: {
      node: process.version,
      webCryptoEd25519Supported: webCryptoEd25519,
      primarySigningPath:
        primaryPath === "webcrypto"
          ? "WebCrypto Ed25519 (non-extractable CryptoKey) → IndexedDB"
          : "noble fallback (WebCrypto Ed25519 unsupported in this runtime)",
      storageTestShim: "in-memory IndexedDB with structuredClone persistence",
      fallbackPathAlsoCovered: "simulated unsupported WebCrypto → noble seed persisted",
      verifier: "node:crypto verify(null, utf8 bytes, ed25519 spki key, 64-byte sig)",
    },
    highlights: {
      webSignerPublicKeyLenB64: pubA.length,
      sessionSignatureLenB64: proof.popSignature.length,
      sessionNonce: proof.popNonce,
      nonceLen: proof.popNonce.length,
      webSignerSignatureVerifiedByNodeCrypto: true,
      webSignerHeaderVerifiedByNodeCrypto: true,
      tamperedPayloadOrKeyRejected: true,
      persistedKeyReusedAfterMemoryCacheClear: true,
      nobleFallbackPublicKeyStillVerifiesWithNodeCrypto: true,
      apiClientProtectedRequestsCarryXPoP: true,
      failClosedOnIndexedDbUnavailableOrOpenFailure: true,
      failClosedOnPersistFailureNoSessionRegistered: true,
      retryAfterStorageRecoveryWorks: true,
      crossTabRaceSinglePersistedKey: { webcrypto: true, noble: true },
      pageIntegrationRuntimeCovered: [
        "ParseBatch.makeParseBatchClient",
        "SkillCommunity.ensureCommunityAuth",
      ],
    },
    checks: passed,
  };
  console.log(JSON.stringify(summary, null, 2));
} finally {
  restoreGlobal("indexedDB", indexedDBDesc);
  if (server) await server.close();
}
