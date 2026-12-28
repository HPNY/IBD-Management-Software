// S5-1d App 端 PoP 跨端互验脚本（Node 20+，内置 node:crypto，无需 npm 依赖）。
//
// 用法：
//   flutter test test/pop_signer_test.dart --reporter expanded > out.txt
//   node tool/pop_interop_verify.mjs <out.txt>
// 或把 POP_INTEROP_VECTOR= 后面的 JSON 数组直接通过 stdin 传入（参数 -）。
//
// 校验：每条向量用 Node 的 Ed25519（verify(null, msg, publicKey, sig)）验证为 true；
// 篡改消息（追加 '!'）后为 false；用另一把公钥验签为 false。任何一项不符则退出码 1。
import { createPublicKey, verify } from 'node:crypto';
import { readFileSync } from 'node:fs';

const SPKI_PREFIX = Buffer.from('302a300506032b6570032100', 'hex');
const inputArg = process.argv[2] ?? '-';
const rawText = inputArg === '-'
  ? readFileSync(0, 'utf8')
  : readFileSync(inputArg, 'utf8');

const marker = 'POP_INTEROP_VECTOR=';
let jsonText;
const markerAt = rawText.indexOf(marker);
if (markerAt >= 0) {
  const rest = rawText.slice(markerAt + marker.length);
  const end = rest.indexOf('\n');
  jsonText = (end >= 0 ? rest.slice(0, end) : rest).trim();
} else {
  jsonText = rawText.slice(rawText.indexOf('[')).trim();
}
const vectors = JSON.parse(jsonText);
if (!Array.isArray(vectors) || vectors.length === 0) {
  throw new Error('no interop vectors found');
}

function publicKeyFromRawB64(pubB64) {
  const raw = Buffer.from(pubB64, 'base64');
  if (raw.length !== 32) throw new Error(`raw public key must be 32 bytes, got ${raw.length}`);
  return createPublicKey({
    key: Buffer.concat([SPKI_PREFIX, raw]),
    format: 'der',
    type: 'spki',
  });
}

const results = vectors.map((v, idx) => {
  const key = publicKeyFromRawB64(v.pub);
  const signature = Buffer.from(v.signature, 'base64');
  const message = Buffer.from(v.message, 'utf8');
  const valid = verify(null, message, key, signature);
  const tamperedValid = verify(null, Buffer.concat([message, Buffer.from('!')]), key, signature);
  const other = vectors.find((o) => o.pub !== v.pub) ?? vectors[(idx + 1) % vectors.length];
  const otherKey = publicKeyFromRawB64(other.pub);
  const wrongKeyValid = other.pub === v.pub ? null : verify(null, message, otherKey, signature);
  return { name: v.name, pubBytes: Buffer.from(v.pub, 'base64').length, signatureBytes: signature.length, valid, tamperedValid, wrongKeyValid };
});

console.log(JSON.stringify({ node: process.version, vectors: results.length, results }, null, 2));
if (results.some((r) => !r.valid || r.tamperedValid || r.wrongKeyValid === true)) {
  process.exitCode = 1;
}
