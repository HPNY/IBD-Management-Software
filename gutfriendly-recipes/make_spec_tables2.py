# -*- coding: utf-8 -*-
import csv, os
os.makedirs("docs/recipe-library", exist_ok=True)

FP = [
 ("M-27.1","内容包与离线存储","D","P0","M1","App","内容包随 App 内置，版本化、可增量更新与验签","断网可看全部 535 道；SHA-256 与签名双重校验；失败回退上一版本；图片 LRU 150MB","无","未开始","5.1"),
 ("M-27.2","食材词典与配料结构化","D","P0","M2","后台","4,056 条配料归一为食材实体 + 标准单位 + 克数","实体解析率 ≥95%；unit_std 100% 非空；21 行食物名词误填全部进复核；原文不可改写","M-27.1","未开始","5.2"),
 ("M-27.3","标签与配料一致性校验","Q","P0","M2","后台与App提示","用食材实体反向验证排除标签，矛盾取保守侧并提示","已知 8 道矛盾全部命中；乳糖与乳制品语义不混用；矛盾项在详情可见","M-27.2","未开始","5.6/7.2"),
 ("M-27.4","食谱列表与搜索","U","P0","M1","App","列表 + 子串搜索，含空态与无时长态","535 条可滚动无白屏；不做分词与拼音；缺失态有明确展示","M-27.1","未开始","5.3"),
 ("M-27.5","标签组合筛选","U","P0","M2","App","6 类 53 标签，类内 OR、类间 AND，可切全局 OR","组合结果正确；最坏基数 57/535 下给放宽建议；结果数单调性成立","M-27.1","未开始","5.4"),
 ("M-27.6","食谱详情","U","P0","M1","App","配料按份数换算、步骤、营养、备注、原文跳转","份数 1 至 40 换算正确；HTML 白名单生效；覆盖率低于 90% 的营养整行不展示","M-27.1","未开始","5.5"),
 ("M-27.7","饮食档案与约束筛选","U","P0","M2","App","患者自报状态转约束并自动套用，可解释原因","phase 仅 flare 生效；过敏原与饮食偏好分列；硬约束不可绕过","M-27.5","未开始","5.6"),
 ("M-27.8","收藏与想吃清单","U","P1","M3","App","收藏与分组，快速回访","收藏可增删；内容包升级与下架后不丢失且有提示","M-27.6","未开始","3.2"),
 ("M-27.9","周菜单","U","P1","M3","App","7 日三餐排布，套用约束自动推荐填充","近 7 日不重复；每餐次至少 1 道主菜；可标记已做","M-27.7","未开始","3.2/6.4"),
 ("M-27.10","采购清单生成","U","P1","M4","App","由周菜单汇总食材与用量，按分区排序","约 3,300 条可汇总；未计量项单列；可勾选导出","M-27.2","未开始","3.2"),
 ("M-27.11","营养汇总","U","P1","M4","App","单日/单餐营养合计与占比（按份归一）","仅统计覆盖率达标项；无参考值项只显示绝对值","M-27.6","未开始","3.2"),
 ("M-27.12","与 M-17 的双向联动","U","P1","M3","App","从食谱记账到饮食记录；从症状反查吃过什么","diet_record 含 recipe_id 与份数；反查可命中；样本 ≥5 才展示关联","M-17","未开始","6.1"),
 ("M-27.13","非医疗声明与合规呈现","Q","P0","M1","App","每处结论带免责声明，来源可溯，导出有离开加密域提示","食谱页常驻声明；8 道无来源用降级文案；无禁止词","无","未开始","5.7"),
 ("M-27.14","标签缺口与补标队列","Q","P2","M5","后台","4 道无标签、8 道无来源与 21 类数据缺陷闭环","标签覆盖 100%；缺陷清单逐项关闭","M-27.1","未开始","附录B"),
 ("M-27.15","分享、打印与导出","U","P2","M4","App","生成可打印食谱卡、导出采购清单","导出含免责声明与离开加密域提示；格式与既有约定一致","M-27.8","未开始","3.2"),
 ("M-27.16","内容更新与版权署名","Q","P1","M5","App与后台","内容包升级、验签、远程下架与署名","manifest 齐全；7 日发版 + 远程下架清单；支持回滚","无","未开始","5.8"),
]
with open("docs/recipe-library/M27-功能点清单-v0.1.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["编号","功能点","层","优先级","里程碑","端","一句话描述","验收要点","依赖","状态","详细需求章节"])
    for r in FP: w.writerow(list(r))

DD = [
 ("recipe","id","TEXT PK","是","官网食谱 ID；官网变更时保留旧 ID 映射","id"),
 ("recipe","name_zh","TEXT","是","中文名，唯一展示名","recipes_zh.json: name_zh"),
 ("recipe","name_en","TEXT","是","英文原名","recipes_zh.json: name_en"),
 ("recipe","name_pinyin","TEXT","否","拼音与首字母，默认不启用（项目既有决定不做拼音）","可选"),
 ("recipe","slug / source_url","TEXT","是","URL 别名与官网原文链接","slug / url"),
 ("recipe","servings","REAL","是","基准份数，实采 1 至 40","servings"),
 ("recipe","total_minutes","INTEGER","否","总时长；需加合理上界校验（实测异常 1440/3070）","total_minutes"),
 ("recipe","image_url / image_local","TEXT","否","外链与本地缓存路径","image / 新增"),
 ("recipe","source_name / provider","TEXT","否","来源与提供方；8 道为空需降级文案","source / provider"),
 ("recipe","notes_html / notes_zh","TEXT","否","备注原文与中文，含 HTML，需白名单渲染","notes_en / notes_zh"),
 ("recipe","label_count / content_version / updated_at","INTEGER/TEXT","是","计数、内容包版本、更新时间","label_count / 新增 / updated_at"),
 ("label","tag_id","TEXT PK","是","稳定标签 ID","labels.csv: tag_id"),
 ("label","category_id / label_zh / label_en","TEXT","是","分类与中英展示名","labels.csv"),
 ("label","polarity","TEXT","是","positive / exclusion，仅表语义，不决定是否硬约束","新增"),
 ("label","is_hard_constraint","INTEGER","是","仅过敏原类可置 1（约 13 个），饮食偏好类为 0","新增"),
 ("label","show_in_filter / sort_order / recipe_count","INTEGER","是","官网是否展示、排序、覆盖数","labels.csv"),
 ("label_category","category_id / display_zh / weight","TEXT","是","6 类分类字典","labels.csv: category_id"),
 ("recipe_label","recipe_id + tag_id","TEXT PK(复合)","是","食谱与标签多对多；PK 必须显式定义","recipes_zh.label_ids"),
 ("ingredient","recipe_id / seq","TEXT+INT","是","所属食谱与原文序号","ingredients"),
 ("ingredient","raw_en / raw_zh","TEXT","是","原文，永不修改","text / text_zh"),
 ("ingredient","quantity","REAL","否","归一数量；=0 表示「未计量」，是独立状态","quantity"),
 ("ingredient","unit_raw","TEXT","否","原始单位，含占位符与食物名词误填","unit"),
 ("ingredient","unit_std","TEXT","是","8 值枚举：g/ml/count/tbsp/tsp/pinch/volume_misc/unknown","新增"),
 ("ingredient","grams / estimated / range_flag","REAL/INT","否","克数、是否估算、是否区间","grams / 新增"),
 ("ingredient","entity_id / parse_confidence / parse_status","TEXT/REAL/TEXT","否","实体、置信度、解析状态（含 composite）","新增"),
 ("ingredient_entity","id / name_zh / name_en / aliases","TEXT","是","标准名与别名","新增"),
 ("ingredient_entity","category / allergens / is_trigger_candidate","TEXT","是","大类、关联过敏原标签、触发食材标记","新增"),
 ("step","recipe_id + seq / text_zh / text_en","TEXT+INT","是","步骤序号与中英内容一一对应","steps_zh / steps_en"),
 ("nutrient","recipe_id + nutrient_key / value / unit / per","TEXT PK(复合)","是","每份营养；per 预留 per100g（当前覆盖 0）","nutrients_per_serving"),
 ("tag_facet","tag_id + filter_hash / recipe_count","TEXT PK(复合)","是","筛选项计数预计算，支撑 facets","新增"),
 ("content_bundle","version / checksum / signature / min_app_version / recipe_count","TEXT PK","是","内容包版本、双校验、最低 App 版本、条数","新增"),
 ("user_diet_profile","app_user_uuid / phase / has_stricture / allergen_tags / updated_at","TEXT PK","是","本机单用户档案；phase 仅 flare 触发软约束","新增"),
 ("profile_constraint","profile_id + tag_id / mode / created_by","TEXT PK(复合)","是","约束项与模式（must_include / must_exclude）","新增"),
 ("favorite","app_user_uuid + recipe_id / folder / created_at","TEXT PK(复合)","是","收藏与分组","新增"),
 ("meal_plan","id / week_start / created_at","TEXT PK","是","周菜单主表（week_start 唯一索引）","新增"),
 ("meal_plan_slot","plan_id + day + meal_type / recipe_id / servings_override / status","TEXT PK(复合)","是","排布格子；含菜谱外键与状态","新增"),
 ("diet_record","id / logged_at / meal_type / recipe_id / servings / source","TEXT PK","是","记账记录，支撑 M-17 反查","新增"),
 ("grocery_list","id / plan_id / slot_ref / item_name / quantity / unit_std / aisle / checked","TEXT PK","是","采购项；slot_ref 用于回溯重算","新增"),
]
with open("docs/recipe-library/M27-数据字典-v0.1.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["表名","字段","类型","必填","说明","实采映射"])
    for r in DD: w.writerow(list(r))

DF = [
 ("DF-01","453627809","菜名","截断为 Skillet Shrimp and Tomatoes Wit","展示不完整","补全为 With Feta","P1"),
 ("DF-02","801998902","步骤","步骤写 simmer for 2025 minutes","执行误导","核对原文，疑为 20-25 分钟","P1"),
 ("DF-03","油封鸭 / 草莓香蕉雪葩","总时长","total_minutes = 3070 与 1440","执行误导","核对并加合理上界校验","P1"),
 ("DF-04","162386197","配料",".15 tsp salt 小数点前缺 0","数量歧义","规范为 0.15","P2"),
 ("DF-05","724182149","配料/备注",".15 tsp salt；备注写 peel potatoes 但主料是红薯","内容矛盾","人工核对","P1"),
 ("DF-06","352274945","步骤","虾被重复添加两次","执行重复","核对原文","P1"),
 ("DF-07","178266982","配料","同一句糙米文本重复两遍","配料冗余","去重","P2"),
 ("DF-08","875685173","步骤","220F / 105C 温度换算可疑","执行误导","核对原文","P2"),
 ("DF-09","4316113523139234303 / 1597053533992914421 / 3961579116968900639 / 664081111551504454","标签","无任标签","筛选缺失","人工补标","P1"),
 ("DF-10","8 道（见 5.7）","来源","source 为空","署名缺失","降级文案 + 补标","P1"),
 ("DF-11","全局（485 条）","配料单位","unit 为 null","无法归一","归为 unknown 并保留克数","P0"),
 ("DF-12","全局（756 条）","配料单位","unit 为字面量 <unit>","无法归一","归为 unknown，按克汇总并标注估算","P0"),
 ("DF-13","全局（374 条）","配料数量","quantity = 0 的未计量哨兵值","显示错误","定义为独立「未计量」状态","P1"),
 ("DF-14","全局（21 行）","配料单位","unit 字段被误填食物名词（melon/lobster/truffle 等）","解析错误","进人工复核队列重新解析","P0"),
 ("DF-15","全局（2,927 种）","配料实体","配料短语未结构化","无法食材级查询","建食材词典（M-27.2）","P0"),
 ("DF-16","全局-营养","营养","仅 perServing 口径；碳水仅 8 道；反式脂肪 369","跨食谱不可比","覆盖率低于 90% 整行不展示","P1"),
 ("DF-17","全局-标签","标签","甲壳类/大豆/麸质/坚果与配料矛盾（8 道已核验）","过敏原安全风险","双通道校验（M-27.3，P0）","P0"),
 ("DF-18","全局-乳糖","标签","394 道无乳糖中 36 道只标无乳糖却含真乳制品","语义混淆导致误食","乳糖与乳制品分列，禁止互相替代","P0"),
 ("DF-19","全局-图片","图片","535 张均为外链","离线不可用","本地缓存策略（M-27.1）","P0"),
 ("DF-20","全局-CDED","标签","is_cded_phase1/2/3 在 87 道中完全共现","phase 筛选无区分力","禁止用 phase 筛选，仅用 is_cded","P1"),
]
with open("docs/recipe-library/M27-数据缺陷清单-v0.1.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["编号","食谱ID或范围","问题类型","具体表现","影响","处理建议","优先级"])
    for r in DF: w.writerow(list(r))

print("功能点:", len(FP), "| 数据字典:", len(DD), "| 缺陷:", len(DF))
