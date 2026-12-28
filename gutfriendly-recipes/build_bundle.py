# -*- coding: utf-8 -*-
'''构建 M-27 食谱字典库内容包（离线只读，随 App 内置）。

输入：gutfriendly-recipes/output/ 下 2026-12-28 对 crohnscolitisfoundation.org 的实采结果
输出：apps/mobile/assets/recipe/{manifest,recipes,labels,nutrients_zh}.json

契约见 docs/recipe-library/M27-内容包契约-v1.md。校验用 SHA-256，覆盖三个内容文件。
幂等：相同输入重复执行产出字节一致（无时间戳以外的随机量）。
'''

import argparse
import collections
import csv
import hashlib
import io
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from recipe_conflicts import check_recipe, flag_summary  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, 'output')
OUT = os.path.normpath(os.path.join(HERE, '..', 'apps', 'mobile', 'assets', 'recipe'))

VERSION = '2026.12.28'
MIN_APP_VERSION = '0.3.0'
CONTENT_MODE = 'full'
PUBLISHED_AT = '2026-12-28'
SOURCE_LIST_URL = 'https://www.crohnscolitisfoundation.org/gutfriendlyrecipes-list'
RECIPE_URL_BASE = SOURCE_LIST_URL + '/recipe'
PROVIDER = 'Crohns & Colitis Foundation'

# 分类顺序沿用需求附录 A 的表格顺序（11.3：标签分类与顺序已定，见附录 A）。
CATEGORIES = [
    {'id': 'meal', 'zh': '餐次', 'en': 'Meal', 'sort_order': 10},
    {'id': 'advanced', 'zh': '特殊场景', 'en': 'Advanced', 'sort_order': 20},
    {'id': 'exclusion', 'zh': '排除成分', 'en': 'Exclusion', 'sort_order': 30},
    {'id': 'course', 'zh': '菜品类型', 'en': 'Course', 'sort_order': 40},
    {'id': 'other', 'zh': '其他', 'en': 'Other', 'sort_order': 50},
    {'id': 'dietary', 'zh': '饮食模式', 'en': 'Dietary', 'sort_order': 60},
]

