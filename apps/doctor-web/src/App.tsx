import { useCallback, useEffect, useMemo, useState } from "react";
import QRCode from "qrcode";

const API = "/api/v1";
/** P1-11：待问清单按授权码隔离，只存本机（不入库，避免越权留存患者数据）。 */
const PENDING_KEY_PREFIX = "ibd_doctor_pending:";
const NL = String.fromCharCode(10);
const CORE_LAB_KEYS = [
  "血红蛋白",
  "超敏c反应蛋白",
  "c反应蛋白",
  "血沉",
  "白蛋白",
  "钙卫蛋白",
  "血小板",
];
const IBD_LABEL: Record<string, string> = { crohns: "克罗恩病", uc: "溃疡性结肠炎" };
const ROUTE_LABEL: Record<string, string> = { oral: "口服", sc: "皮下", iv: "静脉" };
const ACTION_LABEL: Record<string, string> = { view: "查看", note: "写建议" };

type Me = {
  id: string;
  name: string;
  hospital?: string | null;
  reviewStatus: string;
};

type PatientRow = {
  grantId: string;
  patientId: string;
  scope: string[];
  expiresAt: string;
  ibdType?: string | null;
};

type LabItem = {
  id?: string;
  nameNorm: string;
  value: number | null;
  unit?: string | null;
  refMin?: number | null;
  refMax?: number | null;
  flag?: "high" | "low" | null;
};

type LabRow = { id: string; date: string; hospital?: string | null; items?: LabItem[] | null };

type DiaryRow = {
  id: string;
  date: string;
  painLevel?: number | null;
  diarrheaCount?: number | null;
  bowelCount?: number | null;
  stoolType?: number | null;
  bloodyStool?: "none" | "trace" | "obvious" | null;
  urgency?: boolean | null;
  mucus?: boolean | null;
  overallFeeling?: "better" | "same" | "worse" | null;
};

type MedRow = {
  id: string;
  drugName: string;
  brandName?: string | null;
  category?: string | null;
  dosage: string;
  frequency: string;
  route: "oral" | "sc" | "iv";
  startDate: string;
  endDate?: string | null;
  status: "active" | "paused" | "stopped";
  reason?: string | null;
};

type InjectionRow = {
  id: string;
  drug: string;
  plannedDate: string;
  actualDate?: string | null;
  phase: "induction" | "maintenance";
  dose: string;
  route: "sc" | "iv";
  weekNumber: number;
  deviationDays?: number | null;
  deviationReason?: string | null;
  deviationNote?: string | null;
  nextAppointment?: string | null;
};

type AuditRow = {
  id: string;
  doctorId: string;
  patientId: string;
  action: string;
  resourceId?: string | null;
  createdAt: string;
};

type NoteRow = { id: string; content: string; createdAt: string };

type DetailPayload = {
  grantId: string;
  scope: string[];
  expiresAt: string;
  patient?: { id: string; ibdType?: string | null } | null;
  ibdType?: string | null;
  labs?: LabRow[] | null;
  symptoms?: DiaryRow[] | null;
  medications?: MedRow[] | null;
  injections?: InjectionRow[] | null;
  alerts?: { recentBloodDays: number; note: string } | null;
  summaryText?: string;
  notes?: NoteRow[] | null;
};

async function api<T>(
  path: string,
  init?: RequestInit & { token?: string | null },
): Promise<T> {
  const { token, headers, ...rest } = init ?? {};
  const res = await fetch(`${API}${path}`, {
    ...rest,
    headers: {
      "Content-Type": "application/json",
      ...(token ? { authorization: `Bearer ${token}` } : {}),
      ...(headers ?? {}),
    },
  });
  if (!res.ok) {
    const text = await res.text();
    throw new Error(`${res.status} ${text}`);
  }
  return (await res.json()) as T;
}

/* ---------- 格式化与类型守卫 ---------- */

function pad(n: number): string {
  return n < 10 ? `0${n}` : String(n);
}

