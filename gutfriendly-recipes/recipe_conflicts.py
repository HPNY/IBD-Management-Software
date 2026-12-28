# -*- coding: utf-8 -*-
'''M-27.11 标签一致性离线核对（内容打包阶段运行，结果写入 recipe.conflict_flags）。

规则：词边界匹配 + 人工维护词表。禁止纯子串匹配——已出现 tamarind（罗望子）与
tamari（酱油）的混淆实例，以及 chestnut mushroom（栗蘑）、peanut butter（花生酱）、
coconut milk（椰奶）、butter beans（黄油豆）、rice flour（米粉）等大量假阳性。

每条规则：
  term        命中词（英文原文小写，按词边界匹配）
  before      命中词前面 1 个词落在此集合 → 判为误判，不提示
  after       命中词后面 1 个词落在此集合 → 判为误判
  level       allergen | preference

本模块只做「标签声明与配料原文是否明显矛盾」的静态核对，不做个体化判断，
也不替代用户自查配料。
'''

import re

# 需求 5.8 的过敏原型清单：甲壳类、坚果、麸质、大豆、蛋、鱼、芝麻、芥末、芹菜、羽扇豆。
# 乳制品不在该清单内，但乳蛋白过敏属真实风险，is_dairy_free 记 allergen（对需求的
# 有意偏离，已在交付说明中标注待确认）；无乳糖按不耐受处理，记 preference。
ALLERGEN_LEVEL = 'allergen'
PREFERENCE_LEVEL = 'preference'


def _r(tag, term, before=(), after=(), level=ALLERGEN_LEVEL):
    return {'tag': tag, 'term': term, 'before': frozenset(before),
            'after': frozenset(after), 'level': level}


# 植物奶/植物酱不算乳制品：coconut milk、almond milk、peanut butter 等
_PLANT_MILK = ('coconut', 'almond', 'soy', 'soya', 'oat', 'rice', 'cashew',
               'hemp', 'macadamia', 'hazelnut', 'pea', 'potato', 'quinoa', 'flax')
_PLANT_MILK += ('cocounut',)  # 源数据拼写错误（coconut），见数据缺陷清单 DF-15
_NUT_BUTTER = ('peanut', 'almond', 'cashew', 'coconut', 'macadamia', 'hazelnut',
               'walnut', 'soy', 'sunflower', 'sesame', 'tahini')

DAIRY_TERMS = [
    # butter：花生酱 / 杏仁酱 / 黄油豆都不是乳制品
    _r('is_dairy_free', 'butter', before=_NUT_BUTTER, after=('bean', 'beans')),
    _r('is_lactose_free', 'butter', before=_NUT_BUTTER,
       after=('bean', 'beans'), level=PREFERENCE_LEVEL),
    # milk：椰奶 / 杏仁奶 / 豆奶不是乳制品
    _r('is_dairy_free', 'milk', before=_PLANT_MILK),
    _r('is_lactose_free', 'milk', before=_PLANT_MILK, level=PREFERENCE_LEVEL),
    # cream：「奶油」与「cream of mushroom」浓汤区分；椰浆不算
    _r('is_dairy_free', 'cream', before=_PLANT_MILK, after=('of',)),
    _r('is_lactose_free', 'cream', before=_PLANT_MILK,
       after=('of',), level=PREFERENCE_LEVEL),
    # yogurt / yoghurt：椰酸奶不算
    _r('is_dairy_free', 'yogurt', before=_PLANT_MILK),
    _r('is_dairy_free', 'yoghurt', before=_PLANT_MILK),
    _r('is_lactose_free', 'yogurt', before=_PLANT_MILK, level=PREFERENCE_LEVEL),
    _r('is_lactose_free', 'yoghurt', before=_PLANT_MILK, level=PREFERENCE_LEVEL),
    # 奶酪类无植物同名混淆
    _r('is_dairy_free', 'cheese'),
    _r('is_lactose_free', 'cheese', level=PREFERENCE_LEVEL),
    _r('is_dairy_free', 'parmesan'),
    _r('is_lactose_free', 'parmesan', level=PREFERENCE_LEVEL),
    _r('is_dairy_free', 'mozzarella'),
    _r('is_lactose_free', 'mozzarella', level=PREFERENCE_LEVEL),
    _r('is_dairy_free', 'cheddar'),
    _r('is_lactose_free', 'cheddar', level=PREFERENCE_LEVEL),
    _r('is_dairy_free', 'ricotta'),
    _r('is_lactose_free', 'ricotta', level=PREFERENCE_LEVEL),
    _r('is_dairy_free', 'feta'),
    _r('is_lactose_free', 'feta', level=PREFERENCE_LEVEL),
    _r('is_dairy_free', 'ghee'),
    _r('is_lactose_free', 'ghee', level=PREFERENCE_LEVEL),
    _r('is_dairy_free', 'buttermilk'),
    _r('is_lactose_free', 'buttermilk', level=PREFERENCE_LEVEL),
]

