# -*- coding: utf-8 -*-
import csv, os
from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Alignment
from openpyxl.utils import get_column_letter

D = "docs/recipe-library/"
P = D + "M27-食谱字典库需求模块-v3.0.md"
doc = open(P, encoding="utf-8").read()
rev = open(D + ".p3c.tmp", encoding="utf-8").read().rstrip()
assert "PLACEHOLDER_REVIEW_3" in doc
doc = doc.replace("PLACEHOLDER_REVIEW_3", rev, 1)
open(P, "w", encoding="utf-8").write(doc)

# ---------- 重建 CSV / xlsx（11 个功能点） ----------
FP = [
 ("M-27.1","内容包与离线存储","D","P0","M1","文字内容随 App 内置，版本化、可增量更新","断网可看全部 535 道；checksum 覆盖内容文件；损坏可自愈；包体不超过 4.5 MB","无","未开始","5.1"),
 ("M-27.2","标签字典与分类结构","D","P0","M1","6 类 53 标签，含中英名、白话说明、覆盖数、排序","6 类标题全部可见且可折叠；排除类说明必填；计数与实际一致","M-27.1","未开始","5.2"),
 ("M-27.3","食谱列表与浏览","U","P0","M1","列表 + 分类入口，含「标签整理中」「时长未知」态","535 条滚动无白屏；4 道无标签有角标；大字体卡片降级","M-27.1","未开始","5.3"),
 ("M-27.4","标签筛选","U","P0","M2","类内 OR、类间 AND，可切全局 OR，实时显示结果数","结果数正确；0 结果给可执行放宽方案；OR 与 AND 数字一致","M-27.2","未开始","5.4"),
 ("M-27.5","搜索","U","P0","M2","名称与配料子串搜索，支持中英文","命中香蕉与黄油；多词 AND；ají 可命中（大小写不敏感）","M-27.1","未开始","5.5"),
 ("M-27.6","食谱详情","U","P0","M1","配料、步骤、营养、备注、来源、原文链接","营养 12 项默认展示 + 15 项折叠；富文本白名单；纯文本按换行；免责底部常驻","M-27.1","未开始","5.6"),
 ("M-27.7","同标签相关食谱","U","P1","M3","详情页底部「带同样标签的菜」，6 道","并列按中文名排序；至少 1 个共同标签；输出可复现","M-27.6","未开始","5.7"),
 ("M-27.8","合规署名与免责","Q","P0","M1","来源、提供方、免责声明与关于页","8 道无来源显示待补充；详情底部常驻免责；关于页读 manifest","无","未开始","6.1/6.2"),
 ("M-27.9","数据质量与内容更新","Q","P1","M3","内容包升级、缺陷留档、补标队列","发版前标签覆盖 ≥99%；附录 B 14 条逐项登记","M-27.1","未开始","6.3"),
 ("M-27.10","打印与分享","U","P2","M3","生成可打印食谱卡、分享","打印件含来源与免责；分享不带任何用户标识","M-27.6","未开始","5.7"),
 ("M-27.11","标签一致性提示","U","P0","M1","对标签与配料明显冲突的食谱给静态提示角标","5 道已核验冲突全部命中；罗望子酱不误判；结果数不因提示减少","M-27.1","未开始","5.8"),
]
with open(D + "M27-功能点清单-v3.0.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["编号","功能点","层","优先级","里程碑","一句话描述","验收要点","依赖","状态","详细需求章节"])
    for r in FP: w.writerow(list(r))

DD = [
 ("content_bundle","version / checksum / recipe_count / min_app_version / published_at","TEXT PK","是","version 含构建号；checksum 覆盖内容文件，manifest 由包级哈希保护","新增"),
 ("recipe","id","TEXT PK","是","官网食谱 ID","id"),
 ("recipe","name_zh / name_en","TEXT","是","中英名（源字段 name_en 与英文包 name）","name_zh / name_en"),
 ("recipe","slug / source_url","TEXT","是","URL 别名与官网原文链接","slug / url"),
 ("recipe","servings","REAL","是","份数 1 至 40；不做换算，照录并标「共 N 份」","servings"),
 ("recipe","total_minutes","INTEGER","否","总时长；超过 1 天显示「超过 1 天」","total_minutes"),
 ("recipe","image_url / image_local","TEXT","否","外链与本地缓存路径（策略待 C-03）","image / 新增"),
 ("recipe","source_name / provider","TEXT","否","来源与提供方；8 道为空需降级","source / provider"),
 ("recipe","notes_html / notes_zh","TEXT","否","备注（约 119 道富文本 / 172 道纯文本）","notes_en / notes_zh"),
 ("recipe","label_count","INTEGER","是","冗余计数，用于「标签整理中」判定","label_count"),
 ("recipe","conflict_flags","TEXT","否","标签与配料冲突标记：tag_id / evidence / level","新增（M-27.11）"),
 ("recipe","content_version","TEXT","是","所属内容包版本","新增"),
 ("label_category","category_id / category_zh / category_en / sort_order","TEXT PK","是","6 类分类字典","新增"),
 ("label","tag_id","TEXT PK","是","稳定标签 ID","labels.csv: tag_id"),
 ("label","category_id / label_zh / label_en","TEXT","是","分类与中英展示名","labels.csv"),
 ("label","explainer_zh","TEXT","否","白话说明；排除类与特殊场景类必填","新增"),
 ("label","polarity","TEXT","是","positive / exclusion，仅影响提示语措辞","新增"),
 ("label","recipe_count / sort_order / in_source_filter","INTEGER","是","覆盖数、类内顺序、官网是否展示","labels.csv"),
 ("recipe_label","recipe_id + tag_id","TEXT PK(复合)","是","食谱与标签多对多","recipes.label_ids"),
 ("ingredient","recipe_id / seq","TEXT+INT","是","所属食谱与原文序号","ingredients"),
 ("ingredient","raw_en / raw_zh","TEXT","是","配料原文（源字段 text / text_zh）","text / text_zh"),
 ("ingredient","quantity / unit_raw / grams","REAL/TEXT/REAL","否","数量、原始单位、克数；quantity=0 表未计量，仅展示不归一","quantity / unit / grams"),
 ("step","recipe_id + seq / text_zh / text_en","TEXT+INT","是","步骤序号与中英内容一一对应","steps_zh / steps_en"),
 ("nutrient","recipe_id + nutrient_key / label_zh / value / unit / per","TEXT PK(复合)","是","每份营养；label_zh 由内容包 nutrients_zh.json 提供","nutrients_per_serving"),
 ("nutrients_zh","nutrient_key / label_zh","TEXT PK","是","27 项营养的中文名映射（源数据只有英文 key）","新增"),
]
with open(D + "M27-数据字典-v3.0.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["表名","字段","类型","必填","说明","实采映射"])
    for r in DD: w.writerow(list(r))

DF = [
 ("DF-01","4 道","标签","无任何标签，不出现在任何标签筛选中","列表角标「标签整理中」，M1 前补标","P0"),
 ("DF-02","8 道","来源","source 为空","显示「来源待补充」，M1 前补标","P0"),
 ("DF-03","5 道","标签一致性","标签与配料明确冲突（3 甲壳类 / 1 麸质 / 1 坚果）","M-27.11 静态提示角标","P0"),
 ("DF-04","36 道","标签语义","标「无乳糖」但含黄油/帕玛森/酸奶","说明区分乳糖与乳制品；M-27.11 单独判定","P0"),
 ("DF-05","80 道","时长","total_minutes 为空","显示「时长未知」，排序置底","P1"),
 ("DF-06","756 条","配料单位","unit 为字面量 <unit>","如实展示原文，不做换算","P1"),
 ("DF-07","485 条","配料单位","unit 为 null","如实展示原文","P1"),
 ("DF-08","374 条","配料数量","quantity = 0（适量/少许）","按原文展示，不显示 0","P1"),
 ("DF-09","535 张","图片","图片总量与缓存命中率未实测","上线前抽样 50 条实测","P1"),
 ("DF-10","2,927 种","配料","配料短语未结构化","只做子串搜索，不做食材聚合","P2"),
 ("DF-11","21 行","配料单位","unit 字段误填食物名词（melon/lobster 等）","如实展示，不做单位归一","P2"),
 ("DF-12","1 道","总时长","3,070 分钟（油封鸭）","超过 1 天显示「超过 1 天」","P2"),
 ("DF-13","87 道","标签","CDED phase1/2/3 完全共现","只提供 is_cded，不提供 phase 筛选","P2"),
 ("DF-14","若干","文本","菜名截断、步骤写 2025 minutes 等","如实展示并登记待修","P2"),
]
with open(D + "M27-数据缺陷清单-v3.0.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["编号","范围","问题类型","具体表现","字典侧处理","优先级"])
    for r in DF: w.writerow(list(r))

HEAD_FILL = PatternFill("solid", fgColor="1F4E79")
HEAD_FONT = Font(color="FFFFFF", bold=True, size=10)
PRI_FILL = {"P0": "F8CBAD", "P1": "FFE699", "P2": "E2EFDA"}
LAYER_FILL = {"D": "DDEBF7", "U": "E2EFDA", "Q": "FCE4D6"}
def read_csv(p): return list(csv.reader(open(p, encoding="utf-8-sig")))
def fill(ws, rows, widths, pri=None, layer=None):
    for r in rows: ws.append(r)
    for c in range(1, len(rows[0]) + 1):
        cell = ws.cell(row=1, column=c); cell.fill = HEAD_FILL; cell.font = HEAD_FONT
        cell.alignment = Alignment(vertical="center", wrap_text=True)
    ws.freeze_panes = "A2"; ws.row_dimensions[1].height = 28
    for i, wd in enumerate(widths, start=1): ws.column_dimensions[get_column_letter(i)].width = wd
    ws.auto_filter.ref = "A1:" + get_column_letter(len(rows[0])) + str(ws.max_row)
    for row in ws.iter_rows(min_row=2, max_row=ws.max_row):
        for cell in row:
            cell.font = Font(size=10); cell.alignment = Alignment(vertical="top", wrap_text=True)
        if pri and row[pri-1].value in PRI_FILL: row[pri-1].fill = PatternFill("solid", fgColor=PRI_FILL[row[pri-1].value])
        if layer and row[layer-1].value in LAYER_FILL: row[layer-1].fill = PatternFill("solid", fgColor=LAYER_FILL[row[layer-1].value])

wb = Workbook()
ws1 = wb.active; ws1.title = "功能点清单"
fill(ws1, read_csv(D + "M27-功能点清单-v3.0.csv"), [11, 22, 6, 8, 8, 40, 50, 12, 10, 16], 4, 3)
ws2 = wb.create_sheet("数据字典")
fill(ws2, read_csv(D + "M27-数据字典-v3.0.csv"), [18, 46, 18, 8, 48, 26])
ws3 = wb.create_sheet("数据缺陷清单")
fill(ws3, read_csv(D + "M27-数据缺陷清单-v3.0.csv"), [10, 12, 14, 48, 40, 8], 6)
wb.save(D + "M27-需求跟踪表-v3.0.xlsx")

print("功能点:", len(FP), "| 字典:", len(DD), "| 缺陷:", len(DF))
print("文档行数:", doc.count(chr(10)), "| 字数:", len(doc))
