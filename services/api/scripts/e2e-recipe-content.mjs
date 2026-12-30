/**
 * M-28 全栈 e2e：食谱内容服务端化（真实 Postgres + 真实 HTTP）。
 * 用法: node scripts/e2e-recipe-content.mjs（需 API 已启动，见 scripts/ci-fullstack.sh）
 *
 * 与 pg-mem 冒烟的区别：这里验的是**真实 Postgres 上的迁移**与**真实 HTTP 字节**。
 * 最关键的一条：从 HTTP 响应拿到的**原始字节**按 checksum_covers 顺序拼接后算 SHA-256，
 * 必须等于 manifest.checksum——这正是 App 端会做的校验，任何一环（序列化、编码、
 * 换行、压缩）出错都会在这里暴露。
 */
import { createHash } from "node:crypto";

const base = process.env.IBD_API_BASE ?? "http://127.0.0.1:3000";
const DEV_CODE = process.env.DEV_SMS_CODE ?? "123456";
const PACK = "/api/v1/recipe-content/pack";

function assert(cond, message) {
  if (!cond) throw new Error("断言失败: " + message);
}

async function req(method, path, { body, token } = {}) {
  const res = await fetch(base + path, {
    method,
    headers: {
      ...(body ? { "content-type": "application/json" } : {}),
      ...(token ? { authorization: "Bearer " + token } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let json;
  try {
    json = JSON.parse(text);
  } catch {
    json = text;
  }
  if (!res.ok) throw new Error(method + " " + path + " -> " + res.status + " " + text);
  return json;
}

/** 取原始字节（不做任何解码/重编码）。 */
async function raw(path) {
  const res = await fetch(base + path);
  if (!res.ok) throw new Error("GET " + path + " -> " + res.status);
  return Buffer.from(await res.arrayBuffer());
}

/** 按 manifest.checksum_covers 顺序取原始字节并算 SHA-256（与 App 端一致）。 */
async function checksumOverHttp(manifest) {
  const chunks = [];
  for (const name of manifest.checksum_covers) {
    chunks.push(await raw(PACK + "/files/" + name));
  }
  return {
    digest: createHash("sha256").update(Buffer.concat(chunks)).digest("hex"),
    files: chunks,
  };
}

const mk = (nameZh, labelIds) => ({
  name_zh: nameZh,
  name_en: "Test " + nameZh,
  servings: 2,
  total_minutes: 25,
  label_ids: labelIds,
  ingredients: [{ quantity: 1, unit: "g", grams: 1, text: "x", text_zh: "x" }],
  steps: [{ text_zh: "步骤", text_en: "step" }],
  nutrients: { Energy: { value: 100, unit: "kcal" } },
  conflict_flags: [],
});

const steps = [];
const phone = "139" + String(Date.now()).slice(-8);

// 1. 登录拿 full scope（管理端要求 full 或 content）
const tokens = await req("POST", "/api/v1/auth/login", {
  body: { phone, code: DEV_CODE, deviceId: "e2e-recipe" },
});
const access = tokens.accessToken;
assert(access, "登录应返回 accessToken");
steps.push("login");

// 2. 未发布时公开读取应为 404（App 端据此回退内置种子）
{
  const res = await fetch(base + PACK + "/manifest");
  assert(res.status === 404, "未发布时 manifest 应为 404，实际 " + res.status);
  steps.push("pack_manifest_404_before_publish");
}

// 3. 字典
await req("PUT", "/api/v1/recipe-content/labels", {
  token: access,
  body: {
    categories: [
      { id: "meal", nameZh: "餐次", nameEn: "Meal", seq: 10 },
      { id: "exclusion", nameZh: "排除成分", nameEn: "Exclusion", seq: 30 },
    ],
    labels: [
      { id: "is_soup", categoryId: "meal", nameZh: "汤", polarity: "positive", seq: 100 },
      {
        id: "is_dairy_free",
        categoryId: "exclusion",
        nameZh: "无乳制品",
        polarity: "exclusion",
        plainZh: "只说明配料里没有乳制品，不等于适合所有情况。",
        seq: 100,
      },
    ],
  },
});
await req("PUT", "/api/v1/recipe-content/nutrients", {
  token: access,
  body: {
    items: [
      { key: "Energy", nameZh: "能量", unit: "kcal", isDefault: true, seq: 10 },
      { key: "Protein", nameZh: "蛋白质", unit: "g", isDefault: false, seq: 20 },
    ],
  },
});
steps.push("dictionaries");

// 4. 排除类缺白话说明必须被拒（需求 M-27.2）
{
  const res = await fetch(base + "/api/v1/recipe-content/labels", {
    method: "PUT",
    headers: { "content-type": "application/json", authorization: "Bearer " + access },
    body: JSON.stringify({
      categories: [{ id: "exclusion", nameZh: "排除成分", seq: 30 }],
      labels: [{ id: "is_x", categoryId: "exclusion", nameZh: "无X", polarity: "exclusion" }],
    }),
  });
  assert(res.status === 400, "排除类缺白话说明应 400，实际 " + res.status);
  steps.push("labels_validation_400");
}

// 5. 未鉴权必须被拒
{
  const res = await fetch(base + "/api/v1/recipe-content/recipes");
  assert(res.status === 401 || res.status === 403, "未鉴权应被拒，实际 " + res.status);
  steps.push("admin_requires_auth");
}

// 6. 建两条食谱，其中一条发布
const a = await req("POST", "/api/v1/recipe-content/recipes", {
  token: access,
  body: mk("番茄汤", ["is_soup", "is_dairy_free"]),
});
const b = await req("POST", "/api/v1/recipe-content/recipes", {
  token: access,
  body: mk("苹果泥", []),
});
assert(/^\d{12}$/.test(a.contentId), "content_id 应为 12 位数字: " + a.contentId);
assert(a.contentId !== b.contentId, "两条 content_id 必须不同");
await req("PUT", "/api/v1/recipe-content/recipes/" + a.id, {
  token: access,
  body: { ...mk("番茄汤", ["is_soup", "is_dairy_free"]), status: "published" },
});
steps.push("recipes_created");

// 7. 发布
const release = await req("POST", "/api/v1/recipe-content/releases", {
  token: access,
  body: { note: "e2e 发布", minAppVersion: "0.3.0" },
});
assert(release.recipeCount === 1, "发布应含 1 条，实际 " + release.recipeCount);
steps.push("published:" + release.version);

// 8. **核心**：HTTP 原始字节重算的 SHA-256 必须等于 manifest.checksum
const manifest = await req("GET", PACK + "/manifest");
assert(manifest.checksum === release.checksum, "manifest.checksum 应与发布返回一致");
assert(manifest.recipe_count === 1, "manifest.recipe_count 应为 1");
assert(
  JSON.stringify(manifest.checksum_covers) ===
    JSON.stringify(["recipes.json", "labels.json", "nutrients_zh.json"]),
  "checksum_covers 顺序错误",
);
const first = await checksumOverHttp(manifest);
assert(
  first.digest === manifest.checksum,
  "HTTP 字节重算的校验和不符！重算 " + first.digest + " != manifest " + manifest.checksum,
);
steps.push("checksum_over_http_bytes");

// 8b. 路径两种写法：契约 §4.3 的 name 不带扩展名，App 端实测就是去掉 .json 再请求。
{
  const withExt = await raw(PACK + "/files/recipes.json");
  const withoutExt = await raw(PACK + "/files/recipes");
  assert(
    withExt.equals(withoutExt),
    "/files/recipes 与 /files/recipes.json 必须返回完全相同的字节",
  );
  const bogus = await fetch(base + PACK + "/files/bogus");
  assert(bogus.status === 404, "未知文件名应 404，实际 " + bogus.status);
  assert(
    typeof manifest.size_bytes === "number" && manifest.size_bytes > 0,
    "manifest.size_bytes 应为正数",
  );
  steps.push("pack_path_both_forms");
}

// 9. 内容包结构（App 端 loader 会做同样的检查）
const recipesJson = JSON.parse(first.files[0].toString("utf8"));
assert(Array.isArray(recipesJson), "recipes.json 顶层必须是数组");
assert(recipesJson.length === manifest.recipe_count, "recipes 条数必须等于 recipe_count");
for (const r of recipesJson) {
  assert(r.content_version === release.version, "content_version 应等于发布版本");
  assert(r.label_ids.length === r.label_count, "label_count 必须等于 label_ids 长度");
}
const labelsJson = JSON.parse(first.files[1].toString("utf8"));
const soup = labelsJson.labels.find((l) => l.tag_id === "is_soup");
assert(soup && soup.recipe_count === 1, "is_soup 的 recipe_count 应为 1");
assert(soup.zh === "汤" && soup.sort_order === 100, "标签字段映射错误");
const dairyFree = labelsJson.labels.find((l) => l.tag_id === "is_dairy_free");
assert(dairyFree.polarity === "exclusion", "polarity 应为 exclusion");
assert(typeof dairyFree.in_source_filter === "boolean", "in_source_filter 应为布尔");
const nutrientsJson = JSON.parse(first.files[2].toString("utf8"));
assert(
  JSON.stringify(nutrientsJson.default_keys) === JSON.stringify(["Energy"]),
  "default_keys 错误",
);
const energy = nutrientsJson.items.find((i) => i.key === "Energy");
assert(energy.count === 1 && energy.coverage === 1, "Energy 覆盖应为 1/1");
const protein = nutrientsJson.items.find((i) => i.key === "Protein");
assert(protein.count === 0 && protein.coverage === 0, "Protein 覆盖应为 0");
steps.push("pack_structure");

// 10. 投稿 → 审核通过并发布 → 新版本的包应包含它
const sub = await req("POST", "/api/v1/recipe-submissions", {
  token: access,
  body: mk("投稿食谱", ["is_soup"]),
});
assert(sub.status === "pending", "投稿应为 pending");
const reviewed = await req("POST", "/api/v1/recipe-content/submissions/" + sub.id + "/review", {
  token: access,
  body: { action: "approve", publish: true, note: "e2e 审核" },
});
assert(reviewed.submission.status === "approved", "审核后应为 approved");
assert(reviewed.recipe.status === "published", "publish=true 应落 published");
assert(reviewed.release && reviewed.release.version, "publish=true 应产生新版本");
const manifest2 = await req("GET", PACK + "/manifest");
assert(manifest2.version === reviewed.release.version, "manifest 应指向新版本");
assert(manifest2.recipe_count === 2, "新版本应含 2 条，实际 " + manifest2.recipe_count);
const second = await checksumOverHttp(manifest2);
assert(second.digest === manifest2.checksum, "新版本的 HTTP 字节校验和不符");
const recipes2 = JSON.parse(second.files[0].toString("utf8"));
assert(recipes2.length === 2, "新版本 recipes 应为 2 条");
steps.push("submission_review_publish");

// 11. 重复审核必须被拒
{
  const res = await fetch(base + "/api/v1/recipe-content/submissions/" + sub.id + "/review", {
    method: "POST",
    headers: { "content-type": "application/json", authorization: "Bearer " + access },
    body: JSON.stringify({ action: "approve" }),
  });
  assert(res.status === 400, "重复审核应 400，实际 " + res.status);
  steps.push("duplicate_review_400");
}

// 12. 删除语义：已发布过的转 archived
{
  const del = await req("DELETE", "/api/v1/recipe-content/recipes/" + a.id, { token: access });
  assert(del.deleted === false && del.archived === true, "已发布过的食谱删除应转 archived");
  steps.push("delete_archived");
}

console.log("M-28 全栈 e2e：全部通过");
for (const s of steps) console.log("  ✓ " + s);