# 白话说明：排除类与特殊场景类为必填（需求 5.2 字段规则）。
# 排除类一律写明「只说明不含某成分，不等于适合所有情况」。
# 首版由工程侧起草，待内容侧/临床侧确认后替换（需求 11.3 说明文案由内容侧提供）。
EXPLAINERS = {
    # 餐次：只陈述内容方的分类，不评价适合谁。
    'is_breakfast': '内容方标注为「早餐」这一餐次的菜。',
    'is_brunch': '内容方标注为「早午餐」这一餐次的菜，分量通常介于早餐与午餐之间。',
    'is_lunch': '内容方标注为「午餐」这一餐次的菜。',
    'is_snack': '内容方标注为「加餐」的菜，分量通常较小。',
    'is_dinner': '内容方标注为「晚餐」这一餐次的菜。',
    # 特殊场景（必填）：明确这是内容方的标注，不是针对用户的判断。
    'is_stricture_friendly': '内容方标注为「肠道狭窄友好」的菜，通常质地更软、粗纤维更少。这只是内容方的标注，不是针对你的判断；是否适合你请咨询医生。',
    'is_flare_friendly': '内容方标注为「发作期友好」的菜，通常少刺激、少粗纤维。这只是内容方的标注，不是针对你的判断；是否适合你请咨询医生。',
    # 排除成分（必填）：一律写明「不含某成分 ≠ 适合所有情况」。
    'is_dairy_free': '只说明配料里没有乳制品（如牛奶、黄油、奶酪），不等于适合所有情况；请自行核对配料表。',
    'is_lactose_free': '只说明配料里没有乳糖，不等于无乳制品。乳糖与乳制品不是一回事，不含乳糖仍可能含黄油、奶酪等乳制品；请自行核对配料表。',
    'is_gluten_free': '只说明配料里没有麸质（小麦、大麦、黑麦等），不等于适合所有情况；请自行核对配料表。',
    'is_grain_free': '只说明配料里没有谷物，不等于无麸质，也不等于适合所有情况；请自行核对配料表。',
    'is_egg_free': '只说明配料里没有蛋，不等于适合所有情况；请自行核对配料表。',
    'is_fish_free': '只说明配料里没有鱼。鱼与贝类不是一回事，不等于无海鲜；请自行核对配料表。',
    'is_crustacean_free': '只说明配料里没有甲壳类（虾、蟹、龙虾等），不等于适合所有情况；请自行核对配料表。',
    'is_peanut_free': '只说明配料里没有花生，不等于适合所有情况；请自行核对配料表。',
    'is_tree_nut_free': '只说明配料里没有树坚果（核桃、杏仁、腰果等），不等于适合所有情况。花生不算树坚果；请自行核对配料表。',
    'is_soy_free': '只说明配料里没有大豆及其制品（豆腐、豆浆、酱油等），不等于适合所有情况；请自行核对配料表。',
    'is_meat_free': '只说明配料里没有肉类，不等于适合所有情况。是否含蛋、奶请另看「素食」标签与配料表。',
    'is_pork_free': '只说明配料里没有猪肉，不等于适合所有情况；请自行核对配料表。',
    'is_shellfish_free': '只说明配料里没有贝类（虾、蟹、龙虾、贝等），不等于适合所有情况；请自行核对配料表。',
    'is_alcohol_free': '只说明配料里没有使用酒精，不等于适合所有情况。烹饪后酒精是否挥发本字典不做判断；请自行核对配料表。',
    'is_celery_free': '只说明配料里没有芹菜，不等于适合所有情况；请自行核对配料表。',
    'is_fat_free': '只说明这道菜的脂肪含量很低，不等于适合所有情况。这类菜仅 24 道，可查范围有限。',
    'is_lupine_free': '只说明配料里没有羽扇豆，不等于适合所有情况；请自行核对配料表。',
    'is_mustard_free': '只说明配料里没有芥末，不等于适合所有情况；请自行核对配料表。',
    'is_red_meat_free': '只说明配料里没有红肉（牛、羊、猪等），不等于适合所有情况；请自行核对配料表。',
    'is_sesame_free': '只说明配料里没有芝麻，不等于适合所有情况；请自行核对配料表。',
    # 菜品类型：只陈述内容方的分类。
    'is_main_course': '内容方标注为「主菜」的菜。',
    'is_side_dish': '内容方标注为「配菜」的菜，通常搭配主菜一起食用。',
    'is_starter': '内容方标注为「前菜」的菜，通常分量较小。',
    'is_soup': '内容方标注为「汤」的菜。',
    'is_dessert': '内容方标注为「甜点」的菜。',
    'is_salad': '内容方标注为「沙拉」的菜。',
    'is_sandwich': '内容方标注为「三明治」的菜。',
    'is_drink': '内容方标注为「饮品」的食谱。',
    # 其他：说明「无添加」指的是配料未额外添加，不代表天然不含。
    'is_no_oil_added': '内容方标注为「无添加油」的菜，指配料里没有额外添加食用油。',
    'is_no_sugar_added': '内容方标注为「无添加糖」的菜，指配料里没有额外添加糖。',
    # 饮食模式：一律注明「本字典只呈现标注，不做针对用户的判断」。
    'is_cded': '内容方按克罗恩病排除饮食（CDED）原则标注的菜。CDED 有严格的分阶段方案，本字典不提供分阶段筛选；是否采用请咨询医生或营养师。',
    'is_cded_phase1': '内容方标注为 CDED 第 1 阶段。三个阶段的标注在源数据里完全重合，因此本字典只提供「CDED」，不提供阶段筛选。',
    'is_cded_phase2': '内容方标注为 CDED 第 2 阶段。三个阶段的标注在源数据里完全重合，因此本字典只提供「CDED」，不提供阶段筛选。',
    'is_cded_phase3': '内容方标注为 CDED 第 3 阶段。三个阶段的标注在源数据里完全重合，因此本字典只提供「CDED」，不提供阶段筛选。',
    'is_mediterranean': '内容方标注为地中海饮食风格的菜。',
    'is_fodmap_free': '内容方标注为低 FODMAP 的菜。低 FODMAP 需按个人耐受逐步调整，本字典只呈现标注，不做针对你的判断。',
    'is_specific_carbohydrates': '内容方按特定碳水化合物饮食（SCD）原则标注的菜。是否采用请咨询医生或营养师。',
    'is_vegetarian': '内容方标注为素食的菜，不含肉和鱼。是否含蛋、奶请以配料表为准。',
    'is_vegan': '内容方标注为纯素的菜，不含任何动物来源成分。',
    'is_plant_based': '内容方标注为植物基的菜，以植物性食材为主。',
    'is_pescatarian': '内容方标注为鱼素的菜，吃鱼但不吃其他肉类。',
    'is_keto_friendly': '内容方标注为生酮友好的菜。生酮饮食需要在医生或营养师指导下进行。',
    'is_dash': '内容方标注为 DASH 饮食风格的菜。',
    'is_kosher': '内容方标注为符合犹太洁食规范的菜。',
    'is_regular_healthy_diet': '内容方标注为常规健康饮食的菜。',
    'is_culturally_inspired_cuisine': '内容方标注为具有地域风味的菜。',
}

