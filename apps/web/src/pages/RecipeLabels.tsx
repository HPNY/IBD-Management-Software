/**
 * M-28 标签字典维护（6 个分类 + 53 个标签的增删改，整体保存）。
 *
 * 契约：docs/recipe-library/M28-内容服务端与Web维护-v1.md §3.2 与 §4.2 的
 * `GET /recipe-content/labels` / `PUT /recipe-content/labels`。
 *
 * 字段以**服务端实体为准**（契约 §3.2 原先给分类写了 kind/plain_zh，已由 lead 修正）：
 * - 分类：id / nameZh / nameEn / seq / status（没有 kind、没有白话说明）；
 * - 标签：id(=tag_id) / categoryId / nameZh / nameEn / polarity / plainZh / inSourceFilter / seq / status；
 * - polarity 只有 positive | exclusion 两值（allergen/preference 是 conflict_flags 的 level，另一个轴）。
 *
 * 服务端 `PUT /labels` 是**整体替换**（先清空两张表再写入），所以这里也做成「改完一次性保存」。
 */
import { useCallback, useEffect, useRef, useState } from "react";
import type { IbdApiClient } from "@ibd/api-client";
import {
  RECIPE_LABEL_POLARITIES,
  RECIPE_LABEL_POLARITY_LABELS,
  RECIPE_LABEL_STATUSES,
  RECIPE_LABEL_STATUS_LABELS,
  type RecipeLabel,
  type RecipeLabelCategory,
  type RecipeLabelDictionary,
  type RecipeLabelPolarity,
  type RecipeLabelStatus,
} from "@ibd/domain-types";
import { errorText } from "../lib/recipe-content-auth";
import { toRecipeLabelDictionary, validateLabelDictionary } from "../lib/recipe-content";

interface RecipeLabelsProps {
  client: IbdApiClient;
  /** 保存/加载成功后把最新字典回传给父页面（食谱编辑器的标签面板要用）。 */
  onSaved?: (dict: RecipeLabelDictionary) => void;
}

function emptyCategory(): RecipeLabelCategory {
  return { id: "", nameZh: "", nameEn: null, seq: 0, status: "active" };
}

function emptyLabel(categoryId: string, seq: number): RecipeLabel {
  return {
    id: "",
    categoryId,
    nameZh: "",
    nameEn: null,
    polarity: "positive",
    plainZh: null,
    inSourceFilter: true,
    seq,
    status: "active",
  };
}

