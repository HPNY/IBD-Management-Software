import type { LabItemDto } from "@ibd/api-client";
import type { LabItem } from "@ibd/domain-types";

/** 本机检验记录的唯一存储键（此前 Trends.tsx 与 DataExport.tsx 各写一份字面量） */
export const LAB_STORAGE_KEY = "ibd_web_labs";

export interface StoredLabRecord {
  /** 服务端 labResultId；旧导入数据可能没有 */
  id: string;
  /** 检验日期 YYYY-MM-DD */
  date: string;
  items: LabItem[];
  source?: "parse" | "import";
}

/** 写入本机前的输入：解析结果可直接传 LabItemDto[] */
export interface NewLabRecord {
  id?: string;
  date: string;
  items: readonly (LabItemDto | LabItem)[];
  source?: StoredLabRecord["source"];
}

export type AppendResult =
  | { ok: true; duplicated: boolean }
  | { ok: false; reason: string };

/**
 * 旧导入数据可能只有 name 没有 nameNorm，value 也可能是字符串；
 * 逐条归一化，坏项丢弃而不是整体失败。
 */
function normalizeItem(raw: unknown): LabItem | null {
  if (!raw || typeof raw !== "object") return null;
  const o = raw as Record<string, unknown>;
  const nameNorm =
    typeof o.nameNorm === "string"
      ? o.nameNorm
      : typeof o.name === "string"
        ? o.name
        : null;
  if (!nameNorm) return null;
  const value = typeof o.value === "number" ? o.value : Number(o.value);
  if (!Number.isFinite(value)) return null;
  return {
    nameNorm,
    nameRaw: typeof o.nameRaw === "string" ? o.nameRaw : nameNorm,
    value,
    unit: typeof o.unit === "string" ? o.unit : undefined,
    refMin: typeof o.refMin === "number" ? o.refMin : undefined,
    refMax: typeof o.refMax === "number" ? o.refMax : undefined,
    flag: o.flag === "high" || o.flag === "low" ? o.flag : null,
  };
}

function normalizeRecord(raw: unknown): StoredLabRecord | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as Record<string, unknown>;
  if (typeof r.date !== "string" || !Array.isArray(r.items)) return null;
  const items = r.items
    .map(normalizeItem)
    .filter((x): x is LabItem => x !== null);
  if (items.length === 0) return null;
  return {
    id:
      typeof r.id === "string"
        ? r.id
        : `${r.date}-${items.map((i) => i.nameNorm).join(",")}`,
    date: r.date,
    items,
    source: r.source === "parse" || r.source === "import" ? r.source : "import",
  };
}

/** 读本机记录；脏数据逐条丢弃，不整体抛错 */
export function readLabs(): { list: StoredLabRecord[]; error: string | null } {
  let raw: string | null;
  try {
    raw = localStorage.getItem(LAB_STORAGE_KEY);
  } catch {
    return { list: [], error: "无法读取本机存储" };
  }
  if (!raw) return { list: [], error: null };
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    return { list: [], error: "本机数据解析失败" };
  }
  if (!Array.isArray(parsed)) return { list: [], error: null };
  return {
    list: parsed
      .map(normalizeRecord)
      .filter((x): x is StoredLabRecord => x !== null),
    error: null,
  };
}

/** 去重键：日期 + 指标签名（与 App 侧 insertWithDedupe 的「检验＝日期+项目」同语义） */
function signature(rec: { date: string; items: readonly LabItem[] }): string {
  return `${rec.date}|${rec.items.map((i) => i.nameNorm).sort().join(",")}`;
}

/**
 * 追加（或按 date+指标签名覆盖）一条本机检验记录。
 * 不抛异常：调用方在解析成功分支里，抛错会把已成功写回云端的任务误标失败。
 */
export function appendLab(rec: NewLabRecord): AppendResult {
  const items = rec.items
    .map(normalizeItem)
    .filter((x): x is LabItem => x !== null);
  if (items.length === 0) return { ok: false, reason: "没有可保存的数值项" };
  const next: StoredLabRecord = {
    id: rec.id ?? `local-${Date.now()}`,
    date: rec.date,
    items,
    source: rec.source ?? "parse",
  };
  const { list } = readLabs();
  const sig = signature(next);
  const idx = list.findIndex((l) => signature(l) === sig);
  const merged =
    idx >= 0 ? list.map((l, i) => (i === idx ? next : l)) : [...list, next];
  merged.sort((a, b) => (a.date < b.date ? 1 : a.date > b.date ? -1 : 0));
  try {
    localStorage.setItem(LAB_STORAGE_KEY, JSON.stringify(merged));
  } catch (e) {
    return { ok: false, reason: e instanceof Error ? e.message : String(e) };
  }
  return { ok: true, duplicated: idx >= 0 };
}
