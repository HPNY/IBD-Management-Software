import { useRef, useState } from "react";
import {
  createClient,
  createSessionProof,
  type IbdApiClient,
  type LabItemDto,
} from "@ibd/api-client";
import { toLabItems } from "../lib/parse-items";
import { appendLab } from "../lib/lab-local";
import { getWebPopSigner } from "../lib/web-pop";

interface FileTask {
  file: File;
  name: string;
  status: "pending" | "uploading" | "parsing" | "done" | "failed";
  jobId?: string;
  items?: LabItemDto[];
  error?: string;
}

/** 批量 PDF 解析：presign → PUT → enqueue → 轮询 → confirm（用完即删） */
function randomHex(): string {
  const a = new Uint8Array(16);
  crypto.getRandomValues(a);
  return Array.from(a, (b) => b.toString(16).padStart(2, "0")).join("");
}

/** 决策 #4：服务端没返回 labResultId 时本地兜底，保证「解析成功 → 本机趋势有数据」 */
function localLabId(): string {
  try {
    return `local-${crypto.randomUUID()}`;
  } catch {
    console.warn("[IBDers] crypto.randomUUID 不可用，回退到时间戳 id");
    return `local-${Date.now()}-${randomHex()}`;
  }
}

/** S5-1b：建立带 PoP signer 的解析会话 client（导出仅为让自测直接验证真实接入路径）。 */
export async function makeParseBatchClient(): Promise<IbdApiClient> {
  const uid =
    localStorage.getItem("ibd_web_uid") ??
    (() => {
      const u = `web-${randomHex()}`;
      localStorage.setItem("ibd_web_uid", u);
      return u;
    })();
  const api = createClient({
    baseUrl: import.meta.env.VITE_IBD_API_BASE ?? "",
    appUserId: uid,
  });
  // S5-1b：按该 uid 单独取/生成 PoP 密钥；会话三元组用新随机 nonce，
  // client 注入同一 signer 后，带 token 的请求由 api-client 自动加 X-PoP。
  // getWebPopSigner 持久化失败时 fail-closed：此处直接抛出，不设置 signer、不调用 parseSession。
  const signer = await getWebPopSigner(uid);
  api.setPopSigner(signer);
  const pop = await createSessionProof(signer, uid);
  const session = await api.parseSession(pop);
  api.setToken(session.accessToken);
  return api;
}

