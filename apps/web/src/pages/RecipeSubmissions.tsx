/**
 * M-28 社区投稿审核。
 *
 * 契约：docs/recipe-library/M28-内容服务端与Web维护-v1.md §4.2
 *   GET  /recipe-content/submissions?status=&page=  → {total,page,pageSize,items}
 *   POST /recipe-content/submissions/:id/review     → {action,note?,publish?}
 *
 * approve：落为一条内容行（默认 draft）；publish=true 时直接落 published 并立刻打一个新版本。
 * reject ：必须填理由（note）。已审核过的投稿再次审核会被服务端拒绝（幂等保护）。
 */
import { useCallback, useEffect, useState } from "react";
import type { IbdApiClient } from "@ibd/api-client";
import {
  RECIPE_SUBMISSION_STATUSES,
  RECIPE_SUBMISSION_STATUS_LABELS,
  type RecipeContentReviewResult,
  type RecipeLabel,
  type RecipeLabelCategory,
  type RecipeLabelDictionary,
  type RecipeNutrientDictItem,
  type RecipeSubmission,
} from "@ibd/domain-types";
import RecipeAdminGate from "../components/RecipeAdminGate";
import RecipePayloadForm from "../components/RecipePayloadForm";
import { errorText } from "../lib/recipe-content-auth";
import {
  toRecipeContentReviewResult,
  toRecipeLabelDictionary,
  toRecipeNutrientDict,
  toRecipeSubmissionsPage,
} from "../lib/recipe-content";

const PAGE_SIZE = 20;

export default function RecipeSubmissions() {
  return (
    <RecipeAdminGate
      title="投稿审核"
      hint="审核社区投稿的食谱：通过后落为内容行（可选同时发布新版本，让 App 下次启动同步到）；驳回必须填写理由。"
    >
      {(client) => <RecipeSubmissionsBody client={client} />}
    </RecipeAdminGate>
  );
}

