# -*- coding: utf-8 -*-
import csv, os
os.makedirs("docs/recipe-library", exist_ok=True)

# ---------- 1. 功能点清单 ----------
FP = [
 ("M-27.1","内容包与离线存储","D","P0","M1","App","食谱数据随 App 内置，版本化、可增量更新","断网可浏览全部 535 道；checksum 失败拒绝加载；图片 LRU 缓存 300MB","无","未开始","5.1"),
 ("M-27.2","食材词典与配料结构化","D","P0","M2","后台","4,056 条配料归一为食材实体 + 标准单位 + 克数","实体解析率 ≥95%；单位归一率 100%；原文不可改写","M-27.1","未开始","5.2"),
 ("M-27.3","标签与配料一致性校验","Q","P1","M3","后台与App提示","用食材实体反向验证排除标签，矛盾时取保守侧并提示","每道含排除标签的食谱均有校验结果；矛盾项全部标记","M-27.2","未开始","5.6/7.2"),
 ("M-27.4","食谱列表与搜索","U","P0","M1","App","列表 + 关键词搜索，含空态与无时长态","535 条可滚动无白屏；搜索中文/英文/食材命中；缺失态有明确展示","M-27.1","未开始","5.3"),
 ("M-27.5","标签组合筛选","U","P0","M2","App","6 类 53 标签，类内 OR、类间 AND，可切全局 OR","组合结果正确；0 结果给放宽建议；结果数单调性成立","M-27.1","未开始","5.4"),
 ("M-27.6","食谱详情","U","P0","M1","App","配料按份数换算、步骤、营养、备注、原文跳转","份数换算正确；HTML 白名单生效；缺失项不显示而非显示 0","M-27.1","未开始","5.5"),
 ("M-27.7","饮食档案与约束筛选","U","P0","M2","App","患者自报状态转约束并自动套用，可解释原因","档案生成约束正确；硬约束不可绕过；结果可解释","M-27.5","未开始","5.6"),
 ("M-27.8","收藏与想吃清单","U","P1","M3","App","收藏与分组，快速回访","收藏可增删；收藏项离线可读；内容包升级后不丢收藏","M-27.6","未开始","3.2"),
 ("M-27.9","周菜单","U","P1","M3","App","7 日三餐排布，套用约束自动推荐填充","可增删调整；套用约束后不出现冲突食谱；可标记已做","M-27.7","未开始","3.2"),
 ("M-27.10","采购清单生成","U","P1","M4","App","由周菜单汇总食材与用量，按分区排序","仅汇总有克数的配料；可勾选；可导出","M-27.2","未开始","3.2"),
 ("M-27.11","营养汇总","U","P1","M4","App","单日/单餐营养合计与占比（按份归一）","仅统计覆盖充分的营养项；缺失项不显示；口径标注每份","M-27.6","未开始","3.2"),
 ("M-27.12","与 M-17 的双向联动","U","P1","M3","App","从食谱记账到饮食记录；从症状反查吃过什么","记账含 recipe_id 与份数；反查可命中；关联分析样本 ≥5 才展示","M-17","未开始","6.1"),
 ("M-27.13","非医疗声明与合规呈现","Q","P0","M1","App","每处结论带免责声明，来源可溯","食谱页常驻声明；详情营养与备注区各有提示；无禁止词","无","未开始","5.7"),
 ("M-27.14","标签缺口与补标队列","Q","P2","M5","后台","4 道无标签与源数据错误清单，内部补标与复核","4 道补齐后标签覆盖 100%；缺陷清单逐项闭环","M-27.1","未开始","附录B"),
 ("M-27.15","分享、打印与导出","U","P2","M4","App","生成可打印食谱卡、导出采购清单","导出含免责声明；格式与既有约定一致","M-27.8","未开始","3.2"),
 ("M-27.16","内容更新与版权署名","Q","P0","M5","App与后台","内容包升级策略 + 强制署名与赞助方披露","manifest 三项齐全；关于页有署名；支持回滚","无","未开始","5.8"),
]
with open("docs/recipe-library/M27-功能点清单-v0.1.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["编号","功能点","层","优先级","里程碑","端","一句话描述","验收要点","依赖","状态","详细需求章节"])
    for r in FP:
        w.writerow(list(r))

# ---------- 2. 数据字典 ----------
DD = [
 ("recipe","id","TEXT PK","是","官网食谱 ID，稳定不变","id"),
 ("recipe","name_zh","TEXT","是","中文名，唯一展示名","name_zh"),
 ("recipe","name_en","TEXT","是","英文原名，用于对照与回溯","name_en"),
 ("recipe","slug","TEXT","是","URL 别名","slug"),
 ("recipe","source_url","TEXT","是","官网原文链接","url"),
 ("recipe","servings","REAL","是","基准份数 1-12","servings"),
 ("recipe","total_minutes","INTEGER","否","总时长，可为空","total_minutes"),
 ("recipe","image_url","TEXT","否","图片外链","image"),
 ("recipe","image_local","TEXT","否","本地缓存路径","新增"),
 ("recipe","source_name","TEXT","否","数据来源","source"),
 ("recipe","provider","TEXT","否","提供方","provider"),
 ("recipe","notes_html","TEXT","否","原始备注含 HTML","notes_en"),
 ("recipe","notes_zh","TEXT","否","中文备注含 HTML，需白名单渲染","notes_zh"),
 ("recipe","label_count","INTEGER","是","冗余计数，用于排序","label_count"),
 ("recipe","content_version","TEXT","是","所属内容包版本","新增"),
 ("recipe","updated_at","TEXT","是","更新时间","updated_at"),
 ("label","tag_id","TEXT PK","是","稳定标签 ID","labels.csv: tag_id"),
 ("label","category_id","TEXT FK","是","指向 label_category","labels.csv: category_id"),
 ("label","label_zh","TEXT","是","中文展示名","labels.csv: label_zh"),
 ("label","label_en","TEXT","是","英文原名","labels.csv: label_en"),
 ("label","polarity","TEXT","是","positive / exclusion","新增"),
 ("label","is_hard_constraint","INTEGER","是","可否作过敏原硬约束","新增"),
 ("label","show_in_filter","INTEGER","是","官网是否展示","labels.csv: in_site_filter"),
 ("label","sort_order","INTEGER","否","展示顺序","labels.csv: sorting_order"),
 ("label","recipe_count","INTEGER","是","覆盖食谱数","labels.csv: recipe_count"),
 ("recipe_label","recipe_id + tag_id","TEXT PK(复合)","是","食谱与标签多对多","recipes.label_ids"),
 ("ingredient","recipe_id","TEXT FK","是","所属食谱","ingredients.recipe_id"),
 ("ingredient","seq","INTEGER","是","配料序号，保持原文顺序","新增"),
 ("ingredient","raw_en","TEXT","是","英文原文，永不修改","text"),
 ("ingredient","raw_zh","TEXT","是","中文原文","text_zh"),
 ("ingredient","quantity","REAL","否","归一数量","quantity"),
 ("ingredient","unit_raw","TEXT","否","原始单位含异常值","unit"),
 ("ingredient","unit_std","TEXT","否","标准单位 7 值之一","新增"),
 ("ingredient","grams","REAL","否","克数（重量类）","grams"),
 ("ingredient","entity_id","TEXT FK","否","归一食材实体","新增"),
 ("ingredient","parse_confidence","REAL","是","解析置信度 0-1","新增"),
 ("ingredient_entity","id","TEXT PK","是","稳定实体 ID","新增"),
 ("ingredient_entity","name_zh / name_en","TEXT","是","标准名","新增"),
 ("ingredient_entity","aliases","TEXT","否","别名与变体 JSON 数组","新增"),
 ("ingredient_entity","category","TEXT","是","食材大类","新增"),
 ("ingredient_entity","allergens","TEXT","否","关联过敏原标签 ID 数组","新增"),
 ("ingredient_entity","is_trigger_candidate","INTEGER","是","常见触发食材候选","新增"),
 ("step","recipe_id + seq","TEXT+INT","是","步骤序号与内容一一对应","steps_zh / steps_en"),
 ("nutrient","recipe_id + nutrient_key","TEXT PK(复合)","是","每份营养值与单位","nutrients_per_serving"),
 ("user_diet_profile","user_id","TEXT PK","是","本地用户标识","新增"),
 ("user_diet_profile","phase","TEXT","否","flare / remission / unknown","新增"),
 ("user_diet_profile","has_stricture","INTEGER","否","是否有肠道狭窄","新增"),
 ("user_diet_profile","allergen_tags","TEXT","否","过敏原标签 ID 数组","新增"),
 ("profile_constraint","profile_id + tag_id","TEXT PK(复合)","是","约束项与模式","新增"),
 ("favorite","user_id + recipe_id","TEXT PK(复合)","是","收藏与分组","新增"),
 ("meal_plan","id","TEXT PK","是","周菜单主表","新增"),
 ("meal_plan_slot","plan_id + day + meal_type","TEXT PK(复合)","是","排布格子与状态","新增"),
 ("grocery_list","id","TEXT PK","是","采购清单项","新增"),
 ("content_bundle","version","TEXT PK","是","内容包版本与校验","新增"),
]
with open("docs/recipe-library/M27-数据字典-v0.1.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["表名","字段","类型","必填","说明","实采映射"])
    for r in DD:
        w.writerow(list(r))

# ---------- 3. 数据缺陷清单 ----------
DF = [
 ("DF-01","453627809","菜名","截断为 Skillet Shrimp and Tomatoes Wit","展示不完整","补全为 With Feta","P1"),
 ("DF-02","801998902","步骤","simmer for 2025 minutes","执行误导","核对原文，疑为 20-25 分钟","P1"),
 ("DF-03","162386197","配料",".15 tsp salt 小数点前缺 0","数量歧义","规范为 0.15","P2"),
 ("DF-04","724182149","配料/备注",".15 tsp salt；备注写 peel potatoes 但主料是红薯","内容矛盾","需人工核对","P1"),
 ("DF-05","352274945","步骤","虾被重复添加两次","执行重复","核对原文","P1"),
 ("DF-06","178266982","配料","同一句糙米文本重复两遍","配料冗余","去重","P2"),
 ("DF-07","875685173","步骤","220F / 105C 温度换算可疑","执行误导","核对原文","P2"),
 ("DF-08","4316113523139234303","标签","无任何标签","筛选缺失","人工补标","P1"),
 ("DF-09","1597053533992914421","标签","无任何标签","筛选缺失","人工补标","P1"),
 ("DF-10","3961579116968900639","标签","无任何标签","筛选缺失","人工补标","P1"),
 ("DF-11","664081111551504454","标签","无任何标签","筛选缺失","人工补标","P1"),
 ("DF-12","6104808","步骤","含软连字符 U+00AD","显示异常","清洗","P2"),
 ("DF-13","997955951","步骤","分数用 U+2044 斜线","显示不一致","统一写法","P2"),
 ("DF-14","819776140","步骤","破折号为 U+0096 控制符","显示异常","统一为 en dash","P2"),
 ("DF-15","全局-单位","配料","50 种单位写法，756 条单位为字面量 <unit>","无法汇总","单位归一（M-27.2）","P0"),
 ("DF-16","全局-营养","营养","仅 perServing 口径；碳水仅 8 道有","跨食谱不可比","禁止作主指标","P1"),
 ("DF-17","全局-标签","标签","排除标签与实际配料可能矛盾","过敏原安全风险","双通道校验（M-27.3）","P0"),
 ("DF-18","全局-图片","图片","535 张均为外链","离线不可用","本地缓存策略（M-27.1）","P0"),
]
with open("docs/recipe-library/M27-数据缺陷清单-v0.1.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["编号","食谱ID或范围","问题类型","具体表现","影响","处理建议","优先级"])
    for r in DF:
        w.writerow(list(r))

print("功能点:", len(FP), "| 数据字典:", len(DD), "| 缺陷:", len(DF))
