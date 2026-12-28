import { useCallback, useEffect, useState } from "react";
import type { ParseSkill, ParseSkillItemRule } from "@ibd/domain-types";
import {
  createClient,
  createSessionProof,
  IDENTITY_STORAGE_KEY,
  newAppUserId,
  type IbdApiClient,
} from "@ibd/api-client";
import { getWebPopSigner } from "../lib/web-pop";

const STORAGE_KEY = "ibd_web_skills";

type CommunitySummary = {
  id: string;
  hospital: string;
  reportType: string;
  currentVersion: string | null;
  usageCount: number;
  ratingAvg: number | null;
  ratingCount: number;
  composite: number;
};

function loadLocal(): ParseSkill[] {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? (parsed as ParseSkill[]) : [];
  } catch {
    return [];
  }
}

function persistLocal(next: ParseSkill[]) {
  localStorage.setItem(STORAGE_KEY, JSON.stringify(next));
}

/** C1.2 前端预检（服务端 scrub 为权威）。 */
function localScrubErrors(skill: ParseSkill): string[] {
  const errors: string[] = [];
  const blob = JSON.stringify(skill);
  if (/\b1[3-9]\d{9}\b/.test(blob)) errors.push("疑似手机号");
  if (/\b\d{17}[\dXx]\b/.test(blob)) errors.push("疑似身份证");
  if (/病[案历]号|住院号/.test(blob)) errors.push("疑似病案/住院号");
  return errors;
}

// S5-1b：PoP 会话必须绑定一个真实的 appUserId。历史上 Web 只读 key 不写入；
// 首次缺失时生成 UUID v4 并写回同一 localStorage 键，保证密钥按 appUserId 持久复用。
export function communityAppUserId(): string {
  const existing = localStorage.getItem(IDENTITY_STORAGE_KEY);
  if (existing) return existing;
  const uid = newAppUserId();
  localStorage.setItem(IDENTITY_STORAGE_KEY, uid);
  return uid;
}

function makeClient(): IbdApiClient {
  return createClient({
    baseUrl: import.meta.env.VITE_IBD_API_BASE ?? "",
    appUserId: communityAppUserId(),
  });
}

/** S5-1b：给社区 client 注入该 appUserId 专属 signer 并换取 PoP 会话（导出供自测验证真实接入路径）。 */
export async function ensureCommunityAuth(api: IbdApiClient): Promise<IbdApiClient> {
  const appUserId = api.appUserId;
  if (!appUserId) throw new Error("缺少社区匿名身份，无法生成 PoP 会话");
  // S5-1b：每次会话用该 uid 专属 signer 的随机新 nonce 签三元组；
  // 注入同一 signer 后，后续社区请求由 api-client 自动携带 X-PoP。
  // getWebPopSigner 持久化失败时 fail-closed：此处直接抛出，不设置 signer、不调用 communitySession。
  const signer = await getWebPopSigner(appUserId);
  api.setPopSigner(signer);
  const pop = await createSessionProof(signer, appUserId);
  const s = await api.communitySession(pop);
  api.setToken(s.accessToken);
  return api;
}