export default function RecipeLabels({ client, onSaved }: RecipeLabelsProps) {
  const [draft, setDraft] = useState<RecipeLabelDictionary | null>(null);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [errors, setErrors] = useState<string[]>([]);
  const [msg, setMsg] = useState<string | null>(null);

  // onSaved 用 ref 转发：避免父页面传内联箭头函数时把 load 的依赖打散导致死循环。
  const onSavedRef = useRef(onSaved);
  useEffect(() => {
    onSavedRef.current = onSaved;
  }, [onSaved]);

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const dict = toRecipeLabelDictionary(await client.recipeContentLabels());
      setDraft(dict);
      setErrors([]);
      onSavedRef.current?.(dict);
    } catch (e) {
      setError(`标签字典加载失败：${errorText(e)}`);
    } finally {
      setLoading(false);
    }
  }, [client]);

  useEffect(() => {
    void load();
  }, [load]);

  const patchCategory = (index: number, patch: Partial<RecipeLabelCategory>) => {
    setDraft((d) =>
      d
        ? { ...d, categories: d.categories.map((c, i) => (i === index ? { ...c, ...patch } : c)) }
        : d,
    );
  };

  const patchLabel = (index: number, patch: Partial<RecipeLabel>) => {
    setDraft((d) =>
      d ? { ...d, labels: d.labels.map((l, i) => (i === index ? { ...l, ...patch } : l)) } : d,
    );
  };

  const addCategory = () => {
    setDraft((d) =>
      d
        ? {
            ...d,
            categories: [
              ...d.categories,
              {
                ...emptyCategory(),
                seq: (d.categories[d.categories.length - 1]?.seq ?? 0) + 10,
              },
            ],
          }
        : d,
    );
  };

  const removeCategory = (index: number) => {
    const cat = draft?.categories[index];
    if (!draft || !cat) return;
    const used = draft.labels.filter((l) => l.categoryId === cat.id).length;
    if (used > 0) {
      setErrors([`分类 ${cat.id || cat.nameZh} 下还有 ${used} 个标签，请先删除或移到别的分类`]);
      return;
    }
    setErrors([]);
    setDraft({ ...draft, categories: draft.categories.filter((_, i) => i !== index) });
  };

  const addLabel = (categoryId: string) => {
    setDraft((d) =>
      d
        ? {
            ...d,
            labels: [
              ...d.labels,
              emptyLabel(categoryId, (d.labels[d.labels.length - 1]?.seq ?? 0) + 10),
            ],
          }
        : d,
    );
  };

  const removeLabel = (index: number) => {
    setDraft((d) => (d ? { ...d, labels: d.labels.filter((_, i) => i !== index) } : d));
  };

  const save = async () => {
    if (!draft) return;
    const errs = validateLabelDictionary(draft);
    setErrors(errs);
    if (errs.length > 0) {
      setMsg(null);
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const saved = toRecipeLabelDictionary(await client.recipeContentSaveLabels(draft));
      setDraft(saved);
      onSavedRef.current?.(saved);
      setMsg(`已保存标签字典：${saved.categories.length} 个分类、${saved.labels.length} 个标签`);
    } catch (e) {
      setError(`保存失败：${errorText(e)}`);
      setMsg(null);
    } finally {
      setBusy(false);
    }
  };

  if (loading && !draft) return <div className="msg">标签字典加载中…</div>;
  if (!draft) {
    return (
      <div>
        {error && <div className="msg err">{error}</div>}
        <button type="button" className="ghost" onClick={() => void load()}>
          重试
        </button>
      </div>
    );
  }

  const orphanLabels = draft.labels
    .map((label, index) => ({ label, index }))
    .filter(({ label }) => !draft.categories.some((c) => c.id === label.categoryId));

  return (
    <div>
      <div className="card">
        <div className="row">
          <button type="button" onClick={() => void save()} disabled={busy}>
            {busy ? "保存中…" : "整体保存标签字典"}
          </button>
          <button type="button" className="ghost" onClick={() => void load()} disabled={busy}>
            重新加载
          </button>
          <button type="button" className="ghost" onClick={addCategory} disabled={busy}>
            新增分类
          </button>
        </div>
        <p className="msg">
          保存是整体替换（服务端先清空标签表再写入）：请确认没有误删仍在使用的标签。
          排除成分（exclusion）的标签必须填写白话说明。
        </p>
        {msg && <div className="msg">{msg}</div>}
        {error && <div className="msg err">{error}</div>}
        {errors.map((err, i) => (
          <div key={i} className="msg err">
            {err}
          </div>
        ))}
      </div>

      {orphanLabels.length > 0 && (
        <div className="card" style={{ borderColor: "var(--warn)" }}>
          <h2 style={{ fontSize: 15, margin: "0 0 8px" }}>
            分类不存在的标签（保存会被服务端拒绝）
          </h2>
          <ul>
            {orphanLabels.map(({ label, index }) => (
              <li key={label.id || index} style={{ fontSize: 13 }}>
                {label.id || "(未填 id)"} · {label.nameZh || "(未填中文名)"} · categoryId=
                {label.categoryId || "(空)"}{" "}
                <button type="button" className="ghost" onClick={() => removeLabel(index)}>
                  删除该标签
                </button>
              </li>
            ))}
          </ul>
        </div>
      )}

      {draft.categories.map((cat, catIndex) => {
        const rows = draft.labels
          .map((label, index) => ({ label, index }))
          .filter(({ label }) => label.categoryId === cat.id);
        return (
          <div key={`${cat.id}-${catIndex}`} className="card">
            <h2 style={{ fontSize: 15, margin: "0 0 8px" }}>
              分类 {catIndex + 1} · {cat.nameZh || "(未填中文名)"} · {rows.length} 个标签
            </h2>
            <div className="row">
              <label>
                id{" "}
                <input
                  type="text"
                  value={cat.id}
                  onChange={(e) => patchCategory(catIndex, { id: e.target.value.trim() })}
                />
              </label>
              <label>
                中文名{" "}
                <input
                  type="text"
                  value={cat.nameZh}
                  onChange={(e) => patchCategory(catIndex, { nameZh: e.target.value })}
                />
              </label>
              <label>
                英文名{" "}
                <input
                  type="text"
                  value={cat.nameEn ?? ""}
                  onChange={(e) =>
                    patchCategory(catIndex, {
                      nameEn: e.target.value.trim() ? e.target.value : null,
                    })
                  }
                />
              </label>
              <label>
                排序 seq{" "}
                <input
                  type="number"
                  style={{ minWidth: 80 }}
                  value={String(cat.seq)}
                  onChange={(e) => patchCategory(catIndex, { seq: Number(e.target.value) || 0 })}
                />
              </label>
              <label>
                状态{" "}
                <select
                  value={cat.status}
                  onChange={(e) =>
                    patchCategory(catIndex, { status: e.target.value as RecipeLabelStatus })
                  }
                >
                  {RECIPE_LABEL_STATUSES.map((s) => (
                    <option key={s} value={s}>
                      {RECIPE_LABEL_STATUS_LABELS[s]}
                    </option>
                  ))}
                </select>
              </label>
              <button type="button" className="ghost" onClick={() => removeCategory(catIndex)}>
                删除分类
              </button>
            </div>

            <table>
              <thead>
                <tr>
                  <th>id (tag_id)</th>
                  <th>中文名</th>
                  <th>英文名</th>
                  <th>极性 polarity</th>
                  <th>白话说明 plain_zh</th>
                  <th>排序</th>
                  <th>来源筛选</th>
                  <th>状态</th>
                  <th>操作</th>
                </tr>
              </thead>
              <tbody>
                {rows.map(({ label, index }) => (
                  <tr key={`${label.id}-${index}`}>
                    <td>
                      <input
                        type="text"
                        style={{ minWidth: 150 }}
                        value={label.id}
                        onChange={(e) => patchLabel(index, { id: e.target.value.trim() })}
                      />
                    </td>
                    <td>
                      <input
                        type="text"
                        value={label.nameZh}
                        onChange={(e) => patchLabel(index, { nameZh: e.target.value })}
                      />
                    </td>
                    <td>
                      <input
                        type="text"
                        value={label.nameEn ?? ""}
                        onChange={(e) =>
                          patchLabel(index, {
                            nameEn: e.target.value.trim() ? e.target.value : null,
                          })
                        }
                      />
                    </td>
                    <td>
                      <select
                        value={label.polarity}
                        onChange={(e) =>
                          patchLabel(index, { polarity: e.target.value as RecipeLabelPolarity })
                        }
                      >
                        {RECIPE_LABEL_POLARITIES.map((pol) => (
                          <option key={pol} value={pol}>
                            {RECIPE_LABEL_POLARITY_LABELS[pol]}
                          </option>
                        ))}
                      </select>
                    </td>
                    <td>
                      <input
                        type="text"
                        style={{ minWidth: 240 }}
                        value={label.plainZh ?? ""}
                        placeholder={
                          label.polarity === "exclusion" ? "排除类必填" : "白话说明（可选）"
                        }
                        onChange={(e) =>
                          patchLabel(index, {
                            plainZh: e.target.value.trim() ? e.target.value : null,
                          })
                        }
                      />
                    </td>
                    <td>
                      <input
                        type="number"
                        style={{ minWidth: 70 }}
                        value={String(label.seq)}
                        onChange={(e) => patchLabel(index, { seq: Number(e.target.value) || 0 })}
                      />
                    </td>
                    <td>
                      <input
                        type="checkbox"
                        checked={label.inSourceFilter}
                        onChange={(e) => patchLabel(index, { inSourceFilter: e.target.checked })}
                      />
                    </td>
                    <td>
                      <select
                        value={label.status}
                        onChange={(e) =>
                          patchLabel(index, { status: e.target.value as RecipeLabelStatus })
                        }
                      >
                        {RECIPE_LABEL_STATUSES.map((s) => (
                          <option key={s} value={s}>
                            {RECIPE_LABEL_STATUS_LABELS[s]}
                          </option>
                        ))}
                      </select>
                    </td>
                    <td>
                      <button type="button" className="ghost" onClick={() => removeLabel(index)}>
                        删除
                      </button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
            {rows.length === 0 && <div className="msg">该分类下暂无标签</div>}
            <div className="row" style={{ marginTop: 8 }}>
              <button type="button" className="ghost" onClick={() => addLabel(cat.id)}>
                新增标签
              </button>
            </div>
          </div>
        );
      })}

      {draft.categories.length === 0 && (
        <div className="msg">还没有任何分类：点「新增分类」开始。</div>
      )}
    </div>
  );
}