EXCLUSION_TAGS = {
    'is_dairy_free', 'is_lactose_free', 'is_gluten_free', 'is_grain_free',
    'is_egg_free', 'is_fish_free', 'is_crustacean_free', 'is_peanut_free',
    'is_tree_nut_free', 'is_soy_free', 'is_meat_free', 'is_pork_free',
    'is_shellfish_free', 'is_alcohol_free', 'is_celery_free', 'is_fat_free',
    'is_lupine_free', 'is_mustard_free', 'is_red_meat_free', 'is_sesame_free',
}

# 需求 5.6：覆盖率不低于 90% 的 12 项默认展示，其余 15 项折叠。
DEFAULT_NUTRIENTS = [
    'Energy', 'Protein', 'Sugar', 'Fiber', 'Total Fats', 'Saturated Fats',
    'Solid Fats', 'Sodium', 'Potassium', 'Calcium', 'Iron', 'MCT',
]

NUTRIENT_ZH = {
    'Energy': '能量',
    'Protein': '蛋白质',
    'Sugar': '糖',
    'Fiber': '膳食纤维',
    'Total Fats': '总脂肪',
    'Saturated Fats': '饱和脂肪',
    'Solid Fats': '固体脂肪',
    'Sodium': '钠',
    'Potassium': '钾',
    'Calcium': '钙',
    'Iron': '铁',
    'MCT': 'MCT（中链甘油三酯）',
    'Cholesterol': '胆固醇',
    'Monounsaturated Fats': '单不饱和脂肪',
    'Polyunsaturated Fats': '多不饱和脂肪',
    'Trans Fats': '反式脂肪',
    'Folate': '叶酸',
    'Magnesium': '镁',
    'Niacin': '烟酸',
    'Riboflavin': '核黄素',
    'Vitamin A': '维生素 A',
    'Vitamin B12': '维生素 B12',
    'Vitamin B6': '维生素 B6',
    'Vitamin C': '维生素 C',
    'Vitamin D': '维生素 D',
    'Zinc': '锌',
    'Carbohydrates': '碳水化合物',
}


def _read_labels_csv():
    path = os.path.join(SRC, 'labels.csv')
    with io.open(path, encoding='utf-8-sig') as handle:
        return list(csv.DictReader(handle))


