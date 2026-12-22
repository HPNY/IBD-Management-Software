import {
  decodeBackup,
  encodeBackup,
  LOCAL_DATA_KEYS,
  mergeBackup,
} from "@ibd/api-client";

export type LocalKey = keyof typeof LOCAL_DATA_KEYS;

/** 备份契约键 → 本机 storage 键。小程序只有打卡与注射两份本机数据。 */
const BACKUP_TO_LOCAL: Array<{ backup: string; local: LocalKey }> = [
  { backup: "symptoms", local: "checkins" },
  { backup: "injections", local: "injections" },
];

export function readLocal<T>(key: LocalKey): T[] {
  try {
    const v = wx.getStorageSync(LOCAL_DATA_KEYS[key]);
    return Array.isArray(v) ? (v as T[]) : [];
  } catch {
    return [];
  }
}

export function writeLocal(key: LocalKey, rows: unknown[]): void {
  try {
    wx.setStorageSync(LOCAL_DATA_KEYS[key], rows);
  } catch {
    /* 存储写满等异常不阻断 UI */
  }
}

/** 导出：本机两份数据 → ibders.backup.v2 JSON 文本。 */
export function exportBackupText(): string {
  const payload: Record<string, unknown> = {};
  for (const { backup, local } of BACKUP_TO_LOCAL) {
    payload[backup] = readLocal(local);
  }
  return encodeBackup(payload);
}

/** 导入：解析 ibders.backup.v2 → 按 id 幂等合并 → 回写本机。 */
export function importBackupText(
  text: string,
): { ok: true; added: number; skipped: number } | { ok: false; reason: string } {
  const decoded = decodeBackup(text);
  if (!decoded.ok) return decoded;
  const local: Record<string, unknown> = {};
  for (const { backup, local: localKey } of BACKUP_TO_LOCAL) {
    local[backup] = readLocal(localKey);
  }
  const merged = mergeBackup(local, decoded.data);
  for (const { backup, local: localKey } of BACKUP_TO_LOCAL) {
    writeLocal(localKey, (merged.data[backup] as unknown[]) ?? []);
  }
  return { ok: true, added: merged.added, skipped: merged.skipped };
}
