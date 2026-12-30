/**
 * M-28 食谱内容管理（Web 后台）。
 *
 * 契约：docs/recipe-library/M28-内容服务端与Web维护-v1.md §4.2 管理端 API。
 * - 列表：分页 + status 筛选 + 关键词 q（服务端匹配 payload 的中/英文名）；
 * - 详情/编辑：编辑 payload 各字段（见 components/RecipePayloadForm.tsx）；
 * - 新增 / 删除：删除时若已被发布版本引用，服务端转为 archived（这里给出对应提示）；
 * - 导入 / 导出：导出当前工作集 JSON 下载；导入 JSON（mode=replace|merge）。
 *
 * 本页含两个 Tab：食谱内容 / 标签字典（标签字典见 pages/RecipeLabels.tsx）。
 */
import { useCallback, useEffect, useState } from "react";
import type { IbdApiClient } from "@ibd/api-client";
import {
  RECIPE_CONTENT_STATUSES,
  RECIPE_CONTENT_STATUS_LABELS,
  type RecipeContentItem,
  type RecipeContentPage,
  type RecipeContentStatus,
  type RecipeLabel,
  type RecipeLabelCategory,
  type RecipeLabelDictionary,
  type RecipeNutrientDictItem,
  type RecipePayload,
} from "@ibd/domain-types";
import RecipeAdminGate from "../components/RecipeAdminGate";
import RecipePayloadForm from "../components/RecipePayloadForm";
import { errorText } from "../lib/recipe-content-auth";
import {
  emptyRecipePayload,
  parseExportBundleText,
  toImportRequestBody,
  toRecipeContentDeleteResult,
  toRecipeContentImportResult,
  toRecipeContentItem,
  toRecipeContentPage,
  toRecipeLabelDictionary,
  toRecipeNutrientDict,
  validateRecipePayload,
} from "../lib/recipe-content";
import RecipeLabels from "./RecipeLabels";

const PAGE_SIZE = 20;

type TabKey = "recipes" | "labels";

interface EditingState {
  /** null = 新增（content_id 由服务端分配）。 */
  id: string | null;
  payload: RecipePayload;
}

function downloadJson(filename: string, data: unknown) {
  const blob = new Blob([JSON.stringify(data, null, 2)], { type: "application/json" });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = filename;
  a.click();
  URL.revokeObjectURL(url);
}

function statusLabel(status: RecipeContentStatus): string {
  return RECIPE_CONTENT_STATUS_LABELS[status];
}

export default function RecipeContent() {
  return (
    <RecipeAdminGate
      title="食谱内容管理"
      hint="维护 App 食谱字典库的内容：列表 / 编辑 / 新增 / 删除 / 标签字典 / 导入导出。内容发布后 App 下次启动同步（发布入口在「发布与版本」页）。"
    >
      {(client) => <RecipeContentBody client={client} />}
    </RecipeAdminGate>
  );
}