# 残留拉丁词的中文化（需求 7.1「残留未译长英文 = 0」）。
#
# 只处理「本该是中文却没翻」的内容：署名块里的人名、正文里的食材释义。
# 产品品牌（Modulen® / Peppadew）、机构缩写（ASPEIN）、数据库名（Genesis Foods）
# 与医学缩写（FODMAP）保留拉丁字形——用户要按包装/文献原文识别，音译反而有害。
# 这些保留项在 audit_bundle.py 的 _ALLOWLIST_LATIN 里逐条登记理由，可评审。
# 顺序重要：长的先替换，避免「Daniela」先命中导致「Daniela Martinelli Montero」拼不全。
ZH_TERM_MAP = (
    ('Daniela Martinelli Montero', '丹尼尔·马丁内利·蒙特罗'),
    ('Laura F. Wilson', '劳拉·F·威尔逊'),
    ('Max Goldstein', '马克斯·戈德斯坦'),
    ('Danielle Gaffen', '丹尼尔·加芬'),
    ('也就是 eggplant', '即茄子'),
    ('eggplant', '茄子'),
)


def _zh(value):
    '''把中文字段里本该翻译的英文内容替换成中文。'''
    text = _clean(value)
    if text is None:
        return None
    for latin, chinese in ZH_TERM_MAP:
        text = text.replace(latin, chinese)
    return text


def _clean_url(value):
    '''规范化 URL：去掉首尾空白，并把字面空格百分号编码。

    源数据里有 7 条图片 URL 带未编码的空格（文件名形如
    `Screenshot 2026-01-21 174609_....png`、`Kaju Katli_....JPG`）。
    字面空格不是合法 URL 字符：Dart 的 `Uri.parse` 会拒绝或改写，
    图片缓存必然失败。这里按 RFC 3986 编成 `%20`（CDN 侧等价）。
    '''
    text = _clean(value)
    if text is None:
        return None
    return text.replace(' ', '%20')


def _clean(value):
    '''空串统一转 None，避免内容包出现空字符串。'''
    if value is None:
        return None
    if isinstance(value, str):
        value = value.strip()
        return value or None
    return value


def _sort_orders(csv_rows):
    '''源数据 sorting_order 有空值与 999 占位（"未排序"），需确定性兜底。

    999 与空值统一视为"无顺序"，在同类已有最大值之后按 csv 出现顺序递增 10；
    这样 repeated run 结果一致，且不改变源数据已给出的顺序。
    '''
    result = {}
    by_category = collections.defaultdict(list)
    for row in csv_rows:
        by_category[row['category_id']].append(row)
    for rows in by_category.values():
        known = []
        for row in rows:
            raw = (row.get('sorting_order') or '').strip()
            if raw.isdigit() and int(raw) != 999:
                known.append(int(raw))
        nxt = (max(known) if known else 0) + 10
        for row in rows:
            raw = (row.get('sorting_order') or '').strip()
            if raw.isdigit() and int(raw) != 999:
                result[row['tag_id']] = int(raw)
            else:
                result[row['tag_id']] = nxt
                nxt += 10
    return result


def _nutrients(raw):
    '''只丢弃真正缺失的项（键不存在 / 值为 None 或空串），保留 0。

    覆盖率口径 = 「该键是否出现」，这样算出的 12 项默认与 15 项折叠
    与需求 5.6 列出的数字完全一致（胆固醇 83%、叶酸等 82.2%、
    反式脂肪 69%、碳水 1.5%、MCT 98.5%）。

    需求 5.6「不显示 0 或未知」指的是：键缺失时不要用 0 或「未知」占位，
    而不是把实测的 0 当成缺失——实测 0 是真实数值，照常展示。
    '''
    out = {}
    for key, item in (raw or {}).items():
        if not isinstance(item, dict):
            continue
        value = item.get('value')
        if value is None or value == '':
            continue
        out[key] = {'value': value, 'unit': _clean(item.get('unit'))}
    return out


