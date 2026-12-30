/**
 * M-28 食谱文档（payload）编辑器。
 *
 * 字段与内容包 recipes.json 元素同构（契约 §3.1 的 payload 顶层键）：
 * 名称（中/英）、份数、时长、图片 URL、来源名/提供方/原文链接、备注（纯文本 + 富文本）、
 * 配料数组、步骤数组、营养对象、标签多选（label_ids）。
 *
 * 这个组件被两处复用：食谱内容管理（可编辑）与投稿审核（readOnly 只读查看）。
 * 它只负责「编辑 payload」，status / content_id 等信封字段由调用方处理。
 */
import type {
  RecipeIngredient,
  RecipeLabel,
  RecipeLabelCategory,
  RecipeNutrientDictItem,
  RecipePayload,
  RecipeStep,
} from "@ibd/domain-types";
import { numOrEmptyText, numOrNull } from "../lib/recipe-content";

interface RecipePayloadFormProps {
  value: RecipePayload;
  /** 只读模式（投稿审核查看）：所有输入框 readOnly，标签不可点。 */
  readOnly?: boolean;
  onChange?: (next: RecipePayload) => void;
  /** 标签字典（多选面板的数据源）。 */
  labels: RecipeLabel[];
  categories: RecipeLabelCategory[];
  /** 营养字典（决定营养区展示哪些 key）。 */
  nutrientDict: RecipeNutrientDictItem[];
  /** 校验错误（由调用方传入，这里只负责展示）。 */
  errors?: string[];
}

interface TextFieldProps {
  label: string;
  value: string;
  readOnly?: boolean;
  required?: boolean;
  placeholder?: string;
  type?: "text" | "number";
  wide?: boolean;
  onChange: (next: string) => void;
}

function TextField(props: TextFieldProps) {
  return (
    <label>
      {props.label}
      {props.required ? " *" : ""}
      <input
        type={props.type ?? "text"}
        value={props.value}
        readOnly={props.readOnly}
        placeholder={props.placeholder}
        style={props.wide ? { minWidth: 320 } : undefined}
        onChange={(e) => props.onChange(e.target.value)}
      />
    </label>
  );
}

function TextAreaField(props: {
  label: string;
  value: string;
  readOnly?: boolean;
  placeholder?: string;
  onChange: (next: string) => void;
}) {
  return (
    <label style={{ display: "block", marginBottom: 10 }}>
      <span style={{ display: "block", marginBottom: 4 }}>{props.label}</span>
      <textarea
        value={props.value}
        readOnly={props.readOnly}
        placeholder={props.placeholder}
        onChange={(e) => props.onChange(e.target.value)}
      />
    </label>
  );
}

/** 空文本 → null（内容包里「没有」用 null 表达，不是空串）。 */
function nullIfBlank(text: string): string | null {
  const trimmed = text.trim();
  return trimmed === "" ? null : text;
}