# 麸质：米粉 / 杏仁粉 / 椰粉 / 木薯粉都不是麸质；gluten-free bread 自我否定
_GLUTEN_FLOUR_DENY = (
    'rice', 'almond', 'coconut', 'tapioca', 'potato', 'soy', 'corn', 'oat',
    'buckwheat', 'chickpea', 'gram', 'arrowroot', 'quinoa', 'cassava',
    'gluten-free', 'gluten', 'self-raising', 'self', 'raising',
)
GLUTEN_TERMS = [
    _r('is_gluten_free', 'flour', before=_GLUTEN_FLOUR_DENY),
    _r('is_gluten_free', 'bread',
       before=('gluten-free', 'gluten', 'rice', 'almond', 'corn')),
    _r('is_gluten_free', 'baguette'),
    _r('is_gluten_free', 'breadcrumb'),
    _r('is_gluten_free', 'breadcrumbs'),
    _r('is_gluten_free', 'panko'),
    _r('is_gluten_free', 'wheat'),
    _r('is_gluten_free', 'barley'),
    _r('is_gluten_free', 'rye'),
    _r('is_gluten_free', 'semolina'),
    _r('is_gluten_free', 'couscous'),
    _r('is_gluten_free', 'tortilla', before=('corn',)),
    _r('is_gluten_free', 'pasta',
       before=('gluten-free', 'gluten', 'rice', 'corn')),
    _r('is_gluten_free', 'noodle', before=('gluten-free', 'gluten', 'rice')),
    _r('is_gluten_free', 'noodles', before=('gluten-free', 'gluten', 'rice')),
    _r('is_gluten_free', 'bun', before=('gluten-free', 'gluten')),
    _r('is_gluten_free', 'buns', before=('gluten-free', 'gluten')),
]

# 坚果：chestnut mushroom（栗蘑）与 water chestnut（马蹄）不是坚果
TREE_NUT_TERMS = [
    _r('is_tree_nut_free', 'walnut'),
    _r('is_tree_nut_free', 'walnuts'),
    _r('is_tree_nut_free', 'almond'),
    _r('is_tree_nut_free', 'almonds'),
    _r('is_tree_nut_free', 'cashew'),
    _r('is_tree_nut_free', 'cashews'),
    _r('is_tree_nut_free', 'pecan'),
    _r('is_tree_nut_free', 'pecans'),
    _r('is_tree_nut_free', 'hazelnut'),
    _r('is_tree_nut_free', 'hazelnuts'),
    _r('is_tree_nut_free', 'pistachio'),
    _r('is_tree_nut_free', 'pistachios'),
    _r('is_tree_nut_free', 'macadamia'),
    _r('is_tree_nut_free', 'macadamias'),
    _r('is_tree_nut_free', 'chestnut', before=('water',),
       after=('mushroom', 'mushrooms')),
    _r('is_tree_nut_free', 'chestnuts', before=('water',),
       after=('mushroom', 'mushrooms')),
]

