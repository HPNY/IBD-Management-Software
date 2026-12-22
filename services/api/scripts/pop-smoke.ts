/**
 * B5 / P0-6 设备持有证明（PoP）冒烟。
 *
 * 覆盖决策 U2（公钥格式统一为裸 32 字节 + 12 字节 SPKI 头）与 U3（抢注 409）。
 * 运行：cd services/api; node -r ts-node/register/transpile-only scripts/pop-smoke.ts
 */

import { createHash, generateKeyPairSync, sign } from "node:crypto";
import { ConflictException } from "@nestjs/common";
import {
  newNonce,
  publicKeyFingerprint,
  sessionSignPayload,
  verifyEd25519,
} from "../src/auth/device-pop";
import { AuthService } from "../src/auth/auth.service";

const SPKI_PREFIX = Buffer.from("302a300506032b6570032100", "hex");

/** 生成一对 Ed25519 密钥，返回「裸 32 字节公钥」的 base64（客户端实际产出的形态）。 */
function newRawKeyPair(): { pubB64: string; sign: (data: string) => string } {
  const { publicKey, privateKey } = generateKeyPairSync("ed25519");
  const spki = publicKey.export({ format: "der", type: "spki" }) as Buffer;
  const raw = spki.subarray(spki.length - 32);
  if (!Buffer.concat([SPKI_PREFIX, raw]).equals(spki)) {
    throw new Error("SPKI prefix assumption broken");
  }
  return {
    pubB64: raw.toString("base64"),
    sign: (data: string) => sign(null, Buffer.from(data, "utf8"), privateKey).toString("base64"),
  };
}

/** 把裸 32 字节公钥包成 44 字节 DER SPKI（客户端用 tweetnacl / crypto.subtle 导出的形态）。 */
function toDerB64(rawB64: string): string {
  return Buffer.concat([SPKI_PREFIX, Buffer.from(rawB64, "base64")]).toString("base64");
}

const results: Record<string, unknown> = {};

async function main(): Promise<void> {

// 1) 核心回归：裸 32 字节公钥 + 正确签名 → 必须验签通过（修复前恒为 false）
const alice = newRawKeyPair();
const nonce = newNonce();
const payload = sessionSignPayload("app-user-aaaaaaaa", nonce);
const sig = alice.sign(payload);
if (!verifyEd25519(alice.pubB64, payload, sig)) {
  throw new Error("raw 32-byte Ed25519 public key must verify (regression not fixed)");
}
results["rawPubkeyVerifies"] = true;

// 2) 负例：错误签名 / 错误公钥 / 篡改后的 payload 都必须 false
const bob = newRawKeyPair();
results["wrongSignatureRejected"] = verifyEd25519(alice.pubB64, payload, bob.sign(payload)) === false;
results["wrongKeyRejected"] = verifyEd25519(bob.pubB64, payload, sig) === false;
results["tamperedPayloadRejected"] =
  verifyEd25519(alice.pubB64, payload + "x", sig) === false;

// 3) 公钥归一化（决策 F1）：44 字节 DER SPKI = 12 字节头 + 32 字节裸公钥。
//    B5 原实现**只认裸 32 字节**、拒收 44 字节（derSpkiRejected 当时为 true）；
//    F1 改为接受并剥头归一化，否则同一把密钥的两种导出形态会算出不同指纹，
//    出现「验签通过但 popKeyHash 对不上」的静默 401。
results["derSpkiAcceptedByVerify"] = verifyEd25519(toDerB64(alice.pubB64), payload, sig);
results["derSpkiFingerprintEqualsRaw"] =
  publicKeyFingerprint(toDerB64(alice.pubB64)) === publicKeyFingerprint(alice.pubB64);

// 44 字节但前缀不是 Ed25519 SPKI → 归一化 null → 验签 false
const badPrefix = Buffer.from(SPKI_PREFIX);
badPrefix[badPrefix.length - 1] ^= 0xff;
const wrongPrefixB64 = Buffer.concat([
  badPrefix,
  Buffer.from(alice.pubB64, "base64"),
]).toString("base64");
results["wrongPrefixRejected"] = verifyEd25519(wrongPrefixB64, payload, sig) === false;

// B5 原实现的旧断言留档：F1 后 44 字节 DER 已**接受**，故此处应为 false；
// 若有人把归一化改回「只认 32 字节」，该值会翻回 true 从而暴露回归。
results["derSpkiRejected"] = !results["derSpkiAcceptedByVerify"];
results["garbagePubkeyRejected"] = verifyEd25519("not-base64!!", payload, sig) === false;

// 4) 指纹稳定、与公钥绑定、且 32 字节形态与归一化前的实现逐字节一致
//    （恒等归一化 ⇒ sha256(32 字节) 前 16 字节 hex，不影响存量 JWT）
results["fingerprintStable"] =
  publicKeyFingerprint(alice.pubB64) === publicKeyFingerprint(alice.pubB64);
results["fingerprintDistinct"] =
  publicKeyFingerprint(alice.pubB64) !== publicKeyFingerprint(bob.pubB64);
results["fingerprint32Stable"] =
  publicKeyFingerprint(alice.pubB64) ===
  createHash("sha256").update(Buffer.from(alice.pubB64, "base64")).digest("hex").slice(0, 32);

// 5) 抢注防护：同 appUserId 换公钥 → 409（ConflictException）
const svc = Object.create(AuthService.prototype) as AuthService & {
  devicePubKeys: unknown;
};
const stored: Array<Record<string, unknown>> = [];
svc.devicePubKeys = {
  findOne: async () => stored[0] ?? null,
  create: (v: Record<string, unknown>) => v,
  save: async (v: Record<string, unknown>) => {
    stored[0] = v;
    return v;
  },
};
const register = (
  svc as unknown as {
    registerDevicePubKey: (a: string, p: string, h: string) => Promise<void>;
  }
).registerDevicePubKey.bind(svc);

const aliceHash = publicKeyFingerprint(alice.pubB64);
await register("app-user-aaaaaaaa", alice.pubB64, aliceHash);
results["firstRegistrationCreates"] = stored.length === 1;
await register("app-user-aaaaaaaa", alice.pubB64, aliceHash);
results["sameKeyAllowed"] = stored.length === 1;

let conflict = false;
try {
  await register("app-user-aaaaaaaa", bob.pubB64, publicKeyFingerprint(bob.pubB64));
} catch (err) {
  conflict = err instanceof ConflictException && err.getStatus() === 409;
}
results["foreignKeyRejected409"] = conflict;
results["storedKeyUnchanged"] = stored[0]?.["publicKey"] === alice.pubB64;

  console.log(JSON.stringify({ ok: true, ...results }, null, 2));
}

void main();