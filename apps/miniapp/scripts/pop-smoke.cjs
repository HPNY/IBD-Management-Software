/**
 * S5-1c 小程序端 PoP 自测（不依赖微信开发者工具 / 测试框架）：
 *   pnpm --filter @ibd/miniapp test:pop
 *
 * 做法：用小程序自带 typescript 注册 .ts require 钩子，在 Node 里直接加载
 * apps/miniapp/src/lib/pop.ts、api.ts 以及 @ibd/api-client 的 TS 源码；
 * 用 Node 原生 crypto.verify("ed25519", ...) 独立互验正向 true / 负例 false；
 * 用内存 storage 与模拟 wx API 验证持久化、一次性 nonce、X-PoP 注入全链路。
 */
"use strict";

/* eslint-disable @typescript-eslint/no-require-imports -- 自测脚本需注册 .ts require 钩子并加载 TS 源码 */
const fs = require("node:fs");
const nodeCrypto = require("node:crypto");
const ts = require("typescript");

require.extensions[".ts"] = function (mod, filename) {
  const source = fs.readFileSync(filename, "utf8");
  const out = ts.transpileModule(source, {
    fileName: filename,
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2020,
      esModuleInterop: true,
    },
  });
  mod._compile(out.outputText, filename);
};

const pop = require("../src/lib/pop.ts");
const popCore = require("@ibd/api-client");
const api = require("../src/lib/api.ts");

// ---------- 断言 ----------
let passed = 0;
let failed = 0;

function section(title) {
  console.log("\n[" + title + "]");
}

function check(name, cond, detail) {
  if (cond) {
    passed += 1;
    console.log("  ok   " + name);
  } else {
    failed += 1;
    console.log("  FAIL " + name + (detail ? " -- " + detail : ""));
  }
}

async function expectReject(name, fn, re) {
  try {
    await fn();
    check(name, false, "expected rejection but resolved");
  } catch (e) {
    const msg = String((e && e.message) || e);
    check(name, re ? re.test(msg) : true, msg);
  }
}

// ---------- Node Ed25519 独立验证（SPKI = 固定前缀 + 裸 32B 公钥） ----------
const ED25519_SPKI_PREFIX = Buffer.from("302a300506032b6570032100", "hex");

function verifyEd25519(rawPub, message, signature) {
  try {
    const key = nodeCrypto.createPublicKey({
      key: Buffer.concat([ED25519_SPKI_PREFIX, Buffer.from(rawPub)]),
      format: "der",
      type: "spki",
    });
    // Node API：Ed25519 的 algorithm 必须为 null（传 "ed25519" 会报 Invalid digest）。
    return nodeCrypto.verify(null, Buffer.from(message, "utf8"), key, Buffer.from(signature));
  } catch {
    return false;
  }
}

function decodeB64(s) {
  return Buffer.from(s, "base64");
}

function tamperB64(sigB64) {
  const b = Buffer.from(decodeB64(sigB64));
  b[0] ^= 0x01;
  return b;
}

const REQUEST_NONCE_RE = /^[A-Za-z0-9_-]{22}$/;

function parseRequestPopHeader(value) {
  if (typeof value !== "string") return null;
  const parts = value.split(".");
  if (parts.length !== 2) return null;
  const nonce = parts[0];
  const sigB64 = parts[1];
  if (!REQUEST_NONCE_RE.test(nonce)) return null;
  if (sigB64.length !== 88) return null;
  const sig = Buffer.from(sigB64, "base64");
  if (sig.length !== 64 || sig.toString("base64") !== sigB64) return null;
  return { nonce, sigB64, sig, raw: value };
}

function verifyRequestHeader(rawPub, method, pathname, header) {
  const parsed = parseRequestPopHeader(header);
  if (!parsed) return false;
  return verifyEd25519(rawPub, method + "|" + pathname + "|" + parsed.nonce, parsed.sig);
}

function verifySessionProof(rawPub, appUserId, proof) {
  return verifyEd25519(rawPub, appUserId + "|" + proof.popNonce, decodeB64(proof.popSignature));
}

// ---------- 内存 storage（等价 wx.*StorageSync 的最小同步契约） ----------
class MemoryStorage {
  constructor(initial) {
    this.map = new Map(initial ? Object.entries(initial) : []);
    this.gets = 0;
    this.sets = 0;
    this.removes = 0;
  }
  get(key) {
    this.gets += 1;
    const v = this.map.get(key);
    return v === undefined ? null : v;
  }
  set(key, value) {
    this.sets += 1;
    this.map.set(key, value);
  }
  remove(key) {
    this.removes += 1;
    this.map.delete(key);
  }
}

// ---------- 模拟 wx 运行时（storage + CSPRNG + request） ----------
function makeFakeWx(responder) {
  const storage = new Map();
  const requests = [];
  const generated = [];
  const state = { counter: 0, wxCalls: 0 };
  const wxApi = {
    getStorageSync(key) {
      return storage.has(key) ? storage.get(key) : "";
    },
    setStorageSync(key, value) {
      storage.set(key, value);
    },
    removeStorageSync(key) {
      storage.delete(key);
    },
    getRandomValues(opt) {
      state.wxCalls += 1;
      const bytes = new Uint8Array(opt.length);
      for (let i = 0; i < bytes.length; i += 1) {
        bytes[i] = (0x10 + state.counter) & 0xff;
        state.counter += 1;
      }
      generated.push(Uint8Array.from(bytes));
      queueMicrotask(() => {
        opt.success({ randomValues: bytes.buffer.slice(0), errMsg: "getRandomValues:ok" });
      });
    },
    request(opt) {
      const record = { url: opt.url, method: opt.method, header: opt.header, data: opt.data };
      requests.push(record);
      let response;
      try {
        response = (responder && responder(record, opt)) || {
          statusCode: 500,
          data: { error: "no responder" },
        };
      } catch (e) {
        queueMicrotask(() => opt.fail({ errMsg: String(e) }));
        return;
      }
      queueMicrotask(() => {
        opt.success({
          statusCode: response.statusCode,
          data: response.data,
          header: {},
          errMsg: "request:ok",
        });
      });
    },
  };
  return { wxApi, storage, requests, generated, state };
}

// ---------- 手动应答 wx 运行时（K 段并发会话测试专用：parse-session 请求暂存，由测试决定何时成功/失败） ----------
function makeManualWx() {
  const storage = new Map();
  const requests = [];
  const pending = [];
  const wxApi = {
    getStorageSync(key) {
      return storage.has(key) ? storage.get(key) : "";
    },
    setStorageSync(key, value) {
      storage.set(key, value);
    },
    removeStorageSync(key) {
      storage.delete(key);
    },
    getRandomValues(opt) {
      const bytes = new Uint8Array(opt.length);
      for (let i = 0; i < bytes.length; i += 1) bytes[i] = (0x20 + i * 5) & 0xff;
      queueMicrotask(() => {
        opt.success({ randomValues: bytes.buffer.slice(0), errMsg: "getRandomValues:ok" });
      });
    },
    request(opt) {
      const record = { url: opt.url, method: opt.method, header: opt.header || {}, data: opt.data };
      requests.push(record);
      if (record.url.indexOf("/api/v1/auth/parse-session") >= 0) {
        pending.push({ record, opt });
        return;
      }
      queueMicrotask(() => {
        opt.success({ statusCode: 200, data: [], header: {}, errMsg: "request:ok" });
      });
    },
  };
  return { wxApi, storage, requests, pending };
}

const RFC_SEED = Uint8Array.from(
  Buffer.from("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60", "hex"),
);
const RFC_PUB = Buffer.from(
  "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a",
  "hex",
);
const RFC_SIG_EMPTY = Buffer.from(
  "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b",
  "hex",
);
const APP_USER_ID = "3f2a7c1e-5b64-4d8a-9e02-0a1b2c3d4e5f";
const SESSION_NONCE = "sessionFixedNonce_0001";