# 甲壳类 / 贝类：过敏原型，无植物同名混淆
SHELLFISH_TERMS = [
    _r('is_crustacean_free', 'shrimp'),
    _r('is_crustacean_free', 'prawn'),
    _r('is_crustacean_free', 'prawns'),
    _r('is_crustacean_free', 'crab'),
    _r('is_crustacean_free', 'lobster'),
    _r('is_crustacean_free', 'crayfish'),
    _r('is_crustacean_free', 'crawfish'),
    _r('is_crustacean_free', 'krill'),
    _r('is_crustacean_free', 'scampi'),
    _r('is_shellfish_free', 'shrimp'),
    _r('is_shellfish_free', 'prawn'),
    _r('is_shellfish_free', 'prawns'),
    _r('is_shellfish_free', 'crab'),
    _r('is_shellfish_free', 'lobster'),
    _r('is_shellfish_free', 'crayfish'),
    _r('is_shellfish_free', 'crawfish'),
    _r('is_shellfish_free', 'krill'),
    _r('is_shellfish_free', 'scampi'),
]

# 大豆：tamarind（罗望子）靠词边界天然不命中 tamari（酱油）
SOY_TERMS = [
    _r('is_soy_free', 'soy'),
    _r('is_soy_free', 'soya'),
    _r('is_soy_free', 'soybean'),
    _r('is_soy_free', 'soybeans'),
    _r('is_soy_free', 'tamari'),
    _r('is_soy_free', 'tofu'),
    _r('is_soy_free', 'miso'),
    _r('is_soy_free', 'edamame'),
    _r('is_soy_free', 'tempeh'),
]

RULES = DAIRY_TERMS + GLUTEN_TERMS + TREE_NUT_TERMS + SHELLFISH_TERMS + SOY_TERMS

_RULES_BY_TAG = {}
for _rule in RULES:
    _RULES_BY_TAG.setdefault(_rule['tag'], []).append(_rule)

# 配料行自带「gluten-free」字样即视为内容方已声明可替换（如
# 「1 tspn. flour (can use rice flour for gluten-free option)」），不再提示。
# 依据需求 5.8 异常流：宁可少提示，不可乱提示。
_GLUTEN_FREE_MARK = re.compile(r'gluten[\s-]?free')


def _tokens(text):
    '''小写并切成词，保留连字符词（gluten-free）。'''
    return re.findall(r'[a-z0-9]+(?:-[a-z0-9]+)?', text.lower())


def _term_hits(tokens, rule):
    '''返回命中次数；命中词前后各看 1 个词，落在 deny 集合则判为误判。'''
    term_tokens = rule['term'].split('-')
    n = len(term_tokens)
    count = 0
    for i in range(len(tokens) - n + 1):
        if tokens[i:i + n] != term_tokens:
            continue
        prev = tokens[i - 1] if i > 0 else None
        nxt = tokens[i + n] if i + n < len(tokens) else None
        if prev is not None and prev in rule['before']:
            continue
        if nxt is not None and nxt in rule['after']:
            continue
        count += 1
    return count


def check_recipe(label_ids, ingredient_texts):
    '''核对单道食谱，返回 conflict_flags 列表（无冲突返回空列表）。

    label_ids        该食谱的标签 ID 集合
    ingredient_texts 配料原文（英文 text）列表
    '''
    ids = set(label_ids or ())
    flags = []
    for tag in sorted(ids):
        rules = _RULES_BY_TAG.get(tag)
        if not rules:
            continue
        for text in ingredient_texts:
            if not text:
                continue
            if tag == 'is_gluten_free' and _GLUTEN_FREE_MARK.search(text):
                continue
            tokens = _tokens(text)
            for rule in rules:
                if _term_hits(tokens, rule):
                    flags.append({'tag_id': tag, 'evidence': text.strip(),
                                  'level': rule['level']})
                    break
    return flags


def flag_summary(flags):
    '''把同一 tag_id 的多条证据合并，便于内容包与 UI 去重。'''
    merged = {}
    for flag in flags:
        key = flag['tag_id']
        if key not in merged:
            merged[key] = {'tag_id': key, 'level': flag['level'], 'evidence': []}
        if flag['evidence'] not in merged[key]['evidence']:
            merged[key]['evidence'].append(flag['evidence'])
    return [merged[k] for k in sorted(merged)]