function RecipeContentBody({ client }: { client: IbdApiClient }) {
  const [tab, setTab] = useState<TabKey>("recipes");

  // ── 列表状态 ──────────────────────────────────────────────
  const [status, setStatus] = useState<string>("");
  const [qInput, setQInput] = useState("");
  const [q, setQ] = useState("");
  const [page, setPage] = useState(1);
  const [pageData, setPageData] = useState<RecipeContentPage<RecipeContentItem> | null>(null);
  const [loading, setLoading] = useState(false);
  const [listError, setListError] = useState<string | null>(null);
  const [msg, setMsg] = useState<string | null>(null);

  // ── 字典（编辑器的标签面板与营养区需要） ───────────────────
  const [labels, setLabels] = useState<RecipeLabel[]>([]);
  const [categories, setCategories] = useState<RecipeLabelCategory[]>([]);
  const [nutrientDict, setNutrientDict] = useState<RecipeNutrientDictItem[]>([]);

  // ── 编辑状态 ──────────────────────────────────────────────
  const [editing, setEditing] = useState<EditingState | null>(null);
  const [formErrors, setFormErrors] = useState<string[]>([]);
  const [busy, setBusy] = useState(false);
  const [importMode, setImportMode] = useState<"replace" | "merge">("merge");

  const loadList = useCallback(
    async (next: { status: string; q: string; page: number }) => {
      setLoading(true);
      setListError(null);
      try {
        const raw = await client.recipeContentListRecipes({
          status: next.status || undefined,
          q: next.q || undefined,
          page: next.page,
          pageSize: PAGE_SIZE,
        });
        setPageData(toRecipeContentPage(raw, toRecipeContentItem));
      } catch (e) {
        setListError(`列表加载失败：${errorText(e)}`);
        setPageData(null);
      } finally {
        setLoading(false);
      }
    },
    [client],
  );

  const loadDictionaries = useCallback(async () => {
    try {
      const [labelRaw, nutrientRaw] = await Promise.all([
        client.recipeContentLabels(),
        client.recipeContentNutrients(),
      ]);
      const dict: RecipeLabelDictionary = toRecipeLabelDictionary(labelRaw);
      setLabels(dict.labels);
      setCategories(dict.categories);
      setNutrientDict(toRecipeNutrientDict(nutrientRaw));
    } catch (e) {
      // 字典加载失败不阻塞列表：编辑器的标签面板会为空，给出可读提示。
      setListError(`字典加载失败（标签/营养面板将为空）：${errorText(e)}`);
    }
  }, [client]);

  // status / q / page 变化时重新拉列表；首次挂载也拉一次。
  useEffect(() => {
    void loadList({ status, q, page });
  }, [status, q, page, loadList]);

  useEffect(() => {
    void loadDictionaries();
  }, [loadDictionaries]);

  const search = () => {
    setPage(1);
    setQ(qInput.trim());
  };

  const onStatusChange = (next: string) => {
    setPage(1);
    setStatus(next);
  };

  const startNew = () => {
    setEditing({ id: null, payload: emptyRecipePayload() });
    setFormErrors([]);
    setMsg(null);
  };

  const startEdit = (item: RecipeContentItem) => {
    setEditing({ id: item.id, payload: item.payload });
    setFormErrors([]);
    setMsg(null);
  };

  const save = async () => {
    if (!editing) return;
    const errs = validateRecipePayload(editing.payload);
    setFormErrors(errs);
    if (errs.length > 0) {
      setMsg(null);
      return;
    }
    setBusy(true);
    setListError(null);
    try {
      if (editing.id) {
        await client.recipeContentUpdateRecipe(editing.id, { payload: editing.payload });
        setMsg(`已保存：${editing.payload.name_zh}`);
      } else {
        // 新增由服务端分配 content_id 并落为 draft（契约 §4.2）。
        const created = toRecipeContentItem(
          await client.recipeContentCreateRecipe(editing.payload),
        );
        setMsg(`已新增：${created.payload.name_zh}（content_id ${created.contentId}，状态草稿）`);
      }
      setEditing(null);
      await loadList({ status, q, page });
    } catch (e) {
      setListError(`保存失败：${errorText(e)}`);
      setMsg(null);
    } finally {
      setBusy(false);
    }
  };

  const remove = async (item: RecipeContentItem) => {
    const ok = window.confirm(
      `删除「${item.payload.name_zh}」？\n\n` +
        "若该食谱已被某个发布版本引用过，服务端会把它转为「已归档」而不是物理删除。",
    );
    if (!ok) return;
    setBusy(true);
    try {
      const result = toRecipeContentDeleteResult(await client.recipeContentDeleteRecipe(item.id));
      setMsg(
        result.archived
          ? `已转为归档（该食谱被发布版本引用过，未物理删除）：${item.payload.name_zh}`
          : `已删除：${item.payload.name_zh}`,
      );
      if (editing?.id === item.id) setEditing(null);
      await loadList({ status, q, page });
    } catch (e) {
      setListError(`删除失败：${errorText(e)}`);
    } finally {
      setBusy(false);
    }
  };

  const exportJson = async () => {
    setBusy(true);
    try {
      // 原样导出服务端返回的工作集：与 import 的 body 字段完全对得上（多一个 exportedAt 会被忽略）。
      const raw = await client.recipeContentExport();
      const stamp = new Date().toISOString().slice(0, 10);
      downloadJson(`ibd-recipe-content-${stamp}.json`, raw);
      setMsg("已导出当前工作集 JSON");
    } catch (e) {
      setListError(`导出失败：${errorText(e)}`);
    } finally {
      setBusy(false);
    }
  };

  const importJson = async (file: File | null) => {
    if (!file) return;
    setBusy(true);
    setListError(null);
    try {
      const parsed = parseExportBundleText(await file.text());
      if (!parsed.ok) {
        setListError(`导入失败：${parsed.reason}`);
        return;
      }
      const result = toRecipeContentImportResult(
        await client.recipeContentImport(toImportRequestBody(parsed.bundle, importMode)),
      );
      setMsg(
        `导入完成（${result.mode === "replace" ? "整体替换" : "按 id 合并"}）：` +
          `新增 ${result.created}、更新 ${result.updated}、共 ${result.total} 条`,
      );
      await Promise.all([loadList({ status, q, page }), loadDictionaries()]);
    } catch (e) {
      setListError(`导入失败：${errorText(e)}`);
    } finally {
      setBusy(false);
    }
  };

  const onLabelsSaved = useCallback((dict: RecipeLabelDictionary) => {
    setLabels(dict.labels);
    setCategories(dict.categories);
  }, []);

  const total = pageData?.total ?? 0;
  const pageCount = Math.max(1, Math.ceil(total / PAGE_SIZE));

  return (
    <div>
      <div className="row">
        <span className={tab === "recipes" ? "chip on" : "chip"} onClick={() => setTab("recipes")}>
          食谱内容
        </span>
        <span className={tab === "labels" ? "chip on" : "chip"} onClick={() => setTab("labels")}>
          标签字典
        </span>
      </div>

      {tab === "labels" && <RecipeLabels client={client} onSaved={onLabelsSaved} />}

      {tab === "recipes" && (
        <div>
          <div className="card">
            <div className="row">
              <label>
                状态{" "}
                <select value={status} onChange={(e) => onStatusChange(e.target.value)}>
                  <option value="">全部</option>
                  {RECIPE_CONTENT_STATUSES.map((s) => (
                    <option key={s} value={s}>
                      {statusLabel(s)}
                    </option>
                  ))}
                </select>
              </label>
              <label>
                关键词{" "}
                <input
                  type="text"
                  value={qInput}
                  placeholder="中英文名，回车或点搜索"
                  onChange={(e) => setQInput(e.target.value)}
                  onKeyDown={(e) => {
                    if (e.key === "Enter") search();
                  }}
                />
              </label>
              <button type="button" onClick={search} disabled={loading}>
                搜索
              </button>
              <button type="button" className="ghost" onClick={startNew}>
                新增食谱
              </button>
            </div>
            <div className="row">
              <button
                type="button"
                className="ghost"
                onClick={() => void exportJson()}
                disabled={busy}
              >
                导出工作集 JSON
              </button>
              <label>
                导入模式{" "}
                <select
                  value={importMode}
                  onChange={(e) => setImportMode(e.target.value as "replace" | "merge")}
                >
                  <option value="merge">merge（按 content_id 覆盖/新增）</option>
                  <option value="replace">replace（清空后整体替换）</option>
                </select>
              </label>
              <label>
                导入 JSON{" "}
                <input
                  type="file"
                  accept=".json,application/json"
                  disabled={busy}
                  onChange={(e) => {
                    void importJson(e.target.files?.[0] ?? null);
                    e.target.value = "";
                  }}
                />
              </label>
            </div>
            {msg && <div className="msg">{msg}</div>}
            {listError && <div className="msg err">{listError}</div>}
          </div>

          {loading && <div className="msg">加载中…</div>}
          {/* 请求失败时不要同时显示「没有符合条件的食谱」——那会把错误误导成空结果。 */}
          {!loading && !listError && total === 0 && (
            <div className="msg">
              没有符合条件的食谱。可以调整筛选条件，或点「新增食谱」/ 导入 JSON。
            </div>
          )}

          {total > 0 && (
            <div className="card">
              <table>
                <thead>
                  <tr>
                    <th>中文名</th>
                    <th>英文名</th>
                    <th>状态</th>
                    <th>份数</th>
                    <th>时长(分)</th>
                    <th>标签数</th>
                    <th>发布版本</th>
                    <th>更新时间</th>
                    <th>操作</th>
                  </tr>
                </thead>
                <tbody>
                  {(pageData?.items ?? []).map((item) => (
                    <tr key={item.id}>
                      <td>{item.payload.name_zh}</td>
                      <td>{item.payload.name_en || "—"}</td>
                      <td>{statusLabel(item.status)}</td>
                      <td>{item.payload.servings ?? "—"}</td>
                      <td>{item.payload.total_minutes ?? "—"}</td>
                      <td>{item.payload.label_ids.length}</td>
                      <td>{item.releaseVersion ?? "—"}</td>
                      <td>{item.updatedAt ? item.updatedAt.slice(0, 10) : "—"}</td>
                      <td>
                        <button type="button" className="ghost" onClick={() => startEdit(item)}>
                          编辑
                        </button>{" "}
                        <button
                          type="button"
                          className="ghost"
                          disabled={busy}
                          onClick={() => void remove(item)}
                        >
                          删除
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

          {editing && (
            <div className="card">
              <h2 style={{ fontSize: 16, margin: "0 0 8px" }}>
                {editing.id ? "编辑食谱" : "新增食谱"}
              </h2>
              <div className="row">
                <label>
                  content_id{" "}
                  <input
                    type="text"
                    readOnly
                    value={editing.id ? editing.payload.id : "（保存时由服务端分配）"}
                  />
                </label>
                <span className="msg">
                  {editing.id
                    ? "修改状态请回到列表：状态字段随 payload 一起提交（服务端只从 payload 读 status）。"
                    : "新增的食谱统一落为草稿，保存后可在列表中改为已发布。"}
                </span>
              </div>
              <RecipePayloadForm
                value={editing.payload}
                onChange={(payload) => setEditing((cur) => (cur ? { ...cur, payload } : cur))}
                labels={labels}
                categories={categories}
                nutrientDict={nutrientDict}
                errors={formErrors}
              />
              <div className="row" style={{ marginTop: 12 }}>
                <button type="button" onClick={() => void save()} disabled={busy}>
                  {busy ? "保存中…" : "保存"}
                </button>
                <button
                  type="button"
                  className="ghost"
                  onClick={() => {
                    setEditing(null);
                    setFormErrors([]);
                  }}
                >
                  取消
                </button>
              </div>
            </div>
          )}
        </div>
      )}
    </div>
  );
}
