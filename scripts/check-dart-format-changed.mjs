#!/usr/bin/env node
/**
 * Dart 侧增量格式门禁（T8.7）
 *
 * 为什么只查「本次变更的文件」：apps/mobile 有 75+ 个 Dart 文件且从未统一跑过
 * dart format，全量 `dart format --set-exit-if-changed .` 必然失败，门禁会永久红。
 * 改为只对本次 PR 触碰的 .dart 文件做检查，存量代码在「下次被修改时」自然收敛。
 * 策略与 T8.2 的 scripts/check-format-changed.mjs 完全一致。
 *
 * 依据：docs/code-review-standard.md §7（G0 门禁）
 * 用法：
 *   node scripts/check-dart-format-changed.mjs            # 自动推断 base，只查变更文件
 *   node scripts/check-dart-format-changed.mjs --all      # 全量检查 apps/mobile
 *   DART_FORMAT_BASE_REF=origin/main node scripts/check-dart-format-changed.mjs
 *   DART_BIN=/path/to/dart.exe node scripts/check-dart-format-changed.mjs
 */
import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(SCRIPT_DIR, "..");
const DART_DIR = path.join(ROOT, "apps", "mobile");
const CHECK_ALL = process.argv.includes("--all");

const SKIP_SEGMENT = [".dart_tool", "build", ".worktrees", "node_modules"];
/** 生成物不参与格式门禁：重新生成即可，手改没有意义。 */
const SKIP_SUFFIX = [".g.dart", ".freezed.dart", ".gr.dart", ".config.dart"];

function run(cmd, args) {
  const r = spawnSync(cmd, args, { cwd: ROOT, encoding: "utf8" });
  return { ok: r.status === 0, out: (r.stdout || "").trim(), err: (r.stderr || "").trim() };
}

function gitRefExists(ref) {
  return run("git", ["rev-parse", "--verify", "--quiet", `${ref}^{commit}`]).ok;
}

function resolveBase() {
  const candidates = [];
  if (process.env.DART_FORMAT_BASE_REF) candidates.push(process.env.DART_FORMAT_BASE_REF);
  if (process.env.GITHUB_BASE_REF) candidates.push(`origin/${process.env.GITHUB_BASE_REF}`);
  candidates.push("origin/main", "main", "HEAD~1");
  for (const ref of candidates) {
    if (gitRefExists(ref)) return ref;
  }
  return null;
}

/** 收集本次变更的 .dart 文件（含未提交改动与未跟踪的新文件）。 */
function changedDartFiles(base) {
  const names = new Set();

  if (base) {
    const r = run("git", ["diff", "--name-only", "--diff-filter=ACMR", `${base}...HEAD`]);
    if (!r.ok) {
      console.error(`[dart-format] git diff 失败：${r.err}`);
      process.exit(1);
    }
    r.out
      .split("\n")
      .filter(Boolean)
      .forEach((f) => names.add(f));
  }

  for (const args of [
    ["diff", "--name-only", "--diff-filter=ACMR", "--cached"],
    ["diff", "--name-only", "--diff-filter=ACMR"],
    ["ls-files", "--others", "--exclude-standard"],
  ]) {
    const r = run("git", args);
    if (r.ok)
      r.out
        .split("\n")
        .filter(Boolean)
        .forEach((f) => names.add(f));
  }

  return [...names].filter((f) => {
    if (path.extname(f).toLowerCase() !== ".dart") return false;
    if (SKIP_SUFFIX.some((s) => f.endsWith(s))) return false;
    const normalized = f.split("/").join(path.sep);
    if (SKIP_SEGMENT.some((d) => normalized.includes(`${path.sep}${d}${path.sep}`))) return false;
    return existsSync(path.join(ROOT, f));
  });
}

/** 解析 dart 可执行文件：DART_BIN > FLUTTER_ROOT 下的 dart-sdk > PATH 上的 dart。 */
function resolveDartBin() {
  if (process.env.DART_BIN) return process.env.DART_BIN;
  const exe = process.platform === "win32" ? "dart.exe" : "dart";
  const candidates = [];
  if (process.env.FLUTTER_ROOT) {
    candidates.push(path.join(process.env.FLUTTER_ROOT, "bin", "cache", "dart-sdk", "bin", exe));
  }
  for (const c of candidates) {
    if (existsSync(c)) return c;
  }
  return "dart";
}

function quote(arg) {
  return /[\s"]/.test(arg) ? `"${arg.replace(/"/g, '\\"')}"` : arg;
}

function runDart(args, cwd) {
  const bin = resolveDartBin();
  if (/\.(bat|cmd)$/i.test(bin)) {
    const cmd = [bin, ...args].map(quote).join(" ");
    return spawnSync("cmd.exe", ["/d", "/s", "/c", cmd], {
      cwd,
      encoding: "utf8",
      maxBuffer: 64 * 1024 * 1024,
    });
  }
  const direct = spawnSync(bin, args, {
    cwd,
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
  });
  // Windows 上 PATH 里的 dart 可能是 dart.bat，CreateProcess 只补 .exe 后缀 → ENOENT。
  // 此时退回 cmd.exe 解释执行，避免门禁因为启动方式而假红。
  if (direct.error && direct.error.code === "ENOENT" && process.platform === "win32") {
    const cmd = [bin, ...args].map(quote).join(" ");
    return spawnSync("cmd.exe", ["/d", "/s", "/c", cmd], {
      cwd,
      encoding: "utf8",
      maxBuffer: 64 * 1024 * 1024,
    });
  }
  return direct;
}

const base = CHECK_ALL ? null : resolveBase();
let targets;
if (CHECK_ALL) {
  targets = ["."];
  console.log("[dart-format] --all：全量检查 apps/mobile");
} else {
  const files = changedDartFiles(base);
  if (files.length === 0) {
    console.log("[dart-format] 本次变更没有需要检查的 .dart 文件，跳过。");
    process.exit(0);
  }
  console.log(`[dart-format] base=${base ?? "(无，仅本地改动)"}，检查 ${files.length} 个文件`);
  files.forEach((f) => console.log(`  - ${f}`));
  targets = files.map((f) => path.relative(DART_DIR, path.join(ROOT, f)));
}

if (!existsSync(DART_DIR)) {
  console.error(`[dart-format] 未找到 ${DART_DIR}`);
  process.exit(1);
}

// 分批传入，避免 Windows 命令行长度上限（8191 字符）把门禁变成假红。
const CHUNK = 60;
let failed = false;
for (let i = 0; i < targets.length; i += CHUNK) {
  const chunk = targets.slice(i, i + CHUNK);
  const res = runDart(["format", "--output=none", "--set-exit-if-changed", ...chunk], DART_DIR);
  process.stdout.write(res.stdout || "");
  process.stderr.write(res.stderr || "");
  if (res.error) {
    console.error(`[dart-format] 启动 dart 失败：${res.error.message}`);
    console.error("  解除条件：把 Dart SDK 加入 PATH，或设置 DART_BIN / FLUTTER_ROOT。");
    process.exit(2);
  }
  if (res.status !== 0) failed = true;
}

if (failed) {
  console.error(
    "\n[dart-format] 上述文件的格式不符合 dart format 的输出。\n" +
      "  修复：cd apps/mobile && dart format <文件>\n" +
      "  说明：门禁只检查本次变更的文件（见 scripts/check-dart-format-changed.mjs 顶部注释）。",
  );
  process.exit(1);
}

console.log("[dart-format] 通过。");