async function main() {
  // ================= A. 算法向量 =================
  section("A. Ed25519 纯 JS 签名 / RFC 8032 向量 / Node 独立互验");
  const fixedSigner = pop.createMiniappPopSigner(RFC_SEED);
  const pubB64 = await fixedSigner.publicKeyB64();
  const pubRaw = decodeB64(pubB64);
  check(
    "publicKeyB64 == RFC 8032 公钥向量的 standard base64",
    pubB64 === RFC_PUB.toString("base64"),
  );
  check(
    "公钥是裸 32 字节 base64（44 字符，无 PEM/SPKI 前缀）",
    pubB64.length === 44 && pubRaw.length === 32 && pubRaw.equals(RFC_PUB),
  );
  const emptySigB64 = await fixedSigner.sign("");
  const emptySig = decodeB64(emptySigB64);
  check(
    "空消息签名 == RFC 8032 向量（确定性 Ed25519，纯 JS sha512 生效）",
    emptySig.equals(RFC_SIG_EMPTY) && emptySigB64.length === 88,
  );
  check("Node verifyEd25519(空消息) === true", verifyEd25519(pubRaw, "", emptySig) === true);

  // ================= B. 会话三元组 =================
  section("B. 会话 proof：签 appUserId|popNonce，Node 互验正向 true / 负例 false");
  const proof = await popCore.createSessionProof(fixedSigner, APP_USER_ID, SESSION_NONCE);
  check(
    "createSessionProof 返回 devicePubKey/popNonce/popSignature 三元组",
    proof.devicePubKey === pubB64 &&
      proof.popNonce === SESSION_NONCE &&
      typeof proof.popSignature === "string",
  );
  const proofSig = decodeB64(proof.popSignature);
  check(
    "popSignature 是 64 字节 standard base64（88 字符）",
    proofSig.length === 64 && proofSig.toString("base64") === proof.popSignature,
  );
  const sessionPayload = APP_USER_ID + "|" + SESSION_NONCE;
  check(
    "Node verifyEd25519 true：会话载荷 <appUserId>|<popNonce> 验签通过",
    verifyEd25519(pubRaw, sessionPayload, proofSig) === true,
  );
  check(
    "负例 false：篡改 appUserId",
    verifyEd25519(pubRaw, APP_USER_ID + "x|" + SESSION_NONCE, proofSig) === false,
  );
  check(
    "负例 false：篡改 popNonce",
    verifyEd25519(pubRaw, APP_USER_ID + "|" + SESSION_NONCE + "x", proofSig) === false,
  );
  check(
    "负例 false：篡改 popSignature 首字节",
    verifyEd25519(pubRaw, sessionPayload, tamperB64(proof.popSignature)) === false,
  );
  const otherSigner = pop.createMiniappPopSigner(Uint8Array.from(Buffer.alloc(32, 7)));
  const otherPubRaw = decodeB64(await otherSigner.publicKeyB64());
  check(
    "负例 false：换另一把设备公钥",
    verifyEd25519(otherPubRaw, sessionPayload, proofSig) === false,
  );
  check("不同种子派生不同公钥", !otherPubRaw.equals(pubRaw));

  // ================= C. 请求级 X-PoP =================
  section("C. 请求级 X-PoP：<nonce>.<signatureBase64>，签 METHOD|pathname|nonce");
  const h1 = await popCore.createPopHeader(
    fixedSigner,
    "get",
    "/api/v1/labs?patientId=p-1#section",
  );
  const parsedH1 = parseRequestPopHeader(h1["X-PoP"]);
  check(
    "X-PoP 形如 <nonce>.<signatureBase64>（nonce 22 字符 base64url、签名 64B base64）",
    parsedH1 !== null,
    String(h1["X-PoP"]),
  );
  check(
    "Node verifyEd25519 true：GET|/api/v1/labs|<nonce>（query/hash 不入签名）",
    verifyRequestHeader(pubRaw, "GET", "/api/v1/labs", h1["X-PoP"]) === true,
  );
  check(
    "负例 false：签名载荷含 query",
    parsedH1 !== null &&
      verifyEd25519(pubRaw, "GET|/api/v1/labs?patientId=p-1|" + parsedH1.nonce, parsedH1.sig) ===
        false,
  );
  check(
    "负例 false：签名载荷方法小写",
    parsedH1 !== null &&
      verifyEd25519(pubRaw, "get|/api/v1/labs|" + parsedH1.nonce, parsedH1.sig) === false,
  );
  check(
    "负例 false：篡改请求签名",
    parsedH1 !== null &&
      verifyEd25519(pubRaw, "GET|/api/v1/labs|" + parsedH1.nonce, tamperB64(parsedH1.sigB64)) ===
        false,
  );
  const h2 = await popCore.createPopHeader(
    fixedSigner,
    "get",
    "/api/v1/labs?patientId=p-1#section",
  );
  const parsedH2 = parseRequestPopHeader(h2["X-PoP"]);
  check(
    "同一请求生成两次：请求 nonce 各不相同（每个请求新随机）",
    parsedH2 !== null && parsedH1 !== null && parsedH2.nonce !== parsedH1.nonce,
  );
  check(
    "两次请求签名均通过 Node 互验",
    verifyRequestHeader(pubRaw, "GET", "/api/v1/labs", h2["X-PoP"]) === true,
  );
  const hPost = await popCore.createPopHeader(fixedSigner, "post", "/api/v1/symptoms");
  check(
    "POST 请求签名载荷方法大写 POST|/api/v1/symptoms|<nonce> 互验 true",
    verifyRequestHeader(pubRaw, "POST", "/api/v1/symptoms", hPost["X-PoP"]) === true,
  );
  check(
    "popRequestPath 去 query/hash",
    popCore.popRequestPath("/api/v1/labs?x=1#y") === "/api/v1/labs" &&
      popCore.popRequestPath("/api/v1/labs#y?x=1") === "/api/v1/labs" &&
      popCore.popRequestPath("/api/v1/labs") === "/api/v1/labs",
  );

  // ================= D. signer.nextNonce / 随机源 =================
  section("D. signer.nextNonce：16 字节 CSPRNG → base64url 无填充 22 字符");
  const n1 = await fixedSigner.nextNonce();
  const n2 = await fixedSigner.nextNonce();
  check(
    "nextNonce 为 22 字符 [A-Za-z0-9_-]（无 = 填充）",
    REQUEST_NONCE_RE.test(n1) && REQUEST_NONCE_RE.test(n2),
  );
  const n1Bytes = Buffer.from(n1, "base64url");
  check(
    "nextNonce 解码恰为 16 字节且 base64url 可逆",
    n1Bytes.length === 16 && n1Bytes.toString("base64url") === n1,
  );
  check("连续两次 nextNonce 不同", n1 !== n2);
  check("newPopNonce 同样为 16B base64url", REQUEST_NONCE_RE.test(await pop.newPopNonce()));
  const proofRandom = await popCore.createSessionProof(fixedSigner, APP_USER_ID);
  check(
    "未传 nonce 时 createSessionProof 取 signer.nextNonce() 新随机值",
    REQUEST_NONCE_RE.test(proofRandom.popNonce) && proofRandom.popNonce !== SESSION_NONCE,
  );
  check(
    "随机 nonce 的会话签名通过 Node 互验 true",
    verifySessionProof(pubRaw, APP_USER_ID, proofRandom) === true,
  );

  // ================= E. 设备密钥生成 / 持久化 =================
  section("E. 设备密钥生成 + storage 持久化（按 appUserId 隔离，不暴露私钥）");
  const mem = new MemoryStorage();
  const keyA = pop.popKeyStorageKey("user-a");
  check(
    "storage 键按 appUserId 命名且互不冲突",
    keyA !== pop.popKeyStorageKey("user-b") &&
      keyA.indexOf("user-a") >= 0 &&
      keyA.indexOf(pop.POP_STORAGE_PREFIX) === 0,
  );
  const signerA1 = await pop.getOrCreateMiniappPopSigner("user-a", { storage: mem });
  const pubA1B64 = await signerA1.publicKeyB64();
  const storedA1 = mem.map.get(keyA);
  check("首次调用生成密钥并写入 storage", mem.sets === 1 && typeof storedA1 === "string");
  check(
    "storage 保存 32 字节种子的 standard base64（44 字符）",
    storedA1.length === 44 &&
      decodeB64(storedA1).length === 32 &&
      decodeB64(storedA1).toString("base64") === storedA1,
  );
  check(
    "公钥为裸 32 字节 standard base64（44 字符）",
    decodeB64(pubA1B64).length === 32 && pubA1B64.length === 44,
  );
  check(
    "公钥 != storage 种子（公钥不是私钥）",
    pubA1B64 !== storedA1 && !decodeB64(pubA1B64).equals(decodeB64(storedA1)),
  );
  check("随机生成的种子不是 RFC 向量种子", storedA1 !== Buffer.from(RFC_SEED).toString("base64"));
  const signerA2 = await pop.getOrCreateMiniappPopSigner("user-a", { storage: mem });
  check(
    "同 appUserId 再次调用复用既有密钥：公钥不变、不重写 storage（不轮换）",
    (await signerA2.publicKeyB64()) === pubA1B64 &&
      mem.map.get(keyA) === storedA1 &&
      mem.sets === 1,
  );
  const signerB = await pop.getOrCreateMiniappPopSigner("user-b", { storage: mem });
  const pubBB64 = await signerB.publicKeyB64();
  check(
    "不同 appUserId 各自生成独立密钥",
    pubBB64 !== pubA1B64 &&
      mem.map.get(pop.popKeyStorageKey("user-b")) !== storedA1 &&
      mem.sets === 2,
  );
  check(
    "storage 中只有两个身份各自的种子键（无签名/会话字段）",
    Array.from(mem.map.keys()).sort().join(",") ===
      [pop.popKeyStorageKey("user-a"), pop.popKeyStorageKey("user-b")].sort().join(","),
  );
  const restarted = new MemoryStorage(Object.fromEntries(mem.map));
  const signerARestart = await pop.getOrCreateMiniappPopSigner("user-a", { storage: restarted });
  check(
    "模拟重启（仅保留 storage 字符串）后公钥不变且不再写 storage",
    (await signerARestart.publicKeyB64()) === pubA1B64 && restarted.sets === 0,
  );
  check(
    "重启后持久化密钥签名仍通过 Node 互验 true",
    verifyEd25519(
      decodeB64(pubA1B64),
      "restart-payload",
      decodeB64(await signerARestart.sign("restart-payload")),
    ) === true,
  );
  check(
    "PopSigner 只暴露三个方法、无任何私钥字段",
    Object.keys(signerA1).sort().join(",") === "nextNonce,publicKeyB64,sign" &&
      JSON.stringify(signerA1) === "{}",
  );
  const corrupt1 = new MemoryStorage({ [keyA]: "not-base64!!" });
  await expectReject(
    "损坏的种子（非法 base64）→ 抛错且不静默轮换",
    () => pop.getOrCreateMiniappPopSigner("user-a", { storage: corrupt1 }),
    /损坏|非法/,
  );
  check(
    "损坏数据保持原样、未写入新密钥",
    corrupt1.map.get(keyA) === "not-base64!!" && corrupt1.sets === 0,
  );
  const shortSeedB64 = Buffer.alloc(16, 3).toString("base64");
  const corrupt2 = new MemoryStorage({ [keyA]: shortSeedB64 });
  await expectReject(
    "损坏的种子（16 字节 != 32 字节）→ 抛错且不覆写",
    () => pop.getOrCreateMiniappPopSigner("user-a", { storage: corrupt2 }),
    /长度异常/,
  );
  check(
    "长度异常数据保持原样、未写入新密钥",
    corrupt2.map.get(keyA) === shortSeedB64 && corrupt2.sets === 0,
  );
  await expectReject(
    "空 appUserId → 拒绝生成/读取设备密钥",
    () => pop.getOrCreateMiniappPopSigner("", { storage: new MemoryStorage() }),
    /appUserId/,
  );
  const throwingStorage = {
    get() {
      return null;
    },
    set() {
      throw new Error("storage full mock");
    },
    remove() {},
  };
  await expectReject(
    "storage 写入失败 → 上抛（不返回未持久化密钥）",
    () => pop.getOrCreateMiniappPopSigner("user-x", { storage: throwingStorage }),
    /storage full mock/,
  );
  check(
    "base64ToBytes 严格解码：合法输入正确、非法输入抛错",
    Buffer.from(pop.base64ToBytes("AAECAwQ=")).toString("hex") === "0001020304" &&
      ["", "AAA", "AA=A", "A===", "!!!!", "AAAA===="].every((bad) => {
        try {
          pop.base64ToBytes(bad);
          return false;
        } catch {
          return true;
        }
      }),
  );

  // ================= F. 会话 nonce 一次性存取 =================
  section("F. 会话 nonce storage：按 appUserId 区分、取出即删、非法值不保存");
  const ns = new MemoryStorage();
  check("未保存时取出为 null", pop.takeStoredSessionNonce("user-a", { storage: ns }) === null);
  pop.saveStoredSessionNonce("user-a", SESSION_NONCE, { storage: ns });
  check(
    "保存到独立于密钥键的会话 nonce 键",
    ns.map.get(pop.popSessionNonceStorageKey("user-a")) === SESSION_NONCE &&
      pop.popSessionNonceStorageKey("user-a") !== pop.popKeyStorageKey("user-a"),
  );
  check(
    "其他 appUserId 取不到（按身份隔离）",
    pop.takeStoredSessionNonce("user-b", { storage: ns }) === null &&
      ns.map.has(pop.popSessionNonceStorageKey("user-a")),
  );
  check(
    "首次取出返回保存值并立即从 storage 删除",
    pop.takeStoredSessionNonce("user-a", { storage: ns }) === SESSION_NONCE &&
      !ns.map.has(pop.popSessionNonceStorageKey("user-a")),
  );
  check(
    "再次取出为 null（只能用一次）",
    pop.takeStoredSessionNonce("user-a", { storage: ns }) === null,
  );
  const badStore = new MemoryStorage();
  const badVals = [
    "short",
    "has space in it",
    "bad!nonce_123",
    "has=padding_value_123",
    "A".repeat(129),
    "",
    undefined,
    null,
    12345,
  ];
  for (const bad of badVals) pop.saveStoredSessionNonce("user-bad", bad, { storage: badStore });
  check(
    "非法/缺失响应 nonce 一律忽略（8-128 字符集校验），不写 storage",
    badStore.map.size === 0 && badStore.sets === 0,
  );
  pop.saveStoredSessionNonce("user-c", "valid_nonce_1234", { storage: ns });
  pop.clearStoredSessionNonce("user-c", { storage: ns });
  check(
    "clearStoredSessionNonce 清除已保存 nonce",
    !ns.map.has(pop.popSessionNonceStorageKey("user-c")) &&
      pop.takeStoredSessionNonce("user-c", { storage: ns }) === null,
  );
  const legacyB64Nonce = "A".repeat(128);
  pop.saveStoredSessionNonce("user-max", legacyB64Nonce, { storage: ns });
  check(
    "128 字符边界合法 nonce 可保存并取出",
    pop.takeStoredSessionNonce("user-max", { storage: ns }) === legacyB64Nonce,
  );

  // ================= G. wx.getRandomValues 路径（去掉 globalThis.crypto） =================
  section("G. 小程序随机源：去掉 globalThis.crypto 后走 wx.getRandomValues（模拟微信基础库）");
  const cryptoDescriptor = Object.getOwnPropertyDescriptor(globalThis, "crypto");
  const savedWx = globalThis.wx;
  try {
    Object.defineProperty(globalThis, "crypto", {
      value: undefined,
      configurable: true,
      writable: true,
    });
    const gBackend = makeFakeWx(null);
    globalThis.wx = gBackend.wxApi;
    check(
      "环境确认：globalThis.crypto 已不可用",
      typeof globalThis.crypto === "undefined" || globalThis.crypto === undefined,
    );
    const wxSigner = await pop.getOrCreateMiniappPopSigner("wx-only-user");
    const wxSeedStored = gBackend.storage.get(pop.popKeyStorageKey("wx-only-user"));
    check(
      "无 globalThis.crypto：默认 wx storage + wx.getRandomValues 生成 32B 种子并持久化",
      typeof wxSeedStored === "string" &&
        decodeB64(wxSeedStored).length === 32 &&
        gBackend.generated.length === 1 &&
        gBackend.generated[0].length === 32 &&
        decodeB64(wxSeedStored).equals(Buffer.from(gBackend.generated[0])),
    );
    const wxPubB64 = await wxSigner.publicKeyB64();
    check("wx 随机种子派生公钥为合法裸 32 字节", decodeB64(wxPubB64).length === 32);
    const wxPubRaw = decodeB64(wxPubB64);
    const wxN1 = await wxSigner.nextNonce();
    const wxN2 = await wxSigner.nextNonce();
    check(
      "wx 路径 nextNonce：向 wx.getRandomValues 要 16 字节 → base64url 无填充 22 字符",
      gBackend.generated.length === 3 &&
        gBackend.generated[1].length === 16 &&
        wxN1 === Buffer.from(gBackend.generated[1]).toString("base64url") &&
        REQUEST_NONCE_RE.test(wxN1),
    );
    check(
      "wx 路径连续两次 nextNonce 不同",
      wxN1 !== wxN2 &&
        gBackend.generated[2].length === 16 &&
        wxN2 === Buffer.from(gBackend.generated[2]).toString("base64url"),
    );
    const wxProof = await popCore.createSessionProof(wxSigner, "wx-user", wxN1);
    check(
      "wx 路径签出的会话 proof 通过 Node 互验 true（不依赖 crypto.subtle）",
      wxProof.devicePubKey === wxPubB64 &&
        verifySessionProof(wxPubRaw, "wx-user", wxProof) === true,
    );
    const wxHdr = await popCore.createPopHeader(wxSigner, "GET", "/api/v1/labs?patientId=p1");
    check(
      "wx 路径签出的 X-PoP 通过 Node 互验 true（请求 nonce 22 字符、签名 64B）",
      verifyRequestHeader(wxPubRaw, "GET", "/api/v1/labs", wxHdr["X-PoP"]) === true,
    );

    globalThis.wx = {
      getRandomValues(opt) {
        queueMicrotask(() => opt.fail({ errMsg: "getRandomValues:fail mock" }));
      },
    };
    await expectReject(
      "wx.getRandomValues fail 回调 → 明确抛错",
      () => pop.secureRandomBytes(16),
      /wx\.getRandomValues 失败/,
    );
    globalThis.wx = {
      getRandomValues(opt) {
        queueMicrotask(() =>
          opt.success({ randomValues: new ArrayBuffer(opt.length - 1), errMsg: "ok" }),
        );
      },
    };
    await expectReject(
      "wx.getRandomValues 返回长度异常 → 抛错",
      () => pop.secureRandomBytes(16),
      /长度异常/,
    );
    globalThis.wx = {
      getRandomValues() {
        throw new Error("sync boom mock");
      },
    };
    await expectReject(
      "wx.getRandomValues 同步抛错 → 转为 rejected Promise",
      () => pop.secureRandomBytes(16),
      /sync boom mock/,
    );
    globalThis.wx = undefined;
    await expectReject(
      "无任何安全随机源（无 crypto 且无 wx）→ 抛错，绝不降级 Math.random",
      () => pop.secureRandomBytes(16),
      /没有安全随机源/,
    );
    const noRandStore = new MemoryStorage();
    await expectReject(
      "无安全随机源时生成设备密钥 → 抛错",
      () => pop.getOrCreateMiniappPopSigner("u-norand", { storage: noRandStore }),
      /没有安全随机源/,
    );
    check("失败时 storage 未写入任何种子", noRandStore.map.size === 0 && noRandStore.sets === 0);
    await expectReject(
      "无 wx storage 时默认存储路径 → 明确抛错",
      () => pop.getOrCreateMiniappPopSigner("u-nowx"),
      /没有 wx storage/,
    );
  } finally {
    if (cryptoDescriptor) Object.defineProperty(globalThis, "crypto", cryptoDescriptor);
    if (savedWx === undefined) delete globalThis.wx;
    else globalThis.wx = savedWx;
  }

  // ================= H. apiWithSession 端到端（模拟 wx.request） =================
  section("H. apiWithSession 端到端：parse-session 注入三元组；受保护请求带 Bearer + 动态 X-PoP");
  const sessionNonceQueue = ["responseNonce_AAA1", "responseNonce_BBB2", "responseNonce_CCC3"];
  const backend = makeFakeWx((req) => {
    if (req.url === api.MINIAPP_API_BASE + "/api/v1/auth/parse-session" && req.method === "POST") {
      return {
        statusCode: 200,
        data: {
          accessToken: "token-abc",
          expiresIn: "600",
          tokenType: "Bearer",
          scope: "parse",
          appUserId: req.data.appUserId,
          nonce: sessionNonceQueue.shift(),
        },
      };
    }
    if (req.url.indexOf("/api/v1/labs") >= 0 && req.method === "GET")
      return { statusCode: 200, data: [] };
    return { statusCode: 404, data: { error: "unexpected request" } };
  });
  const savedWxForH = globalThis.wx;
  globalThis.wx = backend.wxApi;
  try {
    const client1 = await api.apiWithSession();
    check(
      "首次 apiWithSession 只发 1 个请求：POST parse-session",
      backend.requests.length === 1 &&
        backend.requests[0].method === "POST" &&
        backend.requests[0].url === api.MINIAPP_API_BASE + "/api/v1/auth/parse-session",
    );
    const req0 = backend.requests[0];
    const appUserId = api.getAppUserId();
    check(
      "getAppUserId 为持久化在 wx storage 身份键的非空字符串",
      typeof appUserId === "string" &&
        appUserId.length > 0 &&
        backend.storage.get(popCore.IDENTITY_STORAGE_KEY) === appUserId,
    );
    check(
      "换会话请求 header 带 content-type，尚无 authorization / X-PoP（未持 token）",
      req0.header["content-type"] === "application/json" &&
        req0.header.authorization === undefined &&
        req0.header["X-PoP"] === undefined,
    );
    check(
      "parse-session body 仅含 appUserId + PoP 三元组（无更多字段）",
      Object.keys(req0.data).sort().join(",") === "appUserId,devicePubKey,popNonce,popSignature",
    );
    check("body.appUserId === getAppUserId()", req0.data.appUserId === appUserId);
    check(
      "body.devicePubKey 为裸 32B standard base64（44 字符）",
      typeof req0.data.devicePubKey === "string" &&
        req0.data.devicePubKey.length === 44 &&
        decodeB64(req0.data.devicePubKey).length === 32,
    );
    check(
      "body.popNonce 为 22 字符 base64url 新随机 nonce（无保存值时）",
      REQUEST_NONCE_RE.test(req0.data.popNonce),
    );
    check(
      "body.popSignature 为 64B standard base64",
      decodeB64(req0.data.popSignature).length === 64 &&
        decodeB64(req0.data.popSignature).toString("base64") === req0.data.popSignature,
    );
    check(
      "Node verifyEd25519 true：parse-session 的 popSignature 验签通过（<appUserId>|<popNonce>）",
      verifySessionProof(decodeB64(req0.data.devicePubKey), appUserId, req0.data) === true,
    );
    check(
      "负例 false：篡改 parse-session 的 appUserId 后验签失败",
      verifyEd25519(
        decodeB64(req0.data.devicePubKey),
        appUserId + "x|" + req0.data.popNonce,
        decodeB64(req0.data.popSignature),
      ) === false,
    );
    check(
      "负例 false：篡改 parse-session 的 popSignature 后验签失败",
      verifyEd25519(
        decodeB64(req0.data.devicePubKey),
        appUserId + "|" + req0.data.popNonce,
        tamperB64(req0.data.popSignature),
      ) === false,
    );
    const storedSeedB64 = backend.storage.get(pop.popKeyStorageKey(appUserId));
    check(
      "设备种子已按 appUserId 持久化到 wx storage，入库值与签名公钥匹配",
      typeof storedSeedB64 === "string" &&
        decodeB64(storedSeedB64).length === 32 &&
        (await pop.createMiniappPopSigner(decodeB64(storedSeedB64)).publicKeyB64()) ===
          req0.data.devicePubKey,
    );
    check(
      "私钥种子未进入请求（body 三元组无 seed/privateKey）",
      JSON.stringify(req0.data).indexOf(storedSeedB64) < 0,
    );
    check(
      "client.popSigner 已注入且公钥与设备公钥一致",
      client1.popSigner !== null &&
        typeof client1.popSigner === "object" &&
        (await client1.popSigner.publicKeyB64()) === req0.data.devicePubKey,
    );
    check(
      "会话响应 nonce 已保存（responseNonce_AAA1），供下一次换会话一次性使用",
      backend.storage.get(pop.popSessionNonceStorageKey(appUserId)) === "responseNonce_AAA1",
    );

    const labs = await client1.listLabs("patient-1");
    check("listLabs 请求成功返回", Array.isArray(labs) && backend.requests.length === 2);
    const labsReq = backend.requests[1];
    check(
      "受保护请求为 GET /api/v1/labs?patientId=patient-1",
      labsReq.method === "GET" &&
        labsReq.url === api.MINIAPP_API_BASE + "/api/v1/labs?patientId=patient-1",
    );
    check(
      "受保护请求携带 authorization: Bearer token-abc",
      labsReq.header.authorization === "Bearer token-abc",
    );
    const devPubRaw = decodeB64(req0.data.devicePubKey);
    const labsPop = parseRequestPopHeader(labsReq.header["X-PoP"]);
    check(
      "受保护请求动态附加 X-PoP：<nonce>.<signatureBase64>（nonce 22 字符随机）",
      labsPop !== null,
      String(labsReq.header["X-PoP"]),
    );
    check(
      "Node verifyEd25519 true：GET|/api/v1/labs|<nonce> 验签通过（query 不入签名）",
      verifyRequestHeader(devPubRaw, "GET", "/api/v1/labs", labsReq.header["X-PoP"]) === true,
    );
    check(
      "负例 false：把 query 计入载荷后验签失败",
      labsPop !== null &&
        verifyEd25519(
          devPubRaw,
          "GET|/api/v1/labs?patientId=patient-1|" + labsPop.nonce,
          labsPop.sig,
        ) === false,
    );
    check(
      "负例 false：改动方法/签名后验签失败",
      labsPop !== null &&
        verifyEd25519(devPubRaw, "POST|/api/v1/labs|" + labsPop.nonce, labsPop.sig) === false &&
        verifyEd25519(devPubRaw, "GET|/api/v1/labs|" + labsPop.nonce, tamperB64(labsPop.sigB64)) ===
          false,
    );
    check(
      "请求级 nonce 不是会话响应 nonce（每个请求新随机，且未误消费已保存会话 nonce）",
      labsPop !== null &&
        labsPop.nonce !== "responseNonce_AAA1" &&
        backend.storage.get(pop.popSessionNonceStorageKey(appUserId)) === "responseNonce_AAA1",
    );

    await client1.listLabs();
    const labsReq2 = backend.requests[2];
    const labsPop2 = parseRequestPopHeader(labsReq2.header["X-PoP"]);
    check(
      "第二个受保护请求使用全新 X-PoP nonce 且验签通过",
      labsPop !== null &&
        labsPop2 !== null &&
        labsPop2.nonce !== labsPop.nonce &&
        verifyRequestHeader(devPubRaw, "GET", "/api/v1/labs", labsReq2.header["X-PoP"]) === true,
    );

    const client2 = await api.apiWithSession();
    check(
      "已有 token 时 apiWithSession 不再换会话（仅复用 token；请求数仍 3）",
      backend.requests.length === 3,
    );
    check(
      "复用时注入的是同一持久化设备公钥",
      (await client2.popSigner.publicKeyB64()) === req0.data.devicePubKey,
    );
    await client2.listLabs();
    check(
      "复用 token 的受保护请求仍带 Bearer + 新 X-PoP，并通过 Node 互验 true",
      backend.requests.length === 4 &&
        backend.requests[3].header.authorization === "Bearer token-abc" &&
        parseRequestPopHeader(backend.requests[3].header["X-PoP"]) !== null &&
        verifyRequestHeader(
          devPubRaw,
          "GET",
          "/api/v1/labs",
          backend.requests[3].header["X-PoP"],
        ) === true,
    );
    check(
      "多次调用未轮换设备种子（storage 原值未变）",
      backend.storage.get(pop.popKeyStorageKey(appUserId)) === storedSeedB64,
    );
  } finally {
    if (savedWxForH === undefined) delete globalThis.wx;
    else globalThis.wx = savedWxForH;
  }

  // ================= I. 会话 nonce 一次性消费 / 失败换新随机 =================
  section("I. 会话 nonce 一次性：优先用上次响应保存值、用后即删、失败自动换新随机重试");
  const memN = new MemoryStorage();
  const signerN = await pop.getOrCreateMiniappPopSigner("nonce-user", { storage: memN });
  const pubN = decodeB64(await signerN.publicKeyB64());
  const nextResponses = ["responseNonce_AAA1", "responseNonce_BBB2", "responseNonce_CCC3"];
  const successCalls = [];
  const successClient = {
    async parseSession(proof) {
      successCalls.push(proof);
      return { accessToken: "t", nonce: nextResponses.shift() };
    },
  };
  const s1 = await api.parseMiniappSession(successClient, "nonce-user", signerN, { storage: memN });
  check(
    "第 1 次（无保存 nonce）→ 使用新随机 22 字符 nonce",
    successCalls.length === 1 && REQUEST_NONCE_RE.test(successCalls[0].popNonce),
  );
  check(
    "第 1 次 proof 签名通过 Node 互验 true",
    verifySessionProof(pubN, "nonce-user", successCalls[0]) === true,
  );
  check(
    "第 1 次成功后保存响应 nonce（responseNonce_AAA1）",
    s1.nonce === "responseNonce_AAA1" &&
      memN.map.get(pop.popSessionNonceStorageKey("nonce-user")) === "responseNonce_AAA1",
  );
  const removesBefore2 = memN.removes;
  const s2 = await api.parseMiniappSession(successClient, "nonce-user", signerN, { storage: memN });
  check(
    "第 2 次优先使用上次响应 nonce（responseNonce_AAA1）",
    successCalls.length === 2 && successCalls[1].popNonce === "responseNonce_AAA1",
  );
  check(
    "第 2 次取值时已先从 storage 删除（removes +1），随后保存本次响应 nonce（BBB2）",
    memN.removes === removesBefore2 + 1 &&
      s2.nonce === "responseNonce_BBB2" &&
      memN.map.get(pop.popSessionNonceStorageKey("nonce-user")) === "responseNonce_BBB2",
  );
  check(
    "第 2 次用保存的 nonce 签名通过 Node 互验 true",
    verifySessionProof(pubN, "nonce-user", successCalls[1]) === true,
  );
  const s3 = await api.parseMiniappSession(successClient, "nonce-user", signerN, { storage: memN });
  check(
    "第 3 次使用第 2 次响应 nonce（BBB2），链条每个 nonce 只消费一次",
    successCalls.length === 3 &&
      successCalls[2].popNonce === "responseNonce_BBB2" &&
      verifySessionProof(pubN, "nonce-user", successCalls[2]) === true,
  );
  check(
    "第 3 次成功后保存本次响应 nonce（CCC3）",
    s3.nonce === "responseNonce_CCC3" &&
      memN.map.get(pop.popSessionNonceStorageKey("nonce-user")) === "responseNonce_CCC3",
  );

  const failCalls = [];
  let failSuccess = 0;
  const failClient = {
    async parseSession(proof) {
      failCalls.push(proof);
      if (proof.popNonce === "expiredNonce_ZZ9")
        throw new Error("POST /api/v1/auth/parse-session -> 401 mock");
      failSuccess += 1;
      return { accessToken: "t2", nonce: "responseNonce_F" + failSuccess + "_ok" };
    },
  };
  pop.saveStoredSessionNonce("nonce-user", "expiredNonce_ZZ9", { storage: memN });
  const removesBefore4 = memN.removes;
  const s4 = await api.parseMiniappSession(failClient, "nonce-user", signerN, { storage: memN });
  check(
    "保存的旧 nonce 被服务端拒绝 → 自动丢弃并用新随机 nonce 重试一次（共 2 次调用）",
    failCalls.length === 2 &&
      failCalls[0].popNonce === "expiredNonce_ZZ9" &&
      failCalls[1].popNonce !== "expiredNonce_ZZ9",
  );
  check(
    "重试 nonce 是新随机 22 字符且签名通过 Node 互验 true",
    REQUEST_NONCE_RE.test(failCalls[1].popNonce) &&
      verifySessionProof(pubN, "nonce-user", failCalls[1]) === true,
  );
  check(
    "失败旧 nonce 在取出时即从 storage 删除（removes +1，不会再次使用）",
    memN.removes === removesBefore4 + 1,
  );
  check(
    "重试成功后保存新响应 nonce（responseNonce_F1_ok）",
    s4.nonce === "responseNonce_F1_ok" &&
      memN.map.get(pop.popSessionNonceStorageKey("nonce-user")) === "responseNonce_F1_ok",
  );

  const deadCalls = [];
  const deadClient = {
    async parseSession(proof) {
      deadCalls.push(proof);
      throw new Error("server down mock " + proof.popNonce);
    },
  };
  pop.saveStoredSessionNonce("nonce-user", "expiredNonce_ZZ9", { storage: memN });
  await expectReject(
    "旧 nonce 与新随机重试都失败 → 错误上抛",
    () => api.parseMiniappSession(deadClient, "nonce-user", signerN, { storage: memN }),
    /server down mock/,
  );
  check(
    "两次失败：先试保存的旧 nonce，再试新随机 nonce 各一次",
    deadCalls.length === 2 &&
      deadCalls[0].popNonce === "expiredNonce_ZZ9" &&
      REQUEST_NONCE_RE.test(deadCalls[1].popNonce) &&
      deadCalls[1].popNonce !== "expiredNonce_ZZ9" &&
      verifySessionProof(pubN, "nonce-user", deadCalls[1]) === true,
  );
  check(
    "两次失败后 storage 不留旧 nonce，也没有新 nonce",
    !memN.map.has(pop.popSessionNonceStorageKey("nonce-user")),
  );

  const invalidMem = new MemoryStorage({
    [pop.popSessionNonceStorageKey("u-invalid")]: "bad nonce with space!",
  });
  const invalidCalls = [];
  const invalidClient = {
    async parseSession(proof) {
      invalidCalls.push(proof);
      return { accessToken: "t3", nonce: "srvNonce_valid_01" };
    },
  };
  await api.parseMiniappSession(invalidClient, "u-invalid", signerN, { storage: invalidMem });
  check(
    "storage 里格式非法的 nonce 被清理，改用新随机 nonce 一次成功；响应新 nonce 保存",
    invalidCalls.length === 1 &&
      REQUEST_NONCE_RE.test(invalidCalls[0].popNonce) &&
      invalidCalls[0].popNonce !== "bad nonce with space!" &&
      invalidMem.map.get(pop.popSessionNonceStorageKey("u-invalid")) === "srvNonce_valid_01",
  );

  const legacyMem = new MemoryStorage({
    [pop.popSessionNonceStorageKey("u-legacy")]: "srvNonce_prev_01",
  });
  const legacyCalls = [];
  const legacyClient = {
    async parseSession(proof) {
      legacyCalls.push(proof);
      return { accessToken: "t4" };
    },
  };
  await api.parseMiniappSession(legacyClient, "u-legacy", signerN, { storage: legacyMem });
  check(
    "响应不带 nonce（兼容旧服务端）→ 不保存空值，旧 nonce 仍已一次性消费",
    legacyCalls[0].popNonce === "srvNonce_prev_01" &&
      !legacyMem.map.has(pop.popSessionNonceStorageKey("u-legacy")),
  );

  check(
    "不同 appUserId 的 nonce 互不串用",
    (function () {
      const isoMem = new MemoryStorage();
      pop.saveStoredSessionNonce("iso-a", "srvNonce_iso_A1", { storage: isoMem });
      return (
        pop.takeStoredSessionNonce("iso-b", { storage: isoMem }) === null &&
        pop.takeStoredSessionNonce("iso-a", { storage: isoMem }) === "srvNonce_iso_A1"
      );
    })(),
  );

  // ================= J. 首次并发 single-flight / 失败清缓存可重试 =================
  section("J. 首次并发 single-flight：同 appUserId 只生成/持久化同一 signer；失败清缓存可重试");
  const cDesc = Object.getOwnPropertyDescriptor(globalThis, "crypto");
  const savedWxJ = globalThis.wx;
  try {
    let randCalls = 0;
    let randCtr = 0;
    let failRandom = 0;
    const fillDeterministic = (arr) => {
      for (let i = 0; i < arr.length; i += 1) {
        randCtr = (randCtr * 33 + 17) & 0xff;
        arr[i] = randCtr;
      }
      return arr;
    };
    Object.defineProperty(globalThis, "crypto", {
      configurable: true,
      writable: true,
      value: {
        getRandomValues(arr) {
          randCalls += 1;
          if (failRandom > 0) {
            failRandom -= 1;
            throw new Error("CSPRNG down mock");
          }
          return fillDeterministic(arr);
        },
      },
    });

    // J1: 同 tick 并发首次创建（原实现会在每个调用各自的 storage.get 中都读到 null）。
    const cMem = new MemoryStorage();
    const cUid = "concurrent-first-user";
    const cKey = pop.popKeyStorageKey(cUid);
    const concurrent = Array.from({ length: 8 }, () =>
      pop.getOrCreateMiniappPopSigner(cUid, { storage: cMem }),
    );
    check(
      "同 tick 并发 8 次调用返回同一 in-flight Promise 引用（single-flight）",
      concurrent.every((p) => p === concurrent[0]),
    );
    const signers = await Promise.all(concurrent);
    const cPub = await signers[0].publicKeyB64();
    const cSeedStored = cMem.map.get(cKey);
    check(
      "并发首次只生成 1 个 32B 种子（CSPRNG 仅调用 1 次）",
      randCalls === 1 && typeof cSeedStored === "string" && decodeB64(cSeedStored).length === 32,
    );
    check(
      "并发所有调用拿到同一 signer 实例（对象引用相同）",
      signers.every((s) => s === signers[0]),
    );
    check(
      "并发首次只持久化 1 次（storage.sets === 1）且只读 1 次 storage",
      cMem.sets === 1 && cMem.gets === 1,
    );
    check(
      "落盘种子与返回 signer 公钥匹配（不会出现登记 A 落盘 B）",
      (await pop.createMiniappPopSigner(decodeB64(cSeedStored)).publicKeyB64()) === cPub,
    );
    const cProof = await popCore.createSessionProof(signers[7], cUid, "concurrentSessionNonce_1");
    check(
      "并发返回的 signer 签出的会话 proof 通过 Node 互验 true，负例篡改 nonce 为 false",
      verifySessionProof(decodeB64(cPub), cUid, cProof) === true &&
        verifyEd25519(
          decodeB64(cPub),
          cUid + "|x" + cProof.popNonce,
          decodeB64(cProof.popSignature),
        ) === false,
    );
    const cGetsAfter = cMem.gets;
    const afterSigner = await pop.getOrCreateMiniappPopSigner(cUid, { storage: cMem });
    check(
      "并发完成后复用同一已解析 signer：不重复读/写 storage、不重新生成随机数",
      afterSigner === signers[0] && cMem.gets === cGetsAfter && cMem.sets === 1 && randCalls === 1,
    );

    // J2: 同一 storage 下不同 appUserId 并发不串台。
    const isoMemJ = new MemoryStorage();
    const randBeforeIso = randCalls;
    const [jIsoA, jIsoB] = await Promise.all([
      pop.getOrCreateMiniappPopSigner("j-iso-user-A", { storage: isoMemJ }),
      pop.getOrCreateMiniappPopSigner("j-iso-user-B", { storage: isoMemJ }),
    ]);
    const [jPubA, jPubB] = [await jIsoA.publicKeyB64(), await jIsoB.publicKeyB64()];
    check(
      "同一 storage 并发不同 appUserId 不串台：各自生成/持久化独立密钥，公钥不同",
      jIsoA !== jIsoB &&
        jPubA !== jPubB &&
        isoMemJ.sets === 2 &&
        randCalls === randBeforeIso + 2 &&
        isoMemJ.map.get(pop.popKeyStorageKey("j-iso-user-A")) !==
          isoMemJ.map.get(pop.popKeyStorageKey("j-iso-user-B")),
    );

    // J3: 同一 appUserId 不同 storage 实例必须隔离（不能按纯 uid 共用缓存）。
    const jStore1 = new MemoryStorage();
    const jStore2 = new MemoryStorage();
    const [jSameUid1, jSameUid2] = await Promise.all([
      pop.getOrCreateMiniappPopSigner("j-same-uid-two-stores", { storage: jStore1 }),
      pop.getOrCreateMiniappPopSigner("j-same-uid-two-stores", { storage: jStore2 }),
    ]);
    check(
      "同 appUserId 不同 storage 实例不共享缓存/密钥（storage+uid 维度隔离，不按纯 uid 串台）",
      jSameUid1 !== jSameUid2 &&
        (await jSameUid1.publicKeyB64()) !== (await jSameUid2.publicKeyB64()) &&
        jStore1.sets === 1 &&
        jStore2.sets === 1,
    );

    // J4: CSPRNG 失败（CSPRNG 抛错）→ 并发调用共享 rejected，缓存清除，随后重试成功。
    const randFailMem = new MemoryStorage();
    const randFailUid = "j-retry-after-random-failure";
    failRandom = 1;
    const randFailPromises = Array.from({ length: 4 }, () =>
      pop.getOrCreateMiniappPopSigner(randFailUid, { storage: randFailMem }),
    );
    const randFailResults = await Promise.allSettled(randFailPromises);
    check(
      "CSPRNG 失败：并发调用都 rejected（共享同一失败 Promise），storage 未写入种子，CSPRNG 只尝试 1 次",
      randFailResults.every(
        (r) =>
          r.status === "rejected" && /CSPRNG down mock/.test(String(r.reason && r.reason.message)),
      ) &&
        randFailMem.map.size === 0 &&
        randFailMem.sets === 0 &&
        randFailMem.gets === 1,
    );
    const randRetrySigner = await pop.getOrCreateMiniappPopSigner(randFailUid, {
      storage: randFailMem,
    });
    const randRetrySeed = randFailMem.map.get(pop.popKeyStorageKey(randFailUid));
    check(
      "CSPRNG 失败后清缓存 → 重试重新生成并持久化成功，落盘公钥与返回 signer 一致",
      typeof randRetrySeed === "string" &&
        decodeB64(randRetrySeed).length === 32 &&
        randFailMem.sets === 1 &&
        (await pop.createMiniappPopSigner(decodeB64(randRetrySeed)).publicKeyB64()) ===
          (await randRetrySigner.publicKeyB64()),
    );

    // J5: storage.set 失败（首次持久化抛错）→ 并发调用共享 rejected，缓存清除，随后重试成功。
    const flakyMem = new MemoryStorage();
    const flakyUid = "j-retry-after-storage-failure";
    let failSet = 1;
    let setAttempts = 0;
    const flakyStorage = {
      get(k) {
        return flakyMem.get(k);
      },
      set(k, v) {
        setAttempts += 1;
        if (failSet > 0) {
          failSet -= 1;
          throw new Error("storage full mock");
        }
        flakyMem.set(k, v);
      },
      remove(k) {
        flakyMem.remove(k);
      },
    };
    const flakyPromises = Array.from({ length: 4 }, () =>
      pop.getOrCreateMiniappPopSigner(flakyUid, { storage: flakyStorage }),
    );
    check(
      "storage 写入失败路径同样 single-flight：并发调用共享同一 in-flight Promise",
      flakyPromises.every((p) => p === flakyPromises[0]),
    );
    const flakyResults = await Promise.allSettled(flakyPromises);
    check(
      "storage.set 失败 → 所有并发调用 rejected（不返回未持久化 signer），storage 无种子",
      flakyResults.every(
        (r) =>
          r.status === "rejected" && /storage full mock/.test(String(r.reason && r.reason.message)),
      ) &&
        flakyMem.map.size === 0 &&
        flakyMem.sets === 0 &&
        setAttempts === 1,
    );
    const flakyRetry = await pop.getOrCreateMiniappPopSigner(flakyUid, { storage: flakyStorage });
    const flakySeed = flakyMem.map.get(pop.popKeyStorageKey(flakyUid));
    check(
      "storage 写入失败后清缓存 → 重试持久化成功且落盘种子与返回 signer 公钥一致",
      setAttempts === 2 &&
        flakyMem.sets === 1 &&
        typeof flakySeed === "string" &&
        (await pop.createMiniappPopSigner(decodeB64(flakySeed)).publicKeyB64()) ===
          (await flakyRetry.publicKeyB64()),
    );
    check(
      "重试成功后缓存重新建立：再次调用复用同一 signer 且不重复写 storage",
      (await pop.getOrCreateMiniappPopSigner(flakyUid, { storage: flakyStorage })) === flakyRetry &&
        flakyMem.sets === 1,
    );

    // J6: 模拟微信 wx.getRandomValues 异步回调（无 globalThis.crypto）：随机尚未返回时第二个调用已加入同一 in-flight。
    const wxMemJ = new Map();
    const pendingRandJ = [];
    let wxSetCallsJ = 0;
    globalThis.wx = {
      getStorageSync(k) {
        return wxMemJ.has(k) ? wxMemJ.get(k) : "";
      },
      setStorageSync(k, v) {
        wxSetCallsJ += 1;
        wxMemJ.set(k, v);
      },
      removeStorageSync(k) {
        wxMemJ.delete(k);
      },
      getRandomValues(opt) {
        pendingRandJ.push(opt);
      },
    };
    Object.defineProperty(globalThis, "crypto", {
      value: undefined,
      configurable: true,
      writable: true,
    });
    const wxUidJ = "j-delayed-wx-user";
    const wxP1 = pop.getOrCreateMiniappPopSigner(wxUidJ);
    const wxP2 = pop.getOrCreateMiniappPopSigner(wxUidJ);
    check(
      "wx.getRandomValues 尚未返回时：第二个调用直接加入同一 in-flight Promise，未发起第二次随机请求",
      wxP1 === wxP2 && pendingRandJ.length === 1 && pendingRandJ[0].length === 32,
    );
    pendingRandJ[0].success({
      randomValues: Uint8Array.from({ length: 32 }, (_, i) => (i * 7 + 3) & 0xff).buffer,
      errMsg: "getRandomValues:ok",
    });
    const [wxS1, wxS2] = await Promise.all([wxP1, wxP2]);
    check(
      "异步随机返回后：并发双方得到同一 signer，storage 只写入一次且公钥与落盘种子匹配",
      wxS1 === wxS2 &&
        wxSetCallsJ === 1 &&
        wxMemJ.size === 1 &&
        (await pop
          .createMiniappPopSigner(decodeB64(wxMemJ.get(pop.popKeyStorageKey(wxUidJ))))
          .publicKeyB64()) === (await wxS1.publicKeyB64()),
    );
  } finally {
    if (cDesc) Object.defineProperty(globalThis, "crypto", cDesc);
    if (savedWxJ === undefined) delete globalThis.wx;
    else globalThis.wx = savedWxJ;
  }

  // ================= K. apiWithSession 并发 single-flight（会话/token） =================
  section(
    "K. apiWithSession 并发：无 token 时只发起 1 次 parse-session、共享同一 token；失败清 in-flight 可重试",
  );
  const savedWxK = globalThis.wx;
  try {
    const apiModulePath = require.resolve("../src/lib/api.ts");
    const loadFreshApi = () => {
      // 清除模块缓存拿到全新的 _appUserId / _token / _sessionPromise 状态（模拟新页面/冷启动）。
      delete require.cache[apiModulePath];
      return require(apiModulePath);
    };
    const flushTasks = () => new Promise((resolve) => setTimeout(resolve, 0));
    const isParseSession = (r) => r.url.indexOf("/api/v1/auth/parse-session") >= 0;
    const isLabs = (r) => r.url.indexOf("/api/v1/labs") >= 0;

    // K1: 无 _token 时同 tick 并发 8 次 apiWithSession；手动暂存 parse-session 响应以稳定复现重叠窗口。
    const freshK1 = loadFreshApi();
    const k1 = makeManualWx();
    globalThis.wx = k1.wxApi;
    const pendingK1 = Array.from({ length: 8 }, () => freshK1.apiWithSession());
    let settledK1 = 0;
    pendingK1.forEach((p) => {
      p.then(
        () => {
          settledK1 += 1;
        },
        () => {
          settledK1 += 1;
        },
      );
    });
    await flushTasks();
    const parseCountWhilePendingK1 = k1.requests.filter(isParseSession).length;
    check(
      "K1 并发 8 次无 token 调用在 parse-session 未返回期间：只发出 1 个 parse-session（其余加入同一 in-flight 会话），尚无调用提前完成",
      k1.pending.length === 1 &&
        parseCountWhilePendingK1 === 1 &&
        k1.requests.length === 1 &&
        settledK1 === 0 &&
        k1.requests[0].url === freshK1.MINIAPP_API_BASE + "/api/v1/auth/parse-session",
      "pending=" +
        k1.pending.length +
        ", parseReqs=" +
        parseCountWhilePendingK1 +
        ", settled=" +
        settledK1,
    );

    const tokenK1 = "token-single-flight-K1";
    const parseBodyK1 = k1.pending[0].record.data;
    const uidK1 = parseBodyK1.appUserId;
    // 无论实现是否有 bug，都对当前所有暂存的 parse-session 响应，避免测试挂起（有 bug 时断言会明确 FAIL）。
    for (const pr of k1.pending.splice(0)) {
      pr.opt.success({
        statusCode: 200,
        data: {
          accessToken: tokenK1,
          expiresIn: "600",
          tokenType: "Bearer",
          scope: "parse",
          appUserId: pr.record.data.appUserId,
          nonce: "sessionNonceK1_0001",
        },
        header: {},
        errMsg: "request:ok",
      });
    }
    const clientsK1 = await Promise.all(pendingK1);
    const parseReqsAfterK1 = k1.requests.filter(isParseSession);
    check(
      "K1 唯一一次会话响应唤醒全部 8 个并发调用（都成功返回 client）",
      clientsK1.length === 8 &&
        settledK1 === 8 &&
        clientsK1.every((c) => c && typeof c.listLabs === "function"),
    );
    check(
      "K1 全部完成后 parse-session 总数仍为 1（并发窗口内没有重复换会话/没有重复消费 nonce）",
      parseReqsAfterK1.length === 1 && k1.pending.length === 0,
      "parseReqs=" + parseReqsAfterK1.length,
    );
    check(
      "K1 唯一 parse-session 的 proof 通过 Node 互验 true（裸 32B 公钥、签名载荷 appUserId|popNonce）",
      verifySessionProof(decodeB64(parseBodyK1.devicePubKey), uidK1, parseBodyK1) === true &&
        parseBodyK1.appUserId === uidK1,
    );
    const pubsK1 = await Promise.all(clientsK1.map((c) => c.popSigner.publicKeyB64()));
    check(
      "K1 8 个并发调用返回的 client 均注入同一持久化设备公钥 signer",
      pubsK1.every((p) => p === parseBodyK1.devicePubKey),
    );

    // 每个并发调用方用自己的 client 发受保护请求：必须都带同一个 tokenK1 + 各自可验的请求级 X-PoP。
    const labsResultsK1 = await Promise.all(clientsK1.map((c) => c.listLabs()));
    const labsReqsK1 = k1.requests.filter(isLabs);
    const devPubK1Raw = decodeB64(parseBodyK1.devicePubKey);
    check(
      "K1 8 个 client 并发发 listLabs：全部带同一 authorization: Bearer token-single-flight-K1（后完成者未覆盖为另一会话 token）",
      labsResultsK1.length === 8 &&
        labsReqsK1.length === 8 &&
        labsReqsK1.every((r) => r.header.authorization === "Bearer " + tokenK1),
    );
    check(
      "K1 这 8 个受保护请求的 X-PoP nonce 各不相同（每请求新随机）且 Node 验签均 true",
      labsReqsK1.length === 8 &&
        new Set(labsReqsK1.map((r) => (r.header["X-PoP"] || "").split(".")[0])).size === 8 &&
        labsReqsK1.every(
          (r) =>
            verifyRequestHeader(devPubK1Raw, "GET", "/api/v1/labs", r.header["X-PoP"]) === true,
        ),
    );

    // 已有 _token 后并发调用：直接复用，不得再换会话。
    const extraClientsK1 = await Promise.all(
      Array.from({ length: 4 }, () => freshK1.apiWithSession()),
    );
    check(
      "K1 已有 _token 后并发 4 次 apiWithSession：全部复用已有会话（parse-session 仍只有 1 个）",
      extraClientsK1.length === 4 &&
        extraClientsK1.every((c) => c && c.popSigner !== null) &&
        k1.requests.filter(isParseSession).length === 1 &&
        k1.pending.length === 0,
    );
    await extraClientsK1[0].listLabs();
    const lastReqK1 = k1.requests[k1.requests.length - 1];
    check(
      "K1 复用路径的受保护请求仍带同一 Bearer token + 可验签 X-PoP",
      lastReqK1.header.authorization === "Bearer " + tokenK1 &&
        verifyRequestHeader(devPubK1Raw, "GET", "/api/v1/labs", lastReqK1.header["X-PoP"]) === true,
    );

    // K2: 首次换会话失败 → 并发调用共享 rejected、清 in-flight、不设置 token；随后重试（并再次并发）成功且共享同一新 token。
    const freshK2 = loadFreshApi();
    const k2 = makeManualWx();
    globalThis.wx = k2.wxApi;
    const failedCallsK2 = Array.from({ length: 5 }, () => freshK2.apiWithSession());
    const settledResultK2 = Promise.allSettled(failedCallsK2);
    await flushTasks();
    const firstParseCountK2 = k2.requests.filter(isParseSession).length;
    check(
      "K2 首次并发 5 次无 token 调用：挂起时只发出 1 个 parse-session",
      k2.pending.length === 1 && firstParseCountK2 === 1,
      "pending=" + k2.pending.length + ", parseReqs=" + firstParseCountK2,
    );
    for (const pr of k2.pending.splice(0)) {
      pr.opt.success({
        statusCode: 503,
        data: { error: "session unavailable mock" },
        header: {},
        errMsg: "request:ok",
      });
    }
    const failSettledK2 = await settledResultK2;
    check(
      "K2 换会话失败（503）：并发 5 个调用全部 rejected 并透传 503（共享同一失败），没有返回 client",
      failSettledK2.length === 5 &&
        failSettledK2.every(
          (r) => r.status === "rejected" && /503/.test(String(r.reason && r.reason.message)),
        ),
      failSettledK2.map((r) => String(r.reason && r.reason.message)).join(" | "),
    );

    const retryOneK2 = freshK2.apiWithSession();
    await flushTasks();
    const retryParseCountK2 = k2.requests.filter(isParseSession).length;
    check(
      "K2 失败后 in-flight 已清理、_token 未设置 → 重试能重新发起新的 parse-session（总数变 2）",
      k2.pending.length === 1 && retryParseCountK2 === 2,
      "pending=" + k2.pending.length + ", parseReqs=" + retryParseCountK2,
    );
    const retryTwoK2 = freshK2.apiWithSession();
    await flushTasks();
    const retryParseCount2K2 = k2.requests.filter(isParseSession).length;
    check(
      "K2 重试挂起期间再次并发调用：加入同一新 in-flight（仍只有 1 个 pending parse-session、总数仍 2）",
      k2.pending.length === 1 && retryParseCount2K2 === 2,
      "pending=" + k2.pending.length + ", parseReqs=" + retryParseCount2K2,
    );

    const retryParseBodyK2 = k2.pending[0].record.data;
    const tokenK2 = "token-retry-K2";
    for (const pr of k2.pending.splice(0)) {
      pr.opt.success({
        statusCode: 200,
        data: {
          accessToken: tokenK2,
          expiresIn: "600",
          tokenType: "Bearer",
          scope: "parse",
          appUserId: pr.record.data.appUserId,
          nonce: "sessionNonceK2_0001",
        },
        header: {},
        errMsg: "request:ok",
      });
    }
    const [retryClientA, retryClientB] = await Promise.all([retryOneK2, retryTwoK2]);
    await Promise.all([retryClientA.listLabs(), retryClientB.listLabs()]);
    const retryLabsReqsK2 = k2.requests.filter(isLabs);
    const devPubK2Raw = decodeB64(retryParseBodyK2.devicePubKey);
    check(
      "K2 重试成功：两个等待方共享同一新会话 token（受保护请求均 Bearer token-retry-K2 且 X-PoP 验签 true）",
      retryLabsReqsK2.length === 2 &&
        retryLabsReqsK2.every(
          (r) =>
            r.header.authorization === "Bearer " + tokenK2 &&
            verifyRequestHeader(devPubK2Raw, "GET", "/api/v1/labs", r.header["X-PoP"]) === true,
        ),
    );
    check(
      "K2 重试成功后的新 parse-session proof 经 Node 互验 true（同一设备公钥，新随机/合法 nonce）",
      verifySessionProof(devPubK2Raw, retryParseBodyK2.appUserId, retryParseBodyK2) === true &&
        REQUEST_NONCE_RE.test(retryParseBodyK2.popNonce),
    );
  } finally {
    if (savedWxK === undefined) delete globalThis.wx;
    else globalThis.wx = savedWxK;
  }

  // ================= 汇总 =================
  console.log(
    "\nNode verifyEd25519 互验结果：正向=" +
      verifyEd25519(pubRaw, sessionPayload, proofSig) +
      "；负例(篡改载荷)=" +
      verifyEd25519(pubRaw, sessionPayload + "x", proofSig) +
      "；负例(篡改签名)=" +
      verifyEd25519(pubRaw, sessionPayload, tamperB64(proof.popSignature)),
  );
  console.log("\n=== S5-1c miniapp PoP smoke: " + passed + " passed, " + failed + " failed ===");
  if (failed > 0) process.exitCode = 1;
}

main().catch((e) => {
  console.error("pop-smoke crashed:", e);
  process.exitCode = 1;
});