/** date 列返回 "YYYY-MM-DD" 字符串，直接截取可避免时区导致的前后一天漂移。 */
function fmtDay(v?: string | null): string {
  if (!v) return "—";
  const s = String(v);
  if (/^\d{4}-\d{2}-\d{2}/.test(s)) return s.slice(0, 10);
  const d = new Date(s);
  return Number.isNaN(d.getTime()) ? s : `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}

function fmtDateTime(v?: string | null): string {
  const d = new Date(String(v ?? ""));
  return Number.isNaN(d.getTime()) ? "—" : d.toLocaleString("zh-CN", { hour12: false });
}

function daysLeft(v?: string | null): number {
  const t = new Date(String(v ?? "")).getTime();
  return Number.isNaN(t) ? 0 : Math.ceil((t - Date.now()) / 86400000);
}

function shortId(id?: string | null): string {
  return (id ?? "").slice(0, 8) || "—";
}

function num(v: unknown): number | null {
  return typeof v === "number" && Number.isFinite(v) ? v : null;
}

function arr<T>(v: unknown): T[] {
  return Array.isArray(v) ? (v as T[]) : [];
}

function avg(values: number[]): number | null {
  if (values.length === 0) return null;
  return values.reduce((a, b) => a + b, 0) / values.length;
}

function round1(v: number | null): string {
  return v === null ? "—" : String(Math.round(v * 10) / 10);
}

function mode(values: number[]): number | null {
  if (values.length === 0) return null;
  const counts = new Map<number, number>();
  for (const v of values) counts.set(v, (counts.get(v) ?? 0) + 1);
  let best: number | null = null;
  let bestCount = 0;
  counts.forEach((c, v) => {
    if (c > bestCount) {
      best = v;
      bestCount = c;
    }
  });
  return best;
}

async function copyText(text: string, onDone: () => void): Promise<void> {
  try {
    await navigator.clipboard.writeText(text);
    onDone();
  } catch {
    window.prompt("复制失败，请手动复制以下内容：", text);
  }
}

/* ---------- P1-11 ②：检验趋势 ---------- */

type LabPoint = {
  date: string;
  value: number;
  unit?: string | null;
  refMin?: number | null;
  refMax?: number | null;
  flag?: "high" | "low" | null;
};

function Spark({ values }: { values: number[] }) {
  if (values.length < 2) return <span className="muted">单点</span>;
  const min = Math.min(...values);
  const max = Math.max(...values);
  const span = max - min || 1;
  const pts = values
    .map((v, i) => `${((i / (values.length - 1)) * 44).toFixed(1)},${(16 - ((v - min) / span) * 14 - 1).toFixed(1)}`)
    .join(" ");
  return (
    <svg width="44" height="16" role="img" aria-label="趋势">
      <polyline points={pts} fill="none" stroke="#2563eb" strokeWidth="1.5" />
    </svg>
  );
}

function LabSection({ labs }: { labs: LabRow[] }) {
  const groups = useMemo(() => {
    const map = new Map<string, LabPoint[]>();
    for (const lab of labs) {
      for (const it of arr<LabItem>(lab.items)) {
        const v = num(it.value);
        if (v === null || !it.nameNorm) continue;
        const list = map.get(it.nameNorm) ?? [];
        list.push({
          date: lab.date,
          value: v,
          unit: it.unit,
          refMin: it.refMin,
          refMax: it.refMax,
          flag: it.flag,
        });
        map.set(it.nameNorm, list);
      }
    }
    return Array.from(map.entries())
      .map(([name, points]) => {
        const sorted = [...points].sort((a, b) => (a.date < b.date ? 1 : a.date > b.date ? -1 : 0));
        const coreIdx = CORE_LAB_KEYS.findIndex((k) => name.toLowerCase().includes(k));
        return { name, points: sorted, coreIdx };
      })
      .sort((a, b) => {
        const aCore = a.coreIdx >= 0;
        const bCore = b.coreIdx >= 0;
        if (aCore && bCore && a.coreIdx !== b.coreIdx) return a.coreIdx - b.coreIdx;
        if (aCore !== bCore) return aCore ? -1 : 1;
        const ad = a.points[0]?.date ?? "";
        const bd = b.points[0]?.date ?? "";
        return ad < bd ? 1 : ad > bd ? -1 : 0;
      });
  }, [labs]);

  if (groups.length === 0) {
    return <p className="muted">暂无检验数据（需患者授权「检验」范围）。</p>;
  }
  return (
    <table className="tbl">
      <thead>
        <tr>
          <th>项目</th>
          <th>最新</th>
          <th>参考</th>
          <th>趋势（近 5 次）</th>
          <th>末次</th>
        </tr>
      </thead>
      <tbody>
        {groups.map((g) => {
          const latest = g.points[0];
          const hasRef = latest.refMin !== null && latest.refMin !== undefined;
          const hasRefMax = latest.refMax !== null && latest.refMax !== undefined;
          const ref = hasRef || hasRefMax ? `${latest.refMin ?? "?"} - ${latest.refMax ?? "?"}` : "—";
          const flagText = latest.flag === "high" ? " ↑" : latest.flag === "low" ? " ↓" : "";
          return (
            <tr key={g.name}>
              <td>{g.name}</td>
              <td style={{ color: latest.flag ? "#b91c1c" : undefined }}>
                {latest.value}
                {latest.unit ? ` ${latest.unit}` : ""}
                {flagText}
              </td>
              <td className="muted">{ref}</td>
              <td>
                <Spark values={g.points.slice(0, 5).map((p) => p.value).reverse()} />
              </td>
              <td className="muted">{fmtDay(latest.date)}</td>
            </tr>
          );
        })}
      </tbody>
    </table>
  );
}

/* ---------- P1-11 ③：近 30 天症状 ---------- */

function SymptomSection({ rows }: { rows: DiaryRow[] }) {
  const in30 = rows.filter((r) => {
    const t = new Date(fmtDay(r.date)).getTime();
    return Number.isFinite(t) && Date.now() - t <= 30 * 86400000;
  });
  const list = in30.length > 0 ? in30 : rows;
  const pain = list.map((r) => num(r.painLevel)).filter((v): v is number => v !== null);
  const dia = list.map((r) => num(r.diarrheaCount)).filter((v): v is number => v !== null);
  const bowel = list.map((r) => num(r.bowelCount)).filter((v): v is number => v !== null);
  const stool = list.map((r) => num(r.stoolType)).filter((v): v is number => v !== null);
  const bloodyDays = list.filter(
    (r) => r.bloodyStool === "trace" || r.bloodyStool === "obvious",
  ).length;
  const feeling = new Map<string, number>();
  for (const r of list) {
    if (r.overallFeeling) feeling.set(r.overallFeeling, (feeling.get(r.overallFeeling) ?? 0) + 1);
  }
  const feelingText = Array.from(feeling.entries())
    .map(([k, c]) => `${k === "better" ? "好转" : k === "worse" ? "加重" : "持平"} ${c}`)
    .join(" / ");
  const recent = list.slice(0, 7);

  return (
    <>
      <div className="kpis">
        <div className="kpi"><b>{list.length}</b><span>打卡天数</span></div>
        <div className="kpi"><b>{round1(avg(dia))}</b><span>日均腹泻次数</span></div>
        <div className="kpi"><b>{bloodyDays}</b><span>便血天数</span></div>
        <div className="kpi"><b>{round1(avg(pain))}</b><span>腹痛均值</span></div>
        <div className="kpi"><b>{mode(stool) ?? "—"}</b><span>Bristol 众数</span></div>
      </div>
      <p className="muted">
        排便次数均值 {round1(avg(bowel))} · 总体感受 {feelingText || "—"}
      </p>
      {recent.length > 0 && (
        <table className="tbl">
          <thead>
            <tr>
              <th>日期</th>
              <th>腹痛</th>
              <th>腹泻</th>
              <th>排便</th>
              <th>Bristol</th>
              <th>便血</th>
              <th>感受</th>
            </tr>
          </thead>
          <tbody>
            {recent.map((r) => (
              <tr key={r.id}>
                <td>{fmtDay(r.date)}</td>
                <td>{r.painLevel ?? "—"}</td>
                <td>{r.diarrheaCount ?? "—"}</td>
                <td>{r.bowelCount ?? "—"}</td>
                <td>{r.stoolType ?? "—"}</td>
                <td>{r.bloodyStool ?? "—"}</td>
                <td>{r.overallFeeling ?? "—"}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </>
  );
}

/* ---------- P1-11 ④⑤：用药与注射 ---------- */

function MedSection({ rows }: { rows: MedRow[] }) {
  if (rows.length === 0) return <p className="muted">暂无用药记录（需患者授权「摘要」范围）。</p>;
  return (
    <table className="tbl">
      <thead>
        <tr>
          <th>药品</th>
          <th>剂量</th>
          <th>频次</th>
          <th>途径</th>
          <th>起始</th>
          <th>状态</th>
        </tr>
      </thead>
      <tbody>
        {rows.map((m) => (
          <tr key={m.id} style={{ background: m.status === "active" ? "#f0fdf4" : undefined }}>
            <td>
              {m.drugName}
              {m.brandName ? <span className="muted">（{m.brandName}）</span> : null}
            </td>
            <td>{m.dosage}</td>
            <td>{m.frequency}</td>
            <td>{ROUTE_LABEL[m.route] ?? m.route}</td>
            <td>{fmtDay(m.startDate)}</td>
            <td>
              {m.status === "active" ? "进行中" : m.status === "paused" ? "已暂停" : "已停用"}
              {m.reason ? <span className="muted"> · {m.reason}</span> : null}
            </td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}

function InjectionSection({ rows }: { rows: InjectionRow[] }) {
  if (rows.length === 0) return <p className="muted">近 21 天无待执行注射计划。</p>;
  return (
    <table className="tbl">
      <thead>
        <tr>
          <th>药品</th>
          <th>计划日期</th>
          <th>剂量</th>
          <th>途径</th>
          <th>周次</th>
          <th>阶段</th>
          <th>偏差</th>
        </tr>
      </thead>
      <tbody>
        {rows.map((i) => {
          const dev = num(i.deviationDays);
          return (
            <tr key={i.id} style={{ background: dev !== null && dev > 0 ? "#fefce8" : undefined }}>
              <td>{i.drug}</td>
              <td>{fmtDay(i.nextAppointment ?? i.plannedDate)}</td>
              <td>{i.dose}</td>
              <td>{ROUTE_LABEL[i.route] ?? i.route}</td>
              <td>{i.weekNumber}</td>
              <td>{i.phase === "induction" ? "诱导期" : "维持期"}</td>
              <td>
                {dev === null ? "—" : `${dev > 0 ? "+" : ""}${dev} 天`}
                {i.deviationReason ? <span className="muted"> · {i.deviationReason}</span> : null}
              </td>
            </tr>
          );
        })}
      </tbody>
    </table>
  );
}

/* ---------- P1-11 ⑥：待问清单（3 条自动派生规则） ---------- */

function deriveQuestions(d: DetailPayload): string[] {
  const q: string[] = [];
  const now = Date.now();
  const bloody = arr<DiaryRow>(d.symptoms).filter((r) => {
    const t = new Date(fmtDay(r.date)).getTime();
    const recent = Number.isFinite(t) && now - t <= 7 * 86400000;
    return recent && (r.bloodyStool === "trace" || r.bloodyStool === "obvious");
  });
  if (bloody.length > 0) {
    q.push(`近 7 日有 ${bloody.length} 天便血，是否复查粪便钙卫蛋白？`);
  }
  const abnormal = new Set<string>();
  for (const lab of arr<LabRow>(d.labs)) {
    for (const it of arr<LabItem>(lab.items)) {
      if (it.flag === "high" || it.flag === "low") abnormal.add(it.nameNorm);
    }
  }
  if (abnormal.size > 0) {
    q.push(`${Array.from(abnormal).slice(0, 5).join("、")} 异常，是否需要调整用药？`);
  }
  const delayed = arr<InjectionRow>(d.injections).filter((i) => {
    const dev = num(i.deviationDays);
    return dev !== null && dev > 0;
  });
  if (delayed.length > 0) {
    q.push(`有 ${delayed.length} 次注射延后，是否顺延后续计划？`);
  }
  return q;
}

/* ---------- P1-12：审计卡片 ---------- */

function AuditCard({ token }: { token: string }) {
  const [rows, setRows] = useState<AuditRow[] | null>(null);
  const [err, setErr] = useState("");
  const load = useCallback(async () => {
    try {
      const r = await api<AuditRow[]>("/doctor-data/audits", { token });
      setRows(r);
      setErr("");
    } catch (e) {
      setRows(null);
      setErr(String(e));
    }
  }, [token]);

  useEffect(() => {
    void load();
  }, [load]);

  const notReady = /(^|\s)404(\s|$)/.test(err);

  return (
    <div className="card">
      <div className="row" style={{ justifyContent: "space-between" }}>
        <h2 style={{ margin: 0 }}>审计日志（最近 100 条）</h2>
        <button type="button" className="ghost no-print" onClick={() => void load()}>
          刷新
        </button>
      </div>
      <p className="muted">
        记录你查看患者授权数据与写入建议的时间，患者侧可见。仅本人记录。
      </p>
      {err && !notReady && <div className="card" style={{ background: "#fef3c7" }}>{err}</div>}
      {notReady && (
        <p className="muted">审计查询接口未就绪（GET /doctor-data/audits 返回 404），待服务端部署后自动显示。</p>
      )}
      {!err && rows === null && <p className="muted">加载中…</p>}
      {rows !== null && rows.length === 0 && <p className="muted">暂无审计记录。</p>}
      {rows !== null && rows.length > 0 && (
        <table className="tbl">
          <thead>
            <tr>
              <th>时间</th>
              <th>患者</th>
              <th>动作</th>
              <th>对象</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.id}>
                <td>{fmtDateTime(r.createdAt)}</td>
                <td>{shortId(r.patientId)}</td>
                <td>{ACTION_LABEL[r.action] ?? r.action}</td>
                <td className="muted">{shortId(r.resourceId)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </div>
  );
}

/** P1-11：复制/打印用的纯文本摘要（优先服务端 summaryText）。 */
function buildSummary(d: DetailPayload, pending: string): string {
  const parts: string[] = [];
  if (typeof d.summaryText === "string" && d.summaryText.trim()) {
    parts.push(d.summaryText.trim());
  } else {
    parts.push(`患者 ${shortId(d.patient?.id)} 授权数据（无服务端摘要）`);
  }
  if (pending.trim()) {
    parts.push("", "待问清单：", pending.trim());
  }
  const notes = arr<NoteRow>(d.notes);
  if (notes.length > 0) {
    parts.push("", "历史建议：");
    for (const n of notes) parts.push(`- ${fmtDay(n.createdAt)} ${n.content}`);
  }
  return parts.join(NL);
}

/** T6.2 M1–M2：医生端壳（登录/注册 · 授权码 · 患者详情 · 审计）。 */
export default function App() {
  const [token, setToken] = useState<string | null>(() => localStorage.getItem("doctor_token"));
  const [me, setMe] = useState<Me | null>(null);
  const [msg, setMsg] = useState("");
  const [scope, setScope] = useState<string[]>(["labs", "symptoms"]);
  const [patients, setPatients] = useState<PatientRow[]>([]);
  const [detail, setDetail] = useState<DetailPayload | null>(null);
  const [noteText, setNoteText] = useState("");
  const [pendingText, setPendingText] = useState("");
  const [qr, setQr] = useState<{ code: string; qrPayload: string; expiresAt: string } | null>(null);
  const [qrImg, setQrImg] = useState("");
  const [qrErr, setQrErr] = useState("");
  const [patientQuery, setPatientQuery] = useState("");
  const [form, setForm] = useState({
    name: "",
    email: "",
    password: "",
    hospital: "",
    licenseNo: "",
  });
  const [loginForm, setLoginForm] = useState({ email: "", password: "" });

  const loadMe = useCallback(async (t: string) => {
    try {
      const m = await api<Me>(`/doctor/me`, { token: t });
      setMe(m);
      setMsg("");
    } catch (e) {
      setMsg(String(e));
    }
  }, []);

  useEffect(() => {
    if (token) void loadMe(token);
  }, [token, loadMe]);

  const register = async () => {
    try {
      await api(`/doctor/register`, { method: "POST", body: JSON.stringify(form) });
      setMsg("已注册，待人工审核执业信息（pending）");
    } catch (e) {
      setMsg(String(e));
    }
  };

  const login = async () => {
    try {
      const r = await api<{ accessToken: string; doctor: Me }>(`/doctor/login`, {
        method: "POST",
        body: JSON.stringify(loginForm),
      });
      localStorage.setItem("doctor_token", r.accessToken);
      setToken(r.accessToken);
      setMe(r.doctor);
    } catch (e) {
      setMsg(String(e));
    }
  };

  const loadPatients = async () => {
    if (!token) return;
    try {
      const r = await api<PatientRow[]>(`/doctor-data/patients`, { token });
      setPatients(r);
      setMsg("");
    } catch (e) {
      setMsg(String(e));
    }
  };

  const openDetail = async (grantId: string) => {
    if (!token) return;
    try {
      const d = await api<DetailPayload>(`/doctor-data/grants/${grantId}`, { token });
      setDetail(d);
      setNoteText("");
      const key = `${PENDING_KEY_PREFIX}${grantId}`;
      const stored = localStorage.getItem(key);
      setPendingText(stored ?? deriveQuestions(d).join(NL));
    } catch (e) {
      setMsg(String(e));
    }
  };

  const addNote = async (grantId: string) => {
    if (!token || !noteText.trim()) return;
    try {
      await api(`/doctor-data/grants/${grantId}/notes`, {
        method: "POST",
        token,
        body: JSON.stringify({ content: noteText }),
      });
      setNoteText("");
      setMsg("已写入医学建议（患者可见）");
      await openDetail(grantId);
    } catch (e) {
      setMsg(String(e));
    }
  };

  const savePending = (grantId: string, text: string) => {
    setPendingText(text);
    localStorage.setItem(`${PENDING_KEY_PREFIX}${grantId}`, text);
  };

  const createCode = async () => {
    if (!token) return;
    try {
      const r = await api<{ code: string; qrPayload: string; expiresAt: string }>(
        `/doctor-grants/code`,
        { method: "POST", token, body: JSON.stringify({ scope, ttlHours: 24 }) },
      );
      setQr(r);
      setQrImg("");
      setQrErr("");
      try {
        const url = await QRCode.toDataURL(r.qrPayload, {
          width: 240,
          margin: 1,
          errorCorrectionLevel: "M",
        });
        setQrImg(url);
      } catch (e) {
        setQrErr(`二维码图片生成失败：${String(e)}（可复制下方代码手工扫码/手输）`);
      }
      setMsg("已生成授权码，请患者扫码确认");
    } catch (e) {
      setMsg(String(e));
    }
  };

  const toggleScope = (s: string) => {
    setScope((prev) => (prev.includes(s) ? prev.filter((x) => x !== s) : [...prev, s]));
  };

  const visiblePatients = useMemo(() => {
    const q = patientQuery.trim().toLowerCase();
    return [...patients]
      .filter((p) =>
        !q ||
        p.patientId.toLowerCase().includes(q) ||
        p.scope.join("/").toLowerCase().includes(q),
      )
      .sort((a, b) => (a.expiresAt < b.expiresAt ? -1 : a.expiresAt > b.expiresAt ? 1 : 0));
  }, [patients, patientQuery]);

  const qrExpired = qr ? daysLeft(qr.expiresAt) <= 0 : false;

  return (
    <div className="shell">
      <h1>IBDers 医生端</h1>
      <p className="muted">
        仅查看患者主动授权的数据；授权可收回、可过期。执业核验一期为人工审核。
      </p>
      {msg && (
        <div className="card" style={{ background: "#fef3c7" }}>
          {msg}
        </div>
      )}

      {!token && (
        <>
          <div className="card">
            <h2>医生注册</h2>
            <input placeholder="姓名" value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} />
            <input placeholder="邮箱" value={form.email} onChange={(e) => setForm({ ...form, email: e.target.value })} />
            <input type="password" placeholder="密码（≥8）" value={form.password} onChange={(e) => setForm({ ...form, password: e.target.value })} />
            <input placeholder="医院（可选）" value={form.hospital} onChange={(e) => setForm({ ...form, hospital: e.target.value })} />
            <input placeholder="执业证号（可选）" value={form.licenseNo} onChange={(e) => setForm({ ...form, licenseNo: e.target.value })} />
            <button type="button" onClick={() => void register()}>注册</button>
          </div>
          <div className="card">
            <h2>登录</h2>
            <input placeholder="邮箱" value={loginForm.email} onChange={(e) => setLoginForm({ ...loginForm, email: e.target.value })} />
            <input type="password" placeholder="密码" value={loginForm.password} onChange={(e) => setLoginForm({ ...loginForm, password: e.target.value })} />
            <button type="button" onClick={() => void login()}>登录</button>
          </div>
        </>
      )}

      {token && me && (
        <div className="card">
          <h2>
            {me.name} · {me.hospital ?? "未填医院"}
          </h2>
          <p className="muted">审核状态：{me.reviewStatus}</p>
          <div className="row">
            <button
              type="button"
              className="ghost"
              onClick={() => {
                localStorage.removeItem("doctor_token");
                setToken(null);
                setMe(null);
                setQr(null);
                setQrImg("");
              }}
            >
              退出
            </button>
          </div>
        </div>
      )}

      {token && me?.reviewStatus === "approved" && (
        <div className="card">
          <h2>生成患者授权码（M2）</h2>
          <p className="muted">勾选可查看范围（最小披露）。二维码内容见下方。</p>
          <div className="row">
            {["labs", "symptoms", "alerts", "summary"].map((s) => (
              <label key={s} style={{ marginRight: 8 }}>
                <input type="checkbox" checked={scope.includes(s)} onChange={() => toggleScope(s)} />{" "}
                {s}
              </label>
            ))}
          </div>
          <button type="button" onClick={() => void createCode()}>
            生成授权码
          </button>

          {qr && (
            <div className="qr-card" style={{ opacity: qrExpired ? 0.55 : 1 }}>
              {qrImg ? (
                <img className="qr-img" src={qrImg} width={240} height={240} alt="患者授权二维码" />
              ) : (
                <p className="muted">二维码图片未生成，请用下方 32 位代码手工输入。</p>
              )}
              {qrErr && <p className="muted">{qrErr}</p>}
              <div className="row">
                <b>授权码：</b>
                <code className="qr-code">{qr.code}</code>
                <button
                  type="button"
                  className="ghost no-print"
                  onClick={() => void copyText(qr.code, () => setMsg("授权码已复制"))}
                >
                  复制代码
                </button>
              </div>
              <p className="muted">
                过期时间 {fmtDateTime(qr.expiresAt)}（剩 {daysLeft(qr.expiresAt)} 小时）
                {qrExpired ? " · 已过期，请重新生成" : ""}
              </p>
              {qrImg && (
                <a className="no-print" href={qrImg} download={`ibders-grant-${qr.code}.png`}>
                  下载二维码 PNG
                </a>
              )}
              <p className="muted">
                请当面出示或私下发送；勿截图发到群聊。患者也可在 App 内手输下方 32 位代码。
              </p>
            </div>
          )}
        </div>
      )}

      <div className="card">
        <h2>授权患者列表（M3）</h2>
        <div className="row no-print">
          <button type="button" onClick={() => void loadPatients()}>刷新列表</button>
          <input
            className="search"
            placeholder="搜索患者 ID / 授权范围"
            value={patientQuery}
            onChange={(e) => setPatientQuery(e.target.value)}
          />
        </div>
        <ul>
          {visiblePatients.map((p) => {
            const left = daysLeft(p.expiresAt);
            return (
              <li key={p.grantId}>
                <button type="button" className="ghost" onClick={() => void openDetail(p.grantId)}>
                  {p.patientId.slice(0, 8)} · {p.scope.join("/")}
                </button>
                <span className="muted" style={{ marginLeft: 8, color: left <= 3 ? "#b91c1c" : undefined }}>
                  剩 {left} 天
                </span>
              </li>
            );
          })}
          {visiblePatients.length === 0 && <li className="muted">暂无已确认授权</li>}
        </ul>
      </div>

      {detail && (
        <div className="card">
          <div className="row" style={{ justifyContent: "space-between" }}>
            <h2 style={{ margin: 0 }}>患者详情</h2>
            <div className="row no-print">
              <button
                type="button"
                className="ghost"
                onClick={() => void copyText(buildSummary(detail, pendingText), () => setMsg("摘要已复制"))}
              >
                复制摘要
              </button>
              <button type="button" onClick={() => window.print()}>打印</button>
              <button type="button" className="ghost" onClick={() => setDetail(null)}>关闭</button>
            </div>
          </div>

          <p className="muted">
            患者 {shortId(detail.patient?.id)}
            <button
              type="button"
              className="ghost no-print"
              style={{ marginLeft: 8, padding: "2px 8px" }}
              onClick={() => void copyText(String(detail.patient?.id ?? ""), () => setMsg("完整患者 ID 已复制"))}
            >
              复制完整 ID
            </button>
            {" · "}
            {IBD_LABEL[String(detail.ibdType ?? detail.patient?.ibdType ?? "")] ?? "诊断未披露"}
            {" · 授权到期 "}{fmtDay(detail.expiresAt)}
            <span style={{ color: daysLeft(detail.expiresAt) <= 3 ? "#b91c1c" : undefined }}>
              （剩 {daysLeft(detail.expiresAt)} 天）
            </span>
          </p>
          <div className="chips">
            {arr<string>(detail.scope).map((s) => (
              <span className="chip" key={s}>{s}</span>
            ))}
            {detail.alerts?.note && <span className="chip warn">{detail.alerts.note}</span>}
          </div>
          <p className="muted">本次查看已记录审计（患者可见）。</p>

          <h3>① 检验趋势</h3>
          <LabSection labs={arr<LabRow>(detail.labs)} />

          <h3>② 近 30 天症状</h3>
          <SymptomSection rows={arr<DiaryRow>(detail.symptoms)} />

          <h3>③ 用药</h3>
          <MedSection rows={arr<MedRow>(detail.medications)} />

          <h3>④ 注射计划</h3>
          <InjectionSection rows={arr<InjectionRow>(detail.injections)} />

          <h3>⑤ 待问清单</h3>
          <p className="muted">按规则自动派生，可编辑；只存本机，随摘要一起复制。</p>
          <textarea
            className="pending"
            value={pendingText}
            onChange={(e) => savePending(detail.grantId, e.target.value)}
          />

          <h3>⑥ 历史建议</h3>
          {arr<NoteRow>(detail.notes).length === 0 && <p className="muted">暂无历史建议。</p>}
          {arr<NoteRow>(detail.notes).length > 0 && (
            <ul>
              {arr<NoteRow>(detail.notes).map((n) => (
                <li key={n.id}>
                  <span className="muted">{fmtDay(n.createdAt)} </span>
                  {n.content}
                </li>
              ))}
            </ul>
          )}
          <div className="no-print">
            <input placeholder="医学建议（如：建议下次复查钙卫蛋白）" value={noteText} onChange={(e) => setNoteText(e.target.value)} />
            <button type="button" onClick={() => void addNote(String(detail.grantId))}>
              保存建议
            </button>
          </div>
        </div>
      )}

      {token && <AuditCard token={token} />}
    </div>
  );
}
