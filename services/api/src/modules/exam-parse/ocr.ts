/**
 * R14-16：图片型报告 OCR 适配层。
 *
 * 设计口径（PRD §2.1.5 第 1 步）：
 * - 文字型报告由调用方抽好文本，走 `parseText`，不经过本文件；
 * - 图片型报告先栅格化再走 OCR；本机未安装 OCR 引擎时**不静默丢弃**，
 *   返回 { ok: false, reason }，由 service 落「解析待核对」队列（人工补录）。
 *
 * 引擎选择（无需新增依赖）：
 * - `IBD_OCR_ENGINE=none` 显式关闭 OCR（默认在未装引擎的机器上等价）；
 * - `IBD_OCR_ENGINE=tesseract` 强制 tesseract；
 * - 缺省 auto：探测 PATH 上的 tesseract 可执行文件。
 * 语言包由 `IBD_OCR_LANG` 指定，默认 `chi_sim+eng`。
 */
import { execFileSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

export type OcrEngine = "tesseract" | "none";

export interface OcrStatus {
  engine: OcrEngine;
  available: boolean;
  /** 不可用时的原因（可直接展示给人工核对者）。 */
  reason: string | null;
  language: string;
  /** 探测到的可执行文件路径；不可用时为 null。 */
  binary: string | null;
}

export interface OcrSuccess {
  ok: true;
  text: string;
  engine: "tesseract";
  language: string;
}

export interface OcrFailure {
  ok: false;
  reason: string;
  engine: OcrEngine;
}

export type OcrResult = OcrSuccess | OcrFailure;

let cached: OcrStatus | null = null;

function envName(): string {
  return (process.env.IBD_OCR_ENGINE ?? "auto").trim().toLowerCase();
}

function detectTesseract(): { binary: string | null; version: string | null; reason: string | null } {
  const candidates = process.platform === "win32"
    ? ["tesseract", "tesseract.exe"]
    : ["tesseract"];
  for (const bin of candidates) {
    try {
      const out = execFileSync(bin, ["--version"], { encoding: "utf8", timeout: 10_000 });
      return { binary: bin, version: String(out).split("\n")[0]?.trim() ?? null, reason: null };
    } catch {
      // 继续尝试下一个候选名。
    }
  }
  return {
    binary: null,
    version: null,
    reason: "未检测到 OCR 引擎：PATH 上没有 tesseract（可用 IBD_OCR_ENGINE=none 显式关闭）",
  };
}

/** 探测当前 OCR 引擎（结果缓存；测试可用 resetOcrProbe 清缓存）。 */
export function resolveOcrStatus(): OcrStatus {
  if (cached) return cached;
  const lang = (process.env.IBD_OCR_LANG ?? "chi_sim+eng").trim() || "chi_sim+eng";
  const name = envName();
  if (name === "none") {
    cached = {
      engine: "none",
      available: false,
      reason: "OCR 已显式关闭（IBD_OCR_ENGINE=none）",
      language: lang,
      binary: null,
    };
    return cached;
  }
  const probe = detectTesseract();
  cached = {
    engine: probe.binary ? "tesseract" : "none",
    available: Boolean(probe.binary),
    reason: probe.reason,
    language: lang,
    binary: probe.binary,
  };
  return cached;
}

/** 仅供测试：清空引擎探测缓存。 */
export function resetOcrProbe(): void {
  cached = null;
}

function runTesseract(input: { imagePath?: string; base64?: string }, lang: string): OcrResult {
  const status = resolveOcrStatus();
  if (!status.available || !status.binary) {
    return { ok: false, reason: status.reason ?? "OCR 引擎不可用", engine: "none" };
  }
  let workDir: string | null = null;
  let imagePath = input.imagePath ?? null;
  try {
    if (!imagePath && input.base64) {
      const cleaned = input.base64.replace(/^data:[^;]+;base64,/, "");
      const buf = Buffer.from(cleaned, "base64");
      if (!buf.length) return { ok: false, reason: "图片内容为空", engine: "none" };
      workDir = mkdtempSync(join(tmpdir(), "ibd-ocr-"));
      imagePath = join(workDir, "report.img");
      writeFileSync(imagePath, buf);
    }
    if (!imagePath) {
      return { ok: false, reason: "缺少图片：需要 imageBase64 或 imagePath", engine: "none" };
    }
    const out = execFileSync(
      status.binary,
      [imagePath, "stdout", "-l", lang, "--psm", "6"],
      { encoding: "utf8", timeout: 60_000, maxBuffer: 16 * 1024 * 1024 },
    );
    const text = String(out ?? "").replace(/\r\n/g, "\n").trim();
    if (!text) {
      return { ok: false, reason: "OCR 未识别出文本（可能是纯图片或扫描质量过低）", engine: "tesseract" };
    }
    return { ok: true, text, engine: "tesseract", language: lang };
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    return { ok: false, reason: `OCR 执行失败：${msg}`.slice(0, 300), engine: status.engine };
  } finally {
    if (workDir) {
      try {
        rmSync(workDir, { recursive: true, force: true });
      } catch {
        // 临时目录清理失败不影响结果。
      }
    }
  }
}

/** 对图片（路径或 base64）做 OCR；不可用时返回结构化失败原因。 */
export function ocrImage(input: { imagePath?: string; base64?: string }): OcrResult {
  return runTesseract(input, resolveOcrStatus().language);
}