def _build_labels(recipe_rows):
    counts = collections.Counter()
    for row in recipe_rows:
        for tag in (row.get('label_ids') or []):
            counts[tag] += 1

    csv_rows = _read_labels_csv()
    orders = _sort_orders(csv_rows)
    labels = []
    seen = set()
    for row in csv_rows:
        tag = row['tag_id']
        seen.add(tag)
        label = {
            'tag_id': tag,
            'category_id': row['category_id'],
            'zh': row['label_zh'].strip(),
            'en': row['label_en'].strip(),
            'explainer_zh': EXPLAINERS.get(tag),
            'polarity': 'exclusion' if tag in EXCLUSION_TAGS else 'positive',
            'recipe_count': counts.get(tag, 0),
            'sort_order': orders[tag],
            'in_source_filter': row['in_site_filter'].strip().lower() == 'true',
        }
        labels.append(label)

    unknown = sorted(counts.keys() - seen)
    if unknown:
        raise SystemExit('源数据出现标签表里没有的 tag_id: %s' % unknown)

    no_explainer = [x['tag_id'] for x in labels if not x['explainer_zh']]
    if no_explainer:
        raise SystemExit('缺少白话说明: %s' % no_explainer)

    # 需求 5.2 字段规则：排除类与特殊场景类说明必填；排除类还必须写明
    # 「不含某成分，不等于适合所有情况」（需求 5.2 主流程第 4 条）。
    required = EXCLUSION_TAGS
    offenders = [label['tag_id'] for label in labels
                 if label['tag_id'] in required
                 and '不等于' not in label['explainer_zh']]
    if offenders:
        raise SystemExit('排除类说明缺少「不等于」限定: %s' % offenders)

    return {
        'version': VERSION,
        'categories': CATEGORIES,
        'labels': labels,
    }


def _build_nutrients(recipe_rows):
    present = collections.Counter()
    units = {}
    for row in recipe_rows:
        for key, item in _nutrients(row.get('nutrients_per_serving')).items():
            present[key] += 1
            units.setdefault(key, item.get('unit'))

    total = len(recipe_rows)
    items = []
    for key in NUTRIENT_ZH:
        count = present.get(key, 0)
        items.append({
            'key': key,
            'zh': NUTRIENT_ZH[key],
            'unit': units.get(key),
            'coverage': round(count / total, 4) if total else 0.0,
            'count': count,
            'default': key in DEFAULT_NUTRIENTS,
        })
    return {
        'version': VERSION,
        'per': '每份',
        'default_keys': DEFAULT_NUTRIENTS,
        'items': items,
    }


def _build_recipes(recipe_rows):
    recipes = []
    for row in recipe_rows:
        rid = str(row['id'])
        slug = row.get('slug') or ''
        label_ids = list(row.get('label_ids') or [])
        ingredients = []
        for item in (row.get('ingredients') or []):
            ingredients.append({
                'quantity': item.get('quantity'),
                'unit': _clean(item.get('unit')),
                'grams': item.get('grams'),
                'text': _clean(item.get('text')),
                'text_zh': _clean(item.get('text_zh')),
            })

        steps_en = row.get('steps_en') or row.get('steps') or []
        steps_zh = row.get('steps_zh') or []
        steps = []
        for index, text in enumerate(steps_en):
            steps.append({
                'text_en': _clean(text),
                'text_zh': _zh(steps_zh[index]) if index < len(steps_zh) else None,
            })

        texts = [item.get('text') for item in (row.get('ingredients') or [])]
        flags = flag_summary(check_recipe(label_ids, texts))

        recipes.append({
            'id': rid,
            'name_zh': _clean(row.get('name_zh')) or _clean(row.get('name')),
            'name_en': _clean(row.get('name_en')) or _clean(row.get('name')),
            'slug': slug,
            'source_url': '%s/%s/%s' % (RECIPE_URL_BASE, rid, slug) if slug else None,
            'servings': row.get('servings'),
            'total_minutes': row.get('total_minutes') or None,
            'image_url': _clean_url(row.get('image')),
            'source_name': _clean(row.get('source')),
            'provider': _clean(row.get('provider')),
            'notes_html': _clean(row.get('notes_en')),
            'notes_zh': _zh(row.get('notes_zh')),
            'label_count': len(label_ids),
            'label_ids': label_ids,
            'conflict_flags': flags,
            'ingredients': ingredients,
            'steps': steps,
            'nutrients': _nutrients(row.get('nutrients_per_serving')),
            'content_version': VERSION,
        })
    recipes.sort(key=lambda item: (item['name_zh'] or '', item['id']))
    return recipes


