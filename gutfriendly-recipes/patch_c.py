# -*- coding: utf-8 -*-
P = "docs/recipe-library/M27-食谱库需求模块-v0.1.md"
doc = open(P, encoding="utf-8").read()
Q = chr(96)
def bt(s):
    return Q + s + Q
FIX = []
def rep(old, new, tag):
    FIX.append((old, new, tag))

# 5.6 过敏原补齐（修正 old 串）
rep("| 过敏原 = 乳制品 | must_include: " + bt("is_dairy_free") + " 且 must_include: " + bt("is_lactose_free") + "（硬约束） |",
    "| 过敏原 = 乳制品 | must_include: " + bt("is_dairy_free") + " 且 must_include: " + bt("is_lactose_free") + "（硬约束） |\n"
    "| 过敏原 = 蛋 | must_include: " + bt("is_egg_free") + "（硬约束） |\n"
    "| 过敏原 = 大豆 | must_include: " + bt("is_soy_free") + "（硬约束） |\n"
    "| 过敏原 = 花生 | must_include: " + bt("is_peanut_free") + "（硬约束） |\n"
    "| 过敏原 = 坚果 | must_include: " + bt("is_tree_nut_free") + "（硬约束） |\n"
    "| 过敏原 = 芝麻 | must_include: " + bt("is_sesame_free") + "（硬约束） |\n"
    "| 过敏原 = 芥末 | must_include: " + bt("is_mustard_free") + "（硬约束） |\n"
    "| 过敏原 = 芹菜 | must_include: " + bt("is_celery_free") + "（硬约束） |\n"
    "| 过敏原 = 羽扇豆 | must_include: " + bt("is_lupine_free") + "（硬约束） |\n"
    "| 过敏原 = 鱼 | must_include: " + bt("is_fish_free") + "（硬约束） |\n"
    "| 过敏原 = 甲壳类 | must_include: " + bt("is_crustacean_free") + "（硬约束） |\n"
    "| 过敏原 = 贝类 | must_include: " + bt("is_shellfish_free") + "（硬约束） |\n"
    "| 饮食偏好 = 无猪肉 | must_include: " + bt("is_pork_free") + "（硬约束） |\n"
    "| 饮食偏好 = 无红肉 | must_include: " + bt("is_red_meat_free") + "（硬约束） |", "5.6-allergen2")

# 2.2 S1 降级路径
rep("| S1 | **超市货架前** | 购物途中 | 站着、单手、想快 | 「这个能不能吃」——3 秒内判断 | M-27.4 / M-27.7 |",
    "| S1 | **超市货架前** | 购物途中 | 站着、单手、想快 | 已设档案者：3 秒内判断；**未设档案者**：降级为「搜索 + 手动勾选排除标签」 | M-27.4 / M-27.7 |", "2.2-s1")

# 2.4 指标目标
rep("| 决策成功率 | 一次会话内打开食谱详情 1 次及以上 | 待定 | 本地埋点 |",
    "| 决策成功率 | 一次会话（30 分钟无操作即结束）内打开食谱详情 1 次及以上 | 不低于 60% | 本地埋点 |", "2.4-a")
rep("| 筛选收敛率 | 平均筛选轮次不超过 2 轮即找到 | 待定 | 本地埋点 |",
    "| 筛选收敛率 | 不超过 2 轮筛选即打开详情的会话占比 | 不低于 70% | 本地埋点 |", "2.4-b")
rep("| 收藏转化 | 详情页收藏率 | 待定 | 本地埋点 |",
    "| 收藏转化 | 详情页收藏率 | 不低于 15% | 本地埋点 |", "2.4-c")
rep("| 菜单落地 | 加入周菜单后 7 日内标记已做 | 待定 | 本地埋点 |",
    "| 菜单落地 | 加入周菜单后 7 日内标记已做的比例 | 不低于 40% | 本地埋点 |", "2.4-d")
rep("| 过敏原拦截 | 触发「标签与配料不一致」提示的次数与处理率 | 待定 | 本地埋点（不上传） |",
    "| 过敏原拦截 | 触发「标签与配料不一致」提示后用户查看的占比 | 不低于 50% | 本地埋点（不上传） |", "2.4-e")

# 4.2.1 name_pinyin
rep("| name_en | TEXT | 是 | 英文原名，用于对照与回溯 | " + bt("name_en") + " |",
    "| name_en | TEXT | 是 | 英文原名，用于对照与回溯 | " + bt("name_en") + " |\n| name_pinyin | TEXT | 是 | 中文拼音（含首字母），支持拼音搜索与排序 | 新增（生成字段） |", "4.2.1-pinyin")
rep("| servings | REAL | 是 | 基准份数，实采范围 1 至 40 | " + bt("servings") + " |",
    "| servings | REAL | 是 | 基准份数，实采范围 1 至 40；超过 12 份的 18 道需支持 0.1 步进换算 | " + bt("servings") + " |", "4.2.1-serv")

# 4.2.5 user_id -> app_user_uuid + diet_record
rep("| user_diet_profile | user_id, phase, has_stricture, diet_pattern, allergen_tags, updated_at | 患者自报；phase 取 " + bt("flare") + " / " + bt("remission") + " / " + bt("unknown") + " |",
    "| user_diet_profile | app_user_uuid, phase, has_stricture, diet_pattern, allergen_tags, updated_at | 患者自报；phase 取 " + bt("flare") + " / " + bt("remission") + " / " + bt("unknown") + "；本机单用户，主键用 " + bt("app_user_uuid") + " 而非账号 |", "4.2.5-profile")
