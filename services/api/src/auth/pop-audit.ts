/**
 * S5-1f 观察模式可观测性：按 scope 的进程内 PoP 计数快照（JSON 可序列化）。
 * - wouldReject：仅 REQUIRE_POP_AUDIT=true 且 REQUIRE_POP!==true 且三元组全缺时 +1（不拒、仍签发）。
 * - invalidSignature / invalidProof / keyConflict / sessionReplay：真实发生对应失败时按 scope +1（任何模式）。
 * - requestPopRejected：请求级 X-PoP 守卫的 401 分类计数（missing/invalid/replay/unknownKey）。
 * 计数为单实例进程内（重启清零，不跨实例聚合）；多实例取数需接入日志采集或后续外置存储。
 */
export const POP_SCOPES = [
  "parse_session",
  "sync_ciphertext",
  "push_register",
  "community",
] as const;

export type PopScope = (typeof POP_SCOPES)[number];

export type PopAuditCounter =
  "wouldReject" | "invalidSignature" | "invalidProof" | "keyConflict" | "sessionReplay";

export interface PopRequestRejectedCounters {
  missing: number;
  invalid: number;
  replay: number;
  unknownKey: number;
}

export interface PopAuditSnapshot {
  wouldReject: Record<PopScope, number>;
  invalidSignature: Record<PopScope, number>;
  invalidProof: Record<PopScope, number>;
  keyConflict: Record<PopScope, number>;
  sessionReplay: Record<PopScope, number>;
  requestPopRejected: PopRequestRejectedCounters;
}

export type RequestPopRejectionKind = keyof PopRequestRejectedCounters;

export function createPopAuditSnapshot(): PopAuditSnapshot {
  const zeros = (): Record<PopScope, number> => ({
    parse_session: 0,
    sync_ciphertext: 0,
    push_register: 0,
    community: 0,
  });
  return {
    wouldReject: zeros(),
    invalidSignature: zeros(),
    invalidProof: zeros(),
    keyConflict: zeros(),
    sessionReplay: zeros(),
    requestPopRejected: { missing: 0, invalid: 0, replay: 0, unknownKey: 0 },
  };
}