export default function RecipePayloadForm({
  value,
  readOnly = false,
  onChange,
  labels,
  categories,
  nutrientDict,
  errors = [],
}: RecipePayloadFormProps) {
  const ro = readOnly;
  const set = (patch: Partial<RecipePayload>) => onChange?.({ ...value, ...patch });

  const updateIngredient = (index: number, patch: Partial<RecipeIngredient>) => {
    set({
      ingredients: value.ingredients.map((it, i) => (i === index ? { ...it, ...patch } : it)),
    });
  };

  const updateStep = (index: number, patch: Partial<RecipeStep>) => {
    set({ steps: value.steps.map((st, i) => (i === index ? { ...st, ...patch } : st)) });
  };

  const toggleLabel = (labelId: string) => {
    if (ro) return;
    const on = value.label_ids.includes(labelId);
    set({
      label_ids: on
        ? value.label_ids.filter((id) => id !== labelId)
        : [...value.label_ids, labelId],
    });
  };

  const setNutrient = (key: string, patch: { value?: number | null; unit?: string }) => {
    const current = value.nutrients[key] ?? { value: 0, unit: "" };
    const nextValue = patch.value === undefined ? current.value : patch.value;
    const nextUnit = patch.unit === undefined ? current.unit : patch.unit;
    const nutrients = { ...value.nutrients };
    // 数值清空 = 该食谱没有这一项营养（内容包只存真实存在的键）。
    if (nextValue === null) delete nutrients[key];
    else nutrients[key] = { value: nextValue, unit: nextUnit };
    set({ nutrients });
  };

  // 营养区展示：字典里的 key ∪ 该食谱已有的 key（导入的内容可能带字典外的键）。
  const nutrientKeys = Array.from(
    new Set([...nutrientDict.map((n) => n.key), ...Object.keys(value.nutrients)]),
  );
  const dictByKey = new Map(nutrientDict.map((n) => [n.key, n]));

  // 标签按分类分组；字典里没有分类的标签归到「未分类」，避免静默丢失。
  const labelById = new Map(labels.map((l) => [l.id, l]));
  const grouped: Array<{ key: string; title: string; items: RecipeLabel[] }> = categories.map(
    (cat) => ({
      key: cat.id,
      title: cat.nameEn ? `${cat.nameZh} · ${cat.nameEn}` : cat.nameZh,
      items: labels.filter((l) => l.categoryId === cat.id),
    }),
  );
  const orphanLabels = labels.filter((l) => !categories.some((c) => c.id === l.categoryId));
  if (orphanLabels.length > 0)
    grouped.push({ key: "__orphan", title: "未分类", items: orphanLabels });

  const unknownSelected = value.label_ids.filter((id) => !labelById.has(id));

  return (
    <div>
      {errors.length > 0 && (
        <div className="card" style={{ borderColor: "var(--warn)" }}>
          {errors.map((err, i) => (
            <div key={i} className="msg err">
              {err}
            </div>
          ))}
        </div>
      )}

      <h2 style={{ fontSize: 15, margin: "12px 0 8px" }}>基本信息</h2>
      <div className="row">
        <TextField
          label="中文名 name_zh"
          required
          value={value.name_zh}
          readOnly={ro}
          wide
          onChange={(v) => set({ name_zh: v })}
        />
        <TextField
          label="英文名 name_en"
          value={value.name_en}
          readOnly={ro}
          wide
          onChange={(v) => set({ name_en: v })}
        />
      </div>
      <div className="row">
        <TextField
          label="份数 servings"
          type="number"
          value={numOrEmptyText(value.servings)}
          readOnly={ro}
          placeholder="留空 = 未标注"
          onChange={(v) => set({ servings: numOrNull(v) })}
        />
        <TextField
          label="时长 total_minutes（分钟）"
          type="number"
          value={numOrEmptyText(value.total_minutes)}
          readOnly={ro}
          placeholder="留空 = 未标注"
          onChange={(v) => set({ total_minutes: numOrNull(v) })}
        />
        <TextField
          label="图片 URL image_url"
          value={value.image_url ?? ""}
          readOnly={ro}
          wide
          placeholder="外链，图片不进内容包"
          onChange={(v) => set({ image_url: nullIfBlank(v) })}
        />
      </div>
      <div className="row">
        <TextField
          label="来源名 source_name"
          value={value.source_name ?? ""}
          readOnly={ro}
          onChange={(v) => set({ source_name: nullIfBlank(v) })}
        />
        <TextField
          label="提供方 provider"
          value={value.provider ?? ""}
          readOnly={ro}
          onChange={(v) => set({ provider: nullIfBlank(v) })}
        />
        <TextField
          label="原文链接 source_url"
          value={value.source_url ?? ""}
          readOnly={ro}
          wide
          onChange={(v) => set({ source_url: nullIfBlank(v) })}
        />
      </div>

      <h2 style={{ fontSize: 15, margin: "16px 0 8px" }}>备注</h2>
      <TextAreaField
        label="备注（中文纯文本 notes_zh）"
        value={value.notes_zh ?? ""}
        readOnly={ro}
        onChange={(v) => set({ notes_zh: nullIfBlank(v) })}
      />
      <TextAreaField
        label="备注（英文原文 / 富文本 notes_html，可含 HTML）"
        value={value.notes_html ?? ""}
        readOnly={ro}
        onChange={(v) => set({ notes_html: nullIfBlank(v) })}
      />

      <h2 style={{ fontSize: 15, margin: "16px 0 8px" }}>
        标签 label_ids（{value.label_ids.length} 项）
      </h2>
      {grouped.map((group) => (
        <div key={group.key} style={{ marginBottom: 10 }}>
          <div className="msg" style={{ marginTop: 0 }}>
            {group.title}
          </div>
          <div className="chips">
            {group.items.map((label) => {
              const on = value.label_ids.includes(label.id);
              return (
                <span
                  key={label.id}
                  className={on ? "chip on" : "chip"}
                  title={label.plainZh ?? label.id}
                  onClick={() => toggleLabel(label.id)}
                  style={ro ? { cursor: "default" } : undefined}
                >
                  {label.nameZh}
                  {label.polarity === "exclusion" ? "（排除）" : ""}
                </span>
              );
            })}
          </div>
        </div>
      ))}
      {unknownSelected.length > 0 && (
        <div className="msg err">
          以下标签不在当前字典里（保存后仍会保留）：{unknownSelected.join("、")}
        </div>
      )}

      <h2 style={{ fontSize: 15, margin: "16px 0 8px" }}>
        配料 ingredients（{value.ingredients.length} 条）
      </h2>
      <table>
        <thead>
          <tr>
            <th>数量</th>
            <th>单位</th>
            <th>克数</th>
            <th>英文原文 text</th>
            <th>中文译名 text_zh</th>
            {!ro && <th>操作</th>}
          </tr>
        </thead>
        <tbody>
          {value.ingredients.map((it, i) => (
            <tr key={i}>
              <td>
                <input
                  type="number"
                  style={{ minWidth: 70 }}
                  value={numOrEmptyText(it.quantity)}
                  readOnly={ro}
                  onChange={(e) => updateIngredient(i, { quantity: numOrNull(e.target.value) })}
                />
              </td>
              <td>
                <input
                  type="text"
                  style={{ minWidth: 90 }}
                  value={it.unit ?? ""}
                  readOnly={ro}
                  onChange={(e) => updateIngredient(i, { unit: nullIfBlank(e.target.value) })}
                />
              </td>
              <td>
                <input
                  type="number"
                  style={{ minWidth: 70 }}
                  value={numOrEmptyText(it.grams)}
                  readOnly={ro}
                  onChange={(e) => updateIngredient(i, { grams: numOrNull(e.target.value) })}
                />
              </td>
              <td>
                <input
                  type="text"
                  style={{ minWidth: 200 }}
                  value={it.text}
                  readOnly={ro}
                  onChange={(e) => updateIngredient(i, { text: e.target.value })}
                />
              </td>
              <td>
                <input
                  type="text"
                  style={{ minWidth: 200 }}
                  value={it.text_zh}
                  readOnly={ro}
                  onChange={(e) => updateIngredient(i, { text_zh: e.target.value })}
                />
              </td>
              {!ro && (
                <td>
                  <button
                    type="button"
                    className="ghost"
                    onClick={() =>
                      set({ ingredients: value.ingredients.filter((_, idx) => idx !== i) })
                    }
                  >
                    删除行
                  </button>
                </td>
              )}
            </tr>
          ))}
        </tbody>
      </table>
      {!ro && (
        <div className="row" style={{ marginTop: 8 }}>
          <button
            type="button"
            className="ghost"
            onClick={() =>
              set({
                ingredients: [
                  ...value.ingredients,
                  { quantity: null, unit: null, grams: null, text: "", text_zh: "" },
                ],
              })
            }
          >
            添加配料
          </button>
        </div>
      )}

      <h2 style={{ fontSize: 15, margin: "16px 0 8px" }}>
        步骤 steps（{value.steps.length} 步，中英一一对应）
      </h2>
      <table>
        <thead>
          <tr>
            <th>#</th>
            <th>中文 text_zh</th>
            <th>英文 text_en</th>
            {!ro && <th>操作</th>}
          </tr>
        </thead>
        <tbody>
          {value.steps.map((st, i) => (
            <tr key={i}>
              <td>{i + 1}</td>
              <td>
                <textarea
                  style={{ minHeight: 48 }}
                  value={st.text_zh}
                  readOnly={ro}
                  onChange={(e) => updateStep(i, { text_zh: e.target.value })}
                />
              </td>
              <td>
                <textarea
                  style={{ minHeight: 48 }}
                  value={st.text_en}
                  readOnly={ro}
                  onChange={(e) => updateStep(i, { text_en: e.target.value })}
                />
              </td>
              {!ro && (
                <td>
                  <button
                    type="button"
                    className="ghost"
                    onClick={() => set({ steps: value.steps.filter((_, idx) => idx !== i) })}
                  >
                    删除行
                  </button>
                </td>
              )}
            </tr>
          ))}
        </tbody>
      </table>
      {!ro && (
        <div className="row" style={{ marginTop: 8 }}>
          <button
            type="button"
            className="ghost"
            onClick={() => set({ steps: [...value.steps, { text_zh: "", text_en: "" }] })}
          >
            添加步骤
          </button>
        </div>
      )}

      <h2 style={{ fontSize: 15, margin: "16px 0 8px" }}>
        营养 nutrients（只存该食谱真实存在的项）
      </h2>
      <table>
        <thead>
          <tr>
            <th>营养项</th>
            <th>数值</th>
            <th>单位</th>
          </tr>
        </thead>
        <tbody>
          {nutrientKeys.map((key) => {
            const dictItem = dictByKey.get(key);
            const current = value.nutrients[key];
            return (
              <tr key={key}>
                <td>
                  {dictItem?.nameZh ?? key}
                  <span className="msg" style={{ marginLeft: 6 }}>
                    {key}
                    {dictItem?.isDefault ? " · 默认展示" : ""}
                  </span>
                </td>
                <td>
                  <input
                    type="number"
                    style={{ minWidth: 90 }}
                    value={current ? numOrEmptyText(current.value) : ""}
                    readOnly={ro}
                    placeholder="留空 = 无此项"
                    onChange={(e) => setNutrient(key, { value: numOrNull(e.target.value) })}
                  />
                </td>
                <td>
                  <input
                    type="text"
                    style={{ minWidth: 80 }}
                    value={current?.unit ?? dictItem?.unit ?? ""}
                    readOnly={ro}
                    onChange={(e) => setNutrient(key, { unit: e.target.value })}
                  />
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>

      <h2 style={{ fontSize: 15, margin: "16px 0 8px" }}>
        冲突角标 conflict_flags（打包阶段离线算好，此处只读）
      </h2>
      {value.conflict_flags.length === 0 && <div className="msg">无冲突角标</div>}
      {value.conflict_flags.length > 0 && (
        <ul>
          {value.conflict_flags.map((flag, i) => (
            <li key={`${flag.tag_id}-${i}`} style={{ fontSize: 13 }}>
              {flag.tag_id} · {flag.level}
              {flag.evidence.length > 0 ? ` · 证据：${flag.evidence.join("；")}` : ""}
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