rep("| favorite | user_id, recipe_id, folder, created_at | folder 为分组，如「想吃」「常做」 |",
    "| favorite | app_user_uuid, recipe_id, folder, created_at | folder 为分组，如「想吃」「常做」 |\n| diet_record | id, app_user_uuid, logged_at, meal_type, recipe_id, servings, source | 记账记录；source 取 " + bt("recipe") + " / " + bt("manual") + "，用于与 M-17 反查 |", "4.2.5-fav")

# 4.4 索引
rep("| recipe(name_zh) 全文 | 关键词搜索 |",
    "| recipe(name_zh) 全文 + recipe(name_pinyin) | 关键词与拼音首字母搜索 |", "4.4-idx")
rep("| favorite(user_id, created_at) | 收藏列表 |",
    "| favorite(app_user_uuid, created_at) | 收藏列表 |\n| 预计算计数表 tag_facet(tag_id, filter_hash, recipe_count) | 筛选面板「每类剩余可选数」（facets），避免每次全表聚合 |", "4.4-facet")

# 4.5 签名 / 版本 / 体积
rep("| 校验 | 启动时校验 checksum；不一致则拒绝加载并回退上一版本 |",
    "| 校验 | 启动时校验 SHA-256 checksum **并验证内容包签名**（Ed25519）；两者任一失败则拒绝加载并回退上一版本 |", "4.5-sig")
rep("| 兼容 | 内容包 schema 版本与 App 最低版本绑定，不兼容时禁止升级 App |",
    "| 兼容 | 内容包带 " + bt("min_app_version") + "；不满足时保留旧内容包只读可用，并在设置中提示，而非禁止升级 App |", "4.5-compat")
rep("| 大小控制 | 正文 JSON 需压缩至 3 MB 内（当前 535 道约 6.9 MB，需精简字段与去重复）；图片走缓存不进包 |",
    "| 大小控制 | 目标不超过 4.5 MB（当前 535 道约 6.9 MB）：手段为字段短名、标签 ID 复用、步骤与配料按食谱内联去重、entities.json 单独按需加载；图片走缓存不进包 |", "4.5-size")

# 5.8 下架承诺
rep("4. 若内容方要求下架，必须在 7 日内发布内容包更新并移除相关内容。",
    "4. 若内容方要求下架：7 日内发布内容包更新；同时对未更新用户提供「远程下架清单」（启动时拉取并隐藏相应食谱），以覆盖未升级用户。", "5.8-takedown")

# 7.2 真实案例
rep("> 这是本模块唯一允许「不信任标签」的场景，也是安全底线：**宁可少推荐，不可漏提示**。",
    "已核验的真实矛盾案例（2026-12-28 实采，按配料原文匹配）：\n\n"
    "| 食谱 | 标签声明 | 实际配料 | 冲突 |\n|---|---|---|---|\n"
    "| 烤虾沙爹 | 无贝类 | 16 只生虎虾 | 甲壳类/贝类 |\n"
    "| 蟹肉芒果沙拉 | 无贝类 | 350 g 鲜蟹肉 | 甲壳类/贝类 |\n"
    "| 龙虾尾配龙蒿酱汁 | 无贝类 | 龙虾尾 | 甲壳类/贝类 |\n"
    "| 罗望子青柠虾 | 无大豆 | tamari（含大豆） | 大豆 |\n"
    "| 辣味茄子咖喱 | 无大豆 | tamari（含大豆） | 大豆 |\n"
    "| 克罗恩病与结肠炎适配版阿希德加利纳 | 无麸质 | 面包 | 麸质 |\n"
    "| 玉米甜椒奶油番茄汤 | 无麸质 | 面包 | 麸质 |\n"
    "| 班尼迪克蛋配脆培根 | 无坚果 | 核桃 | 坚果 |\n\n"
    "> 说明：经逐一复核，**未发现「无乳制品」标签与配料矛盾的真实案例**（359 道无乳制品食谱中奶油奶酪/切达/马苏里拉/帕玛森/淡奶油/酸奶油/cheese 均 0 命中）。"
    "因此本模块的校验重点应放在甲壳类、大豆、麸质、坚果四类，而非乳制品。\n\n"
    "> 这是本模块唯一允许「不信任标签」的场景，也是安全底线：**宁可少推荐，不可漏提示**。", "7.2-cases")
rep("| 冲突 | 两者矛盾 | **按「含」处理**：对过敏原取更保守的一侧，并在详情页显式提示 |",
    "| 冲突 | 两者矛盾 | **按「含」处理**：对过敏原取更保守的一侧，并在详情页显式提示（已知至少 8 道受影响，见下表） |", "7.2-conflict")

miss = []
for old, new, tag in FIX:
    n = doc.count(old)
    if n == 0:
        miss.append((tag, old[:50])); continue
    doc = doc.replace(old, new, 1)
print("命中:", len(FIX) - len(miss), "/", len(FIX))
for t, s in miss:
    print("  未命中[" + t + "]:", s)
open(P, "w", encoding="utf-8").write(doc)
