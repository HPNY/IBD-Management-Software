# -*- coding: utf-8 -*-
import json, csv

recipes = json.load(open("output/recipes_zh.json", encoding="utf-8"))["recipes"]
labels = list(csv.DictReader(open("output/labels.csv", encoding="utf-8-sig")))

slim = [{
    "i": r["id"], "n": r["name_zh"], "en": r["name_en"], "u": r["url"],
    "t": r["total_minutes"], "s": r["servings"], "img": r["image"],
    "note": r["notes_zh"], "lb": r["label_ids"],
    "ing": [x.get("text_zh") or x["text"] for x in r["ingredients"]],
    "st": r["steps_zh"],
} for r in recipes]

groups = []
for l in labels:
    g = l["category_id"]
    if not groups or groups[-1]["id"] != g:
        groups.append({"id": g, "zh": l["category_zh"], "en": l["category_en"], "tags": []})
    groups[-1]["tags"].append({"id": l["tag_id"], "zh": l["label_zh"], "en": l["label_en"], "c": int(l["recipe_count"])})

payload = json.dumps({"recipes": slim, "groups": groups}, ensure_ascii=False, separators=(",", ":"))

HTML = r"""<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<title>Gut Friendly Recipes 中文食谱库</title>
<style>
*{box-sizing:border-box;margin:0;padding:0}
:root{--bg:#f6f7f9;--card:#fff;--line:#e3e6ea;--txt:#1f2937;--mut:#6b7280;--acc:#1f4e79}
body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","Microsoft YaHei",sans-serif;background:var(--bg);color:var(--txt);font-size:14px}
header{background:var(--acc);color:#fff;padding:18px 24px;position:sticky;top:0;z-index:20;box-shadow:0 2px 8px rgba(0,0,0,.12)}
header h1{font-size:19px;font-weight:600}
header .sub{font-size:12px;opacity:.82;margin-top:4px}
.wrap{display:flex;align-items:flex-start}
aside{width:296px;flex:0 0 296px;background:var(--card);border-right:1px solid var(--line);padding:16px;max-height:calc(100vh - 78px);overflow-y:auto;position:sticky;top:78px}
main{flex:1;padding:18px 22px;min-width:0}
.grp{margin-bottom:14px}
.grp>h3{font-size:12.5px;font-weight:600;color:var(--mut);letter-spacing:.4px;margin-bottom:7px;display:flex;justify-content:space-between}
.grp>h3 span{font-weight:400;letter-spacing:0}
.chips{display:flex;flex-wrap:wrap;gap:5px}
.chip{font-size:12px;padding:4px 9px;border:1px solid var(--line);border-radius:14px;background:#fff;cursor:pointer;user-select:none;transition:.12s;line-height:1.5}
.chip:hover{border-color:var(--acc);color:var(--acc)}
.chip.on{background:var(--acc);border-color:var(--acc);color:#fff}
.chip i{font-style:normal;opacity:.6;font-size:10.5px;margin-left:3px}
input[type=search],select{width:100%;padding:9px 12px;border:1px solid var(--line);border-radius:8px;font-size:13.5px;font-family:inherit;background:#fff}
input[type=search]:focus,select:focus{outline:none;border-color:var(--acc)}
.bar{display:flex;gap:10px;margin-bottom:14px;flex-wrap:wrap}
.bar>*{flex:1;min-width:160px}
.bar>select{flex:0 0 165px;min-width:0}
.meta{display:flex;justify-content:space-between;align-items:center;font-size:13px;color:var(--mut);margin-bottom:12px}
.meta b{color:var(--acc);font-size:15px}
.clear{color:var(--acc);cursor:pointer;font-size:12.5px;text-decoration:underline}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(268px,1fr));gap:14px}
.card{background:var(--card);border:1px solid var(--line);border-radius:10px;overflow:hidden;cursor:pointer;transition:.15s;display:flex;flex-direction:column}
.card:hover{box-shadow:0 4px 16px rgba(0,0,0,.1);transform:translateY(-2px)}
.thumb{width:100%;height:158px;object-fit:cover;background:#eef1f4;display:block}
.body{padding:11px 13px;flex:1;display:flex;flex-direction:column;gap:7px}
.name{font-size:14.5px;font-weight:600;line-height:1.35}
.en{font-size:11px;color:#9aa4b2;line-height:1.3}
.facts{font-size:11.5px;color:var(--mut);display:flex;gap:12px}
.tags{display:flex;flex-wrap:wrap;gap:3px;max-height:42px;overflow:hidden}
.tag{font-size:10.5px;background:#eef2f7;color:#44576e;padding:2px 6px;border-radius:3px}
.empty{text-align:center;color:var(--mut);padding:60px 0;font-size:15px}
.modal{position:fixed;inset:0;background:rgba(0,0,0,.5);display:none;z-index:50;overflow-y:auto;padding:40px 20px}
.modal.on{display:block}
.dlg{background:#fff;max-width:820px;margin:0 auto;border-radius:12px;padding:24px 28px;position:relative}
.dlg h2{font-size:20px;margin-bottom:4px;padding-right:30px}
.dlg .en2{font-size:12.5px;color:var(--mut);margin-bottom:8px}
.dlg .lnk{font-size:12px;color:var(--acc);word-break:break-all;display:block;margin-bottom:12px}
.x{position:absolute;top:14px;right:18px;font-size:26px;cursor:pointer;color:var(--mut);line-height:1}
.sec{font-size:13px;font-weight:600;margin:16px 0 8px;color:var(--acc);border-bottom:2px solid #eef2f7;padding-bottom:5px}
.dlg ul,.dlg ol{padding-left:20px}
.dlg li{margin-bottom:6px;line-height:1.65;font-size:13.5px}
.dlg li em{display:block;font-style:normal;color:#9aa4b2;font-size:11.5px;line-height:1.45;margin-top:2px}
.dlg .alltags{display:flex;flex-wrap:wrap;gap:4px;margin-top:6px}
@media(max-width:820px){.wrap{flex-direction:column}aside{width:100%;flex:none;position:static;max-height:none;border-right:none;border-bottom:1px solid var(--line)}}
</style>
</head>
<body>
<header>
  <h1>Gut Friendly Recipes · 中文食谱库</h1>
  <div class="sub" id="sub"></div>
</header>
<div class="wrap">
  <aside>
    <div class="bar" style="margin-bottom:16px">
      <input type="search" id="q" placeholder="搜索菜名（中文/英文）…">
    </div>
    <div id="groups"></div>
  </aside>
  <main>
    <div class="bar">
      <select id="mode">
        <option value="and">标签匹配：全部满足 (AND)</option>
        <option value="or">标签匹配：任一满足 (OR)</option>
      </select>
      <select id="sort">
        <option value="name">排序：默认</option>
        <option value="time">排序：时长 短→长</option>
        <option value="serv">排序：份数 多→少</option>
        <option value="labels">排序：标签数 多→少</option>
      </select>
      <select id="maxmin">
        <option value="0">时长：不限</option>
        <option value="15">15 分钟以内</option>
        <option value="30">30 分钟以内</option>
        <option value="45">45 分钟以内</option>
        <option value="60">1 小时以内</option>
      </select>
    </div>
    <div class="meta">
      <div>共 <b id="cnt">0</b> 道食谱 <span id="sel"></span></div>
      <div class="clear" id="clear">清除全部筛选</div>
    </div>
    <div class="grid" id="grid"></div>
  </main>
</div>
<div class="modal" id="modal"><div class="dlg" id="dlg"></div></div>
<script>
const DATA = __PAYLOAD__;
const R = DATA.recipes, G = DATA.groups;
const allTags = {}; G.forEach(g => g.tags.forEach(t => allTags[t.id] = t));
let sel = new Set();

document.getElementById("sub").textContent =
  R.length + " 道食谱 · " + G.length + " 个标签分类 · " + Object.keys(allTags).length + " 个标签 · 数据源 crohnscolitisfoundation.org（机器翻译）";

const gbox = document.getElementById("groups");
G.forEach(g => {
  const d = document.createElement("div");
  d.className = "grp";
  d.innerHTML = "<h3>" + g.zh + "<span>" + g.tags.length + " 项</span></h3><div class='chips'></div>";
  const c = d.querySelector(".chips");
  g.tags.forEach(t => {
    const e = document.createElement("div");
    e.className = "chip"; e.dataset.id = t.id;
    e.innerHTML = t.zh + "<i>" + t.c + "</i>";
    e.onclick = () => { sel.has(t.id) ? sel.delete(t.id) : sel.add(t.id); e.classList.toggle("on"); render(); };
    c.appendChild(e);
  });
  gbox.appendChild(d);
});

function render() {
  const q = document.getElementById("q").value.trim().toLowerCase();
  const mode = document.getElementById("mode").value;
  const sort = document.getElementById("sort").value;
  const maxmin = +document.getElementById("maxmin").value;

  let out = R.filter(r => {
    if (q && !(r.n.toLowerCase().includes(q) || (r.en || "").toLowerCase().includes(q))) return false;
    if (maxmin && (!r.t || r.t > maxmin)) return false;
    if (!sel.size) return true;
    const hit = [...sel].filter(t => r.lb.includes(t)).length;
    return mode === "and" ? hit === sel.size : hit > 0;
  });

  if (sort === "time") out.sort((a, b) => (a.t == null ? 1e9 : a.t) - (b.t == null ? 1e9 : b.t));
  else if (sort === "serv") out.sort((a, b) => (b.s || 0) - (a.s || 0));
  else if (sort === "labels") out.sort((a, b) => b.lb.length - a.lb.length);
  else out.sort((a, b) => a.n.localeCompare(b.n, "zh"));

  document.getElementById("cnt").textContent = out.length;
  document.getElementById("sel").textContent = sel.size ? "· 已选 " + sel.size + " 个标签" : "";

  const grid = document.getElementById("grid");
  if (!out.length) { grid.innerHTML = "<div class='empty' style='grid-column:1/-1'>没有符合条件的食谱，试试减少标签</div>"; return; }

  grid.innerHTML = out.map(r => {
    const tags = r.lb.slice(0, 8).map(t => "<span class='tag'>" + (allTags[t] ? allTags[t].zh : t) + "</span>").join("");
    return "<div class='card' data-id='" + r.i + "'>" +
      "<img class='thumb' loading='lazy' src='" + (r.img || "") + "' onerror=\"this.style.visibility='hidden'\">" +
      "<div class='body'><div class='name'>" + r.n + "</div><div class='en'>" + (r.en || "") + "</div>" +
      "<div class='facts'><span>" + (r.t ? r.t + " 分钟" : "时长未知") + "</span><span>" + (r.s == null ? "-" : r.s) + " 份</span><span>" + r.lb.length + " 个标签</span></div>" +
      "<div class='tags'>" + tags + "</div></div></div>";
  }).join("");

  grid.querySelectorAll(".card").forEach(c => c.onclick = () => openR(c.dataset.id));
}

function openR(id) {
  const r = R.find(x => x.i === id);
  const tags = r.lb.map(t => "<span class='tag'>" + (allTags[t] ? allTags[t].zh : t) + "</span>").join("");
  document.getElementById("dlg").innerHTML =
    "<div class='x' onclick='closeM()'>×</div>" +
    "<h2>" + r.n + "</h2>" +
    "<div class='en2'>" + (r.en || "") + "</div>" +
    "<a class='lnk' href='" + r.u + "' target='_blank'>查看官网原文 ↗</a>" +
    "<div class='facts' style='font-size:12.5px;gap:20px;margin-bottom:6px'><span>⏱ " + (r.t ? r.t + " 分钟" : "时长未知") + "</span><span>🍽 " + (r.s == null ? "-" : r.s) + " 份</span><span>🏷 " + r.lb.length + " 个标签</span></div>" +
    "<div class='alltags'>" + tags + "</div>" +
    (r.note ? "<div class='sec'>备注</div><div style='font-size:13.5px;line-height:1.6'>" + r.note + "</div>" : "") +
    "<div class='sec'>配料（" + r.ing.length + "）</div><ul>" + r.ing.map(i => "<li>" + i + "</li>").join("") + "</ul>" +
    "<div class='sec'>做法（" + r.st.length + " 步）</div><ol>" + r.st.map(s => "<li>" + s + "</li>").join("") + "</ol>";
  document.getElementById("modal").classList.add("on");
  document.body.style.overflow = "hidden";
}
function closeM() { document.getElementById("modal").classList.remove("on"); document.body.style.overflow = ""; }
document.getElementById("modal").onclick = e => { if (e.target.id === "modal") closeM(); };
document.addEventListener("keydown", e => { if (e.key === "Escape") closeM(); });

["q", "mode", "sort", "maxmin"].forEach(id => {
  const el = document.getElementById(id);
  el.addEventListener(id === "q" ? "input" : "change", render);
});
document.getElementById("clear").onclick = () => {
  sel.clear();
  document.querySelectorAll(".chip.on").forEach(c => c.classList.remove("on"));
  document.getElementById("q").value = "";
  document.getElementById("maxmin").value = "0";
  render();
};
render();
</script>
</body>
</html>
"""

html = HTML.replace("__PAYLOAD__", payload)
open("output/食谱筛选器_中文版.html", "w", encoding="utf-8").write(html)
print("html KB:", round(len(html.encode("utf-8")) / 1024, 1))