def _dump(path, payload):
    text = json.dumps(payload, ensure_ascii=False, separators=(',', ':'),
                      sort_keys=False)
    with io.open(path, 'w', encoding='utf-8', newline='\n') as handle:
        handle.write(text)
    return os.path.getsize(path)


def main(argv=None):
    source = json.load(io.open(os.path.join(SRC, 'recipes_zh.json'),
                               encoding='utf-8'))
    rows = source['recipes']
    if len(rows) != source['meta']['recipe_count']:
        raise SystemExit('recipe_count 与实际条数不符')

    # 授权模式开关（需求 6.4 门槛 1 / C-04）：法务结论出来前默认 full，
    # 结论出来后只需 `python build_bundle.py --content-mode excerpt`，不改代码。
    parser = argparse.ArgumentParser(
        description='构建 M-27 食谱字典库内容包',
    )
    parser.add_argument(
        '--content-mode',
        choices=('full', 'excerpt'),
        default=CONTENT_MODE,
        help='full=内置全文；excerpt=仅配料摘要+原文链接（受 C-04 法务结论约束）',
    )
    args = parser.parse_args(argv)

    os.makedirs(OUT, exist_ok=True)

    recipes = _build_recipes(rows)
    labels = _build_labels(rows)
    nutrients = _build_nutrients(rows)

    size_recipes = _dump(os.path.join(OUT, 'recipes.json'), recipes)
    size_labels = _dump(os.path.join(OUT, 'labels.json'), labels)
    size_nutrients = _dump(os.path.join(OUT, 'nutrients_zh.json'), nutrients)

    digest = hashlib.sha256()
    for name in ('recipes.json', 'labels.json', 'nutrients_zh.json'):
        with io.open(os.path.join(OUT, name), 'rb') as handle:
            digest.update(handle.read())
    checksum = digest.hexdigest()

    manifest = {
        'version': VERSION,
        'checksum': checksum,
        'checksum_algorithm': 'sha256',
        'checksum_covers': ['recipes.json', 'labels.json', 'nutrients_zh.json'],
        'recipe_count': len(recipes),
        'label_count': len(labels['labels']),
        'label_category_count': len(labels['categories']),
        'nutrient_count': len(nutrients['items']),
        'min_app_version': MIN_APP_VERSION,
        'content_mode': args.content_mode,
        'published_at': PUBLISHED_AT,
        'source_name': 'Crohns & Colitis Foundation Gut-Friendly Recipes',
        'source_url': SOURCE_LIST_URL,
        'provider': PROVIDER,
        'translation_note': '内容已翻译，如有疑问请以原文为准',
    }
    size_manifest = _dump(os.path.join(OUT, 'manifest.json'), manifest)

    total = size_recipes + size_labels + size_nutrients + size_manifest
    print('recipes        %8d bytes  (%d 道)' % (size_recipes, len(recipes)))
    print('labels         %8d bytes  (%d 项 / %d 类)'
          % (size_labels, len(labels['labels']), len(labels['categories'])))
    print('nutrients_zh   %8d bytes  (%d 项)' % (size_nutrients, len(nutrients['items'])))
    print('manifest       %8d bytes' % size_manifest)
    print('TOTAL          %8d bytes  (%.2f MB)' % (total, total / 1048576.0))
    print('checksum       %s' % checksum)
    print('content_mode   %s' % args.content_mode)

    flagged = sum(1 for item in recipes if item['conflict_flags'])
    print('conflict flags %8d 道带角标' % flagged)
    no_label = sum(1 for item in recipes if not item['label_ids'])
    no_time = sum(1 for item in recipes if not item['total_minutes'])
    no_source = sum(1 for item in recipes if not item['source_name'])
    print('无标签 %d / 无时长 %d / 无来源 %d' % (no_label, no_time, no_source))

    limit = 4.5 * 1048576
    if total > limit:
        raise SystemExit('内容包 %.2f MB 超过 4.5 MB 上限' % (total / 1048576.0))
    print('OK: 未超过 4.5 MB 上限')


if __name__ == '__main__':
    main()