export default function ParseBatch() {
  const [tasks, setTasks] = useState<FileTask[]>([]);
  const [hospital, setHospital] = useState("");
  const [reportType, setReportType] = useState("血常规");
  // P0-2：本机趋势按「检验日期」归档，默认今天，可手工改成报告上的日期
  const [labDate, setLabDate] = useState(() => new Date().toISOString().slice(0, 10));
  const [msg, setMsg] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const fileInput = useRef<HTMLInputElement>(null);

  const patch = (name: string, p: Partial<FileTask>) =>
    setTasks((prev) => prev.map((t) => (t.name === name ? { ...t, ...p } : t)));

  const onPick = (files: FileList | null) => {
    if (!files?.length) return;
    const next: FileTask[] = Array.from(files).map((f) => ({
      file: f,
      name: f.name,
      status: "pending",
    }));
    setTasks((prev) => [...prev, ...next]);
  };

  const runBatch = async () => {
    setBusy(true);
    setMsg(null);
    let savedCount = 0;
    let api: IbdApiClient;
    try {
      api = await makeParseBatchClient();
    } catch (e) {
      setMsg(`解析会话失败（需先启动 API）：${e}`);
      setBusy(false);
      return;
    }

    for (const t of tasks) {
      if (t.status !== "pending") continue;
      patch(t.name, { status: "uploading", error: undefined });
      try {
        const bytes = new Uint8Array(await t.file.arrayBuffer());
        const presign = await api.presign({
          filename: t.name,
          contentType: t.file.type || "application/pdf",
        });
        await api.uploadBytes(presign, bytes);
        patch(t.name, { status: "parsing" });
        const job = await api.enqueueParse({
          objectKey: presign.objectKey,
          hospitalHint: hospital || undefined,
          reportType: reportType || undefined,
        });
        patch(t.name, { jobId: job.id });
        const done = await api.waitParseJob(job.id);
        if (done.status === "failed") {
          patch(t.name, { status: "failed", error: done.error ?? "解析失败" });
          continue;
        }
        const rawItems = (done.items as unknown[] | null) ?? [];
        const items = toLabItems(rawItems);
        const skipped = rawItems.length - items.length;
        if (items.length === 0) {
          // 没有可写回的数值项：保留云端原件，明确失败，不伪装成功
          patch(t.name, {
            status: "failed",
            error: skipped > 0 ? `无可写回数值项（${skipped} 项定性/无效）` : "未解析出检验项",
          });
          continue;
        }
        try {
          const res: { labResultId?: string } = await api.confirmParse(job.id, {
            items,
            date: labDate || undefined,
            deleteSource: true,
          });
          // 决策 #4：服务端未返回 id 时本地兜底，并留 warn 证据
          if (!res.labResultId) {
            console.warn(
              "[IBDers] confirmParse 未返回 labResultId，使用本地兜底 id 写本机趋势",
              job.id,
            );
          }
          const labResultId = res.labResultId ?? localLabId();
          // P0-2：解析成功后写回本机，趋势图才有数据（云端写回是既有行为，不新增上传）
          const saved = appendLab({
            id: labResultId,
            date: labDate,
            items,
            source: "parse",
          });
          if (saved.ok) {
            savedCount += 1;
            patch(t.name, {
              status: "done",
              items,
              error: skipped > 0 ? `${skipped} 项定性结果未写回` : undefined,
            });
          } else {
            // 决策 #7：本机写入失败不阻断「完成」，只行内提示
            patch(t.name, {
              status: "done",
              items,
              error:
                `已写回云端，但本机趋势保存失败：${saved.reason}` +
                `（趋势图可能看不到，可到「数据导出」重新导入）`,
            });
          }
        } catch (e) {
          // C3：confirm 失败不得删原件，也不得标记 done
          patch(t.name, { status: "failed", error: `写回失败：${String(e)}` });
        }
      } catch (e) {
        patch(t.name, { status: "failed", error: String(e) });
      }
    }
    setMsg(`批量解析完成 · 云端原件默认用完即删 · 本机趋势已更新 ${savedCount} 份`);
    setBusy(false);
  };

  return (
    <div>
      <h1>批量 PDF 解析</h1>
      <p className="hint">多文件上传 → 逐份解析 → 确认写回。默认「用完即删」云端原件。</p>
      <div className="card">
        <div className="row">
          <label>
            医院{" "}
            <input
              value={hospital}
              onChange={(e) => setHospital(e.target.value)}
              placeholder="如 三甲医院A"
            />
          </label>
          <label>
            检验日期{" "}
            <input type="date" value={labDate} onChange={(e) => setLabDate(e.target.value)} />
          </label>
          <label>
            报告类型{" "}
            <select value={reportType} onChange={(e) => setReportType(e.target.value)}>
              <option>血常规</option>
              <option>生化</option>
              <option>炎症指标</option>
            </select>
          </label>
          <input
            ref={fileInput}
            type="file"
            multiple
            accept=".pdf,.png,.jpg,.txt"
            onChange={(e) => onPick(e.target.files)}
          />
          <button
            disabled={busy || tasks.length === 0}
            onClick={() => {
              // runBatch 内部逐份 try/catch；这里兜住逃逸异常，避免按钮永久停在「处理中」。
              runBatch().catch((e: unknown) => {
                setBusy(false);
                setMsg(`批量解析中断：${String(e)}`);
              });
            }}
          >
            {busy ? "处理中…" : "开始批量解析"}
          </button>
        </div>
        <p className="hint">每份文件单独确认写回；写回失败会保留云端原件，不会标记成功。</p>
        {msg && <div className="msg">{msg}</div>}
      </div>
      <div className="card">
        <table>
          <thead>
            <tr>
              <th>文件</th>
              <th>状态</th>
              <th>结果</th>
            </tr>
          </thead>
          <tbody>
            {tasks.map((t) => (
              <tr key={t.name}>
                <td>{t.name}</td>
                <td>{t.status}</td>
                <td>
                  {t.items?.length
                    ? `${t.items.length} 项 · ${t.items
                        .slice(0, 3)
                        .map((i) => i.nameNorm)
                        .join("、")}${t.error ? ` · ${t.error}` : ""}`
                    : (t.error ?? (t.status === "done" ? "已解析并写回" : "—"))}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