function RecipeSubmissionsBody({ client }: { client: IbdApiClient }) {
  const [status, setStatus] = useState<string>("pending");
  const [page, setPage] = useState(1);
  const [rows, setRows] = useState<RecipeSubmission[]>([]);
  const [total, setTotal] = useState(0);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [msg, setMsg] = useState<string | null>(null);

  const [selected, setSelected] = useState<RecipeSubmission | null>(null);
  const [note, setNote] = useState("");
  const [publish, setPublish] = useState(false);
  const [busy, setBusy] = useState(false);

  const [labels, setLabels] = useState<RecipeLabel[]>([]);
  const [categories, setCategories] = useState<RecipeLabelCategory[]>([]);
  const [nutrientDict, setNutrientDict] = useState<RecipeNutrientDictItem[]>([]);

  const load = useCallback(
    async (next: { status: string; page: number }) => {
      setLoading(true);
      setError(null);
      try {
        const data = toRecipeSubmissionsPage(
          await client.recipeContentSubmissions({
            status: next.status || undefined,
            page: next.page,
            pageSize: PAGE_SIZE,
          }),
        );
        setRows(data.items);
        setTotal(data.total);
      } catch (e) {
        setError(`投稿列表加载失败：${errorText(e)}`);
        setRows([]);
        setTotal(0);
      } finally {
        setLoading(false);
      }
    },
    [client],
  );

  useEffect(() => {
    void load({ status, page });
  }, [status, page, load]);

  useEffect(() => {
    void (async () => {
      try {
        const [labelRaw, nutrientRaw] = await Promise.all([
          client.recipeContentLabels(),
          client.recipeContentNutrients(),
        ]);
        const dict: RecipeLabelDictionary = toRecipeLabelDictionary(labelRaw);
        setLabels(dict.labels);
        setCategories(dict.categories);
        setNutrientDict(toRecipeNutrientDict(nutrientRaw));
      } catch {
        // 字典只为把标签/营养显示成中文名；失败时审核页仍可用（显示原始 id）。
      }
    })();
  }, [client]);

  const open = (item: RecipeSubmission) => {
    setSelected(item);
    setNote(item.reviewNote ?? "");
    setPublish(false);
    setMsg(null);
  };

  const review = async (action: "approve" | "reject") => {
    if (!selected) return;
    if (action === "reject" && !note.trim()) {
      setError("驳回必须填写理由（会展示给投稿人）");
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const result: RecipeContentReviewResult = toRecipeContentReviewResult(
        await client.recipeContentReviewSubmission(selected.id, {
          action,
          ...(note.trim() ? { note: note.trim() } : {}),
          ...(action === "approve" ? { publish } : {}),
        }),
      );
      if (action === "reject") {
        setMsg(`已驳回投稿：${result.submission.payload.name_zh || selected.id}`);
      } else if (result.release) {
        setMsg(
          `已通过并发布新版本 ${result.release.version}（${result.release.recipeCount} 道食谱）`,
        );
      } else {
        setMsg(
          `已通过，落成内容行（草稿）：${result.recipe?.payload.name_zh ?? ""}，` +
            "可到「食谱内容管理」里编辑后再发布",
        );
      }
      setSelected(null);
      await load({ status, page });
    } catch (e) {
      setError(`审核失败：${errorText(e)}`);
    } finally {
      setBusy(false);
    }
  };

  const pageCount = Math.max(1, Math.ceil(total / PAGE_SIZE));

  return (
    <div>
      <div className="card">
        <div className="row">
          <label>
            状态{" "}
            <select
              value={status}
              onChange={(e) => {
                setPage(1);
                setStatus(e.target.value);
              }}
            >
              <option value="">全部</option>
              {RECIPE_SUBMISSION_STATUSES.map((s) => (
                <option key={s} value={s}>
                  {RECIPE_SUBMISSION_STATUS_LABELS[s]}
                </option>
              ))}
            </select>
          </label>
          <button
            type="button"
            className="ghost"
            onClick={() => void load({ status, page })}
            disabled={loading}
          >
            刷新
          </button>
        </div>
        {msg && <div className="msg">{msg}</div>}
        {error && <div className="msg err">{error}</div>}
      </div>

      {loading && <div className="msg">加载中…</div>}
      {!loading && total === 0 && <div className="msg">没有符合条件的投稿。</div>}

      {total > 0 && (
        <div className="card">
          <table>
            <thead>
              <tr>
                <th>投稿人</th>
                <th>食谱</th>
                <th>提交时间</th>
                <th>状态</th>
                <th>审核备注</th>
                <th>操作</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((item) => (
                <tr key={item.id}>
                  <td style={{ fontSize: 12 }}>{item.appUserId.slice(0, 8)}…</td>
                  <td>
                    {item.payload.name_zh || "(未命名)"}
                    {item.payload.name_en ? (
                      <span className="msg" style={{ marginLeft: 6 }}>
                        {item.payload.name_en}
                      </span>
                    ) : null}
                  </td>
                  <td>{item.createdAt ? item.createdAt.slice(0, 10) : "—"}</td>
                  <td>{RECIPE_SUBMISSION_STATUS_LABELS[item.status]}</td>
                  <td style={{ fontSize: 12 }}>{item.reviewNote ?? "—"}</td>
                  <td>
                    <button type="button" className="ghost" onClick={() => open(item)}>
                      查看 / 审核
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          <div className="row" style={{ marginTop: 12 }}>
            <button
              type="button"
              className="ghost"
              disabled={page <= 1 || loading}
              onClick={() => setPage((v) => Math.max(1, v - 1))}
            >
              上一页
            </button>
            <span className="msg">
              第 {page} / {pageCount} 页 · 共 {total} 条
            </span>
            <button
              type="button"
              className="ghost"
              disabled={page >= pageCount || loading}
              onClick={() => setPage((v) => v + 1)}
            >
              下一页
            </button>
          </div>
        </div>
      )}

      {selected && (
        <div className="card">
          <h2 style={{ fontSize: 16, margin: "0 0 8px" }}>
            投稿详情 · {selected.payload.name_zh || selected.id}
          </h2>
          <div className="msg" style={{ marginTop: 0 }}>
            投稿人 {selected.appUserId} · 提交于 {selected.createdAt ?? "—"} · 当前状态{" "}
            {RECIPE_SUBMISSION_STATUS_LABELS[selected.status]}
          </div>
          <RecipePayloadForm
            value={selected.payload}
            readOnly
            labels={labels}
            categories={categories}
            nutrientDict={nutrientDict}
          />

          <h2 style={{ fontSize: 15, margin: "16px 0 8px" }}>审核</h2>
          <label style={{ display: "block", marginBottom: 8 }}>
            <span style={{ display: "block", marginBottom: 4 }}>
              审核备注 / 驳回理由（驳回必填）
            </span>
            <textarea
              value={note}
              placeholder="例如：配料表缺少用量，请补充后重新提交"
              onChange={(e) => setNote(e.target.value)}
            />
          </label>
          <div className="row">
            <button
              type="button"
              onClick={() => void review("approve")}
              disabled={busy || selected.status !== "pending"}
            >
              通过
            </button>
            <label>
              <input
                type="checkbox"
                checked={publish}
                onChange={(e) => setPublish(e.target.checked)}
              />{" "}
              通过后同时发布新版本（App 下次启动即可同步）
            </label>
            <button
              type="button"
              className="ghost"
              onClick={() => void review("reject")}
              disabled={busy || selected.status !== "pending"}
            >
              驳回
            </button>
            <button type="button" className="ghost" onClick={() => setSelected(null)}>
              关闭
            </button>
          </div>
          {selected.status !== "pending" && (
            <div className="msg err">
              该投稿已审核过（{RECIPE_SUBMISSION_STATUS_LABELS[selected.status]}
              ），服务端会拒绝重复审核。
            </div>
          )}
        </div>
      )}
    </div>
  );
}