/** T6.1：Skill 社区（匿名发布 / 浏览 / 评分 / 协作）。 */
export default function SkillCommunity() {
  const [list, setList] = useState<CommunitySummary[]>([]);
  const [q, setQ] = useState("");
  const [msg, setMsg] = useState("");
  const [busy, setBusy] = useState(false);
  const [selected, setSelected] = useState<CommunitySummary | null>(null);
  const [score, setScore] = useState(5);
  const [comment, setComment] = useState("");
  const [detail, setDetail] = useState<{
    versions: {
      id: string;
      version: string;
      parentVersion: string | null;
      itemCount: number;
      usageCount: number;
    }[];
  } | null>(null);

  const ensureAuth = useCallback(ensureCommunityAuth, []);

  const refresh = useCallback(async () => {
    setBusy(true);
    try {
      const api = await ensureAuth(makeClient());
      const data = await api.searchCommunitySkills(q || undefined);
      setList(data);
      setMsg("");
    } catch (e) {
      setMsg(`社区加载失败：${e}`);
      setList([]);
    } finally {
      setBusy(false);
    }
  }, [q, ensureAuth]);

  useEffect(() => {
    void refresh();
  }, [refresh]);

  const [localSkills, setLocalSkills] = useState<ParseSkill[]>(() => loadLocal());

  // U17 A-min：只读订阅跨标签本地模板变化（不写回，不重置搜索/评分输入）。
  useEffect(() => {
    const onStorage = (e: StorageEvent) => {
      if (e.storageArea !== window.localStorage) return;
      if (e.key !== STORAGE_KEY && e.key !== null) return;
      setLocalSkills(loadLocal());
    };
    window.addEventListener("storage", onStorage);
    return () => window.removeEventListener("storage", onStorage);
  }, []);

  // 本页的发布/导入状态变化仍触发重读，保持既有同标签行为。
  useEffect(() => {
    setLocalSkills(loadLocal());
  }, [msg]);

  const publishLocal = async (skill: ParseSkill) => {
    const errs = localScrubErrors(skill);
    if (errs.length) {
      setMsg(`发布前检查未通过：${errs.join("；")}`);
      return;
    }
    setBusy(true);
    try {
      const api = await ensureAuth(makeClient());
      const payload = {
        hospital: skill.hospital,
        reportType: skill.reportType,
        version: skill.version || "1.0.0",
        dateExtraction: skill.dateExtraction,
        items: skill.items.map((it: ParseSkillItemRule) => ({
          name: it.name,
          pattern: it.pattern,
          ...(it.alias ? { alias: it.alias } : {}),
          ...(it.unit ? { unit: it.unit } : {}),
          ...(it.refRange ? { refRange: it.refRange } : {}),
          ...(it.multiline !== undefined ? { multiline: it.multiline } : {}),
        })),
      };
      await api.publishCommunitySkill(payload);
      setMsg(`已发布：${skill.hospital} · ${skill.reportType}`);
      await refresh();
    } catch (e) {
      setMsg(`发布失败：${e}`);
    } finally {
      setBusy(false);
    }
  };

  const importSkill = async (s: CommunitySummary) => {
    setBusy(true);
    try {
      const api = await ensureAuth(makeClient());
      const content = await api.communitySkillContent(s.id);
      const imported: ParseSkill = {
        hospital: content.hospital,
        reportType: content.reportType,
        version: content.version,
        dateExtraction: content.dateExtraction ?? { primary: "" },
        items: content.items ?? [],
      };
      const next = loadLocal();
      next.push(imported);
      persistLocal(next);
      setLocalSkills(loadLocal());
      setMsg(`已导入本地 Skill 模板：${imported.hospital} · ${imported.reportType}`);
    } catch (e) {
      setMsg(`导入失败：${e}`);
    } finally {
      setBusy(false);
    }
  };

  const submitRating = async () => {
    if (!selected) return;
    setBusy(true);
    try {
      const api = await ensureAuth(makeClient());
      await api.rateCommunitySkill(selected.id, {
        score,
        comment: comment || undefined,
      });
      setMsg("已评分");
      setComment("");
      await refresh();
    } catch (e) {
      setMsg(`评分失败：${e}`);
    } finally {
      setBusy(false);
    }
  };

  const loadDetail = async (s: CommunitySummary) => {
    setSelected(s);
    try {
      const api = await ensureAuth(makeClient());
      const d = await api.communitySkillDetail(s.id);
      setDetail(d);
    } catch (e) {
      setMsg(String(e));
    }
  };

  return (
    <div style={{ padding: 24, maxWidth: 880, margin: "0 auto" }}>
      <h1>Skill 社区</h1>
      <p style={{ color: "#64748B", fontSize: 13 }}>
        匿名分享医院报告解析模板（仅 Skill 规则
        JSON，不含原始病历/报告）。发布前会做脱敏检查；列表按综合分排序。
      </p>

      <div style={{ display: "flex", gap: 8, marginBottom: 12 }}>
        <input
          value={q}
          onChange={(e) => setQ(e.target.value)}
          placeholder="搜索医院 / 报告类型"
          style={{ flex: 1, padding: 8, borderRadius: 8, border: "1px solid #CBD5E1" }}
        />
        <button type="button" onClick={() => void refresh()} disabled={busy}>
          刷新
        </button>
      </div>

      {msg && (
        <div className="msg" style={{ marginBottom: 12, fontSize: 13 }}>
          {msg}
        </div>
      )}

      <h2 style={{ fontSize: 16 }}>社区模板（综合分 Top）</h2>
      {list.length === 0 && <div className="msg">暂无社区模板（可从下方本地模板发布）</div>}
      <ul style={{ listStyle: "none", padding: 0 }}>
        {list.map((s, idx) => (
          <li
            key={s.id}
            style={{
              border: "1px solid #E2E8F0",
              borderRadius: 12,
              padding: 12,
              marginBottom: 8,
            }}
          >
            <div style={{ fontWeight: 700 }}>
              {idx === 0 && list.length > 1 ? "★ Top · " : ""}
              {s.hospital} · {s.reportType}
            </div>
            <div style={{ fontSize: 12.5, color: "#64748B" }}>
              v{s.currentVersion ?? "—"} · 使用 {s.usageCount} · 评分 {s.ratingAvg ?? "—"}（
              {s.ratingCount}）· 综合 {s.composite}
            </div>
            <div style={{ marginTop: 8, display: "flex", gap: 8 }}>
              <button type="button" onClick={() => void loadDetail(s)}>
                详情
              </button>
              <button type="button" onClick={() => void importSkill(s)} disabled={busy}>
                导入本地
              </button>
            </div>
          </li>
        ))}
      </ul>

      {selected && detail && (
        <section style={{ marginTop: 16 }}>
          <h2 style={{ fontSize: 16 }}>
            详情 · {selected.hospital} · {selected.reportType}
          </h2>
          <ul>
            {detail.versions.map((v) => (
              <li key={v.id} style={{ fontSize: 13 }}>
                v{v.version}
                {v.parentVersion ? ` ← ${v.parentVersion}` : ""} · items {v.itemCount} · 使用{" "}
                {v.usageCount}
              </li>
            ))}
          </ul>
          <div style={{ display: "flex", gap: 8, alignItems: "center", marginTop: 8 }}>
            <label>
              评分{" "}
              <select value={score} onChange={(e) => setScore(Number(e.target.value))}>
                {[5, 4, 3, 2, 1].map((n) => (
                  <option key={n} value={n}>
                    {n} 星
                  </option>
                ))}
              </select>
            </label>
            <input
              value={comment}
              onChange={(e) => setComment(e.target.value)}
              placeholder="短评（可选，≤500 字，勿含病历）"
              style={{ flex: 1, padding: 6, borderRadius: 8, border: "1px solid #CBD5E1" }}
            />
            <button type="button" onClick={() => void submitRating()} disabled={busy}>
              提交评分
            </button>
          </div>
        </section>
      )}

      <h2 style={{ fontSize: 16, marginTop: 24 }}>我的本地模板（可发布）</h2>
      <ul style={{ listStyle: "none", padding: 0 }}>
        {localSkills.map((s, i) => (
          <li
            key={`${s.hospital}-${s.reportType}-${i}`}
            style={{
              border: "1px solid #E2E8F0",
              borderRadius: 12,
              padding: 12,
              marginBottom: 8,
            }}
          >
            <div style={{ fontWeight: 700 }}>
              {s.hospital} · {s.reportType}
            </div>
            <div style={{ fontSize: 12.5, color: "#64748B" }}>
              v{s.version} · items {s.items?.length ?? 0}
            </div>
            <button
              type="button"
              style={{ marginTop: 8 }}
              disabled={busy}
              onClick={() => void publishLocal(s)}
            >
              发布到社区（匿名）
            </button>
          </li>
        ))}
        {localSkills.length === 0 && <li className="msg">先到「Skill 模板」保存本地模板</li>}
      </ul>

      <p style={{ fontSize: 12, color: "#64748B" }}>
        不替代医生建议；社区评分仅供参考。请勿在模板中写入真实病历信息。
      </p>
    </div>
  );
}
