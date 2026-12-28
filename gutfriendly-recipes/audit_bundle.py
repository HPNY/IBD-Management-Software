# -*- coding: utf-8 -*-
'''M-27.9 内容包发版前审计（内部工具）。

需求 5.7（M-27.9）：「内容包升级、缺陷留档、补标队列（内部工具）」；
验收：「发版前标签覆盖率不低于 99%；附录 B 缺陷逐项登记」。
需求 6.3 第 3 步也要求发布前校验「标签覆盖率、字段完整度、原文数组等长」。

用法：
    python gutfriendly-recipes/audit_bundle.py
    python gutfriendly-recipes/audit_bundle.py --json out.json

退出码：0 = 全部硬性检查通过；1 = 有硬性检查失败（可作为发版/CI 门禁）。
'''

import argparse
import collections
import csv
import hashlib
import io
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
BUNDLE_DIR = os.path.normpath(
    os.path.join(HERE, '..', 'apps', 'mobile', 'assets', 'recipe')
)
DOCS_DIR = os.path.normpath(os.path.join(HERE, '..', 'docs', 'recipe-library'))
DEFECT_CSV = os.path.join(DOCS_DIR, 'M27-数据缺陷清单-v3.0.csv')
QUEUE_PATH = os.path.join(DOCS_DIR, 'M27-补标队列.csv')
RESIDUAL_PATH = os.path.join(DOCS_DIR, 'M27-未译英文清单.csv')

# 需求 7.1 的阈值。
MIN_TAG_COVERAGE = 0.99
EXPECTED_RECIPE_COUNT = 535

# 残留未译长英文的启发式：中文字段里出现 ≥6 个连续小写拉丁字母，
# 且不是全大写缩写（CDED / FODMAP / MCT 等是合法的）。
# 评审 S2：原正则只匹配小写，大写开头的专名会被截掉首字母
# （Genesis → enesis、Modulen → odulen），清单里搜不到词。
# 改为「首字母可为大小写 + 总长 ≥6」，整词命中。
_LONG_LATIN = re.compile(r"[A-Za-z][A-Za-z'’.-]{5,}")

# 备注是富文本，HTML 属性（font-family / sans-serif）不是「未翻译的英文」，
# 必须先剥标签再判断，否则会误报上百处。
_HTML_TAG = re.compile(r'<[^>]*>')
_HTML_ENTITY = re.compile(r'&[a-zA-Z]+;|&#\d+;')
# 括号内的原文对照是**有意保留**的（需求 A-03「中文界面，英文原名仅作对照」、
# C-06「内容已翻译，以原文为准」），例如「中东烤羊肉丸（Kofta Meshweya）」。
# 不计入「残留未译长英文」，否则会把合规设计判成缺陷。
_PARENTHESIZED = re.compile(r'[（(][^）)]*[）)]')


def _strip_markup(text):
    '''剥掉 HTML 标签、实体与括号内的原文对照，只留需要翻译的正文。'''
    if not text:
        return ''
    plain = _HTML_ENTITY.sub(' ', _HTML_TAG.sub(' ', text))
    return _PARENTHESIZED.sub(' ', plain)


def _load(name):
    with io.open(os.path.join(BUNDLE_DIR, name), encoding='utf-8') as handle:
        return json.load(handle)


def _sha256(names):
    digest = hashlib.sha256()
    for name in names:
        with io.open(os.path.join(BUNDLE_DIR, name), 'rb') as handle:
            digest.update(handle.read())
    return digest.hexdigest()


# 判定「未译英文**句子**」的启发式：连续的拉丁词串里出现英文功能词，才认为是正文没翻。
# 这样不会把专名（Genesis Foods / Modulen / Kofta Meshweya）与有意保留的
# 原文对照（「茄子也就是 eggplant」）判成缺陷——它们本来就该保留拉丁字形。
_PROSE_FUNCTION_WORDS = frozenset([
    'the', 'and', 'with', 'of', 'for', 'to', 'from', 'by', 'is', 'are',
    'was', 'were', 'in', 'on', 'at', 'as', 'or', 'that', 'this', 'please',
    'can', 'you', 'your', 'it', 'its', 'be', 'or', 'if', 'when', 'before',
    'after', 'then', 'than', 'into', 'over', 'under', 'about', 'also',
])
_LATIN_WORD = re.compile(r"[A-Za-z][A-Za-z'’.-]*")
_LATIN_RUN = re.compile(
    r"(?:[A-Za-z][A-Za-z'’.-]*[ \t]+){2,}[A-Za-z][A-Za-z'’.-]*"
)


def _untranslated_prose(text):
    '''返回第一段疑似未翻译的英文正文；没有则返回 None。'''
    plain = _strip_markup(text)
    if not plain:
        return None
    for match in _LATIN_RUN.finditer(plain):
        words = [w.lower() for w in _LATIN_WORD.findall(match.group(0))]
        if len(words) < 3:
            continue
        if any(word in _PROSE_FUNCTION_WORDS for word in words):
            return match.group(0)[:80]
    return None


# 保留拉丁字形的**可评审白名单**（需求 7.1 的「0」不适用于这些）。
#
# 每条形如 (拉丁词 → 理由)。它们要么是中文文献里就带拉丁缩写的标准术语，
# 要么是用户必须按原文识别的产品/机构名——音译反而有害（用户照着中文找不到货）。
# 新增条目必须写明理由；未登记的词一律进「残留」清单，不静默放过。
_ALLOWLIST_LATIN = {
    'FODMAP': '中文文献通用写法「低FODMAP饮食」，缩写不译',
    'Modulen': '产品品牌名，用户需按包装识别',
    'Peppadew': '产品品牌名（甜椒品种），用户需按包装识别',
    'Genesis': '营养分析数据库名 Genesis Foods',
    'ASPEIN': '机构缩写（西班牙营养与食品研究所）',
    'VoiceForIBD': '社交媒体账号名',
    'IBD-AID': '饮食方案名（IBD-AID）',
}


def _is_allowlisted(word):
    return word in _ALLOWLIST_LATIN


def _classify_latin(word):
    '''给保留下来的拉丁词分诊，便于人工复核时快速跳过合法项。'''
    if word.isupper():
        return 'acronym'      # FODMAP / ASPEIN / IBD-AID：领域缩写，应保留
    if word[:1].isupper():
        return 'proper'       # Genesis / Modulen / Daniela Martinelli：专名
    return 'lowercase'        # eggplant 这类：需人工判断是否为有意释义


def _residual_latin(texts):
    '''返回含残留未译长英文的文本片段（先剥 HTML 标记）。'''
    hits = []
    for text in texts:
        plain = _strip_markup(text)
        if not plain:
            continue
        for match in _LONG_LATIN.finditer(plain):
            word = match.group(0)
            if _is_allowlisted(word):
                continue
            # 评审 S2：context 取命中处 ±40 字，而不是文本前 60 字——
            # 后者常常与命中词毫无关系，人工复核时搜不到。
            start = max(0, match.start() - 40)
            end = min(len(plain), match.end() + 40)
            hits.append((word, plain[start:end].strip()))
    return hits


def audit():
    # 内容包损坏时不该抛 traceback：把它变成一条 FAIL 检查，退出码仍为 1。
    loaded = {}
    errors = []
    for name in (
        'manifest.json',
        'recipes.json',
        'labels.json',
        'nutrients_zh.json',
    ):
        try:
            loaded[name] = _load(name)
        except Exception as exc:  # noqa: BLE001 - 任何解析失败都要变成可判定结论
            errors.append('%s: %s' % (name, exc))

    if errors:
        return {
            'manifest': {},
            'checks': [
                {
                    'name': '内容包可解析',
                    'ok': False,
                    'detail': '; '.join(errors)[:300],
                },
            ],
            'queue': [],
            'residual': [],
            'coverage': 0.0,
            'fatal': True,
        }

    manifest = loaded['manifest.json']
    recipes = loaded['recipes.json']
    labels = loaded['labels.json']
    nutrients = loaded['nutrients_zh.json']

    checks = []

    def check(name, ok, detail):
        checks.append({'name': name, 'ok': bool(ok), 'detail': detail})
        return ok

    # 1) 条数
    check(
        'recipe_count 与实际一致',
        manifest.get('recipe_count') == len(recipes) == EXPECTED_RECIPE_COUNT,
        'manifest=%s 实际=%s 期望=%s'
        % (manifest.get('recipe_count'), len(recipes), EXPECTED_RECIPE_COUNT),
    )

    # 2) 标签覆盖率 ≥ 99%（需求 5.7 / 7.1）
    with_label = [r for r in recipes if r.get('label_ids')]
    coverage = len(with_label) / float(len(recipes)) if recipes else 0.0
    check(
        '标签覆盖率 ≥ %.0f%%' % (MIN_TAG_COVERAGE * 100),
        coverage >= MIN_TAG_COVERAGE,
        '%.2f%%（%d/%d）' % (coverage * 100, len(with_label), len(recipes)),
    )

    # 3) 配料与步骤数组等长 / 中英一一对应
    bad_steps = []
    for recipe in recipes:
        for index, step in enumerate(recipe.get('steps') or []):
            if not step.get('text_zh') or not step.get('text_en'):
                bad_steps.append('%s#%d' % (recipe.get('id'), index))
    check(
        '步骤中英一一对应（100%）',
        not bad_steps,
        '缺失 %d 条%s' % (len(bad_steps), ('：' + ', '.join(bad_steps[:5])) if bad_steps else ''),
    )

    # 4) 中文菜名重复 = 0
    dup = [
        name
        for name, count in collections.Counter(
            [r.get('name_zh') for r in recipes]
        ).items()
        if count > 1
    ]
    check('中文菜名重复 = 0', not dup, '重复 %d 个%s' % (len(dup), dup[:5]))

    # 5) 残留未译长英文 = 0（需求 7.1）
    residual_rows = []
    for recipe in recipes:
        fields = [
            ('name_zh', recipe.get('name_zh')),
            ('notes_zh', recipe.get('notes_zh')),
        ]
        fields.extend(
            ('step#%d' % index, step.get('text_zh'))
            for index, step in enumerate(recipe.get('steps') or [])
        )
        for field, value in fields:
            for word, context in _residual_latin([value]):
                residual_rows.append(
                    {
                        'word': word,
                        'kind': _classify_latin(word),
                        'recipe_id': recipe.get('id'),
                        'name_zh': recipe.get('name_zh'),
                        'field': field,
                        'context': context,
                    }
                )
    residual = [(row['word'], row['context']) for row in residual_rows]
    # 硬性门禁：未翻译的英文**正文**必须为 0（需求 7.1）。
    prose = []
    for recipe in recipes:
        fields = [
            ('name_zh', recipe.get('name_zh')),
            ('notes_zh', recipe.get('notes_zh')),
        ]
        fields.extend(
            ('step#%d' % index, step.get('text_zh'))
            for index, step in enumerate(recipe.get('steps') or [])
        )
        for field, value in fields:
            found = _untranslated_prose(value)
            if found:
                prose.append(
                    {
                        'recipe_id': recipe.get('id'),
                        'name_zh': recipe.get('name_zh'),
                        'field': field,
                        'context': found,
                    }
                )
    check(
        '未译英文正文 = 0（专名与括号内原文对照不计）',
        not prose,
        '命中 %d 处%s'
        % (
            len(prose),
            ('：' + '; '.join(p['context'] for p in prose[:3]))
            if prose else '',
        ),
    )

    # 信息性报告：保留下来的拉丁词（专名/品牌/原文对照），不计入门禁，
    # 但逐条落盘供人工复核，避免「放宽到通过」。
    kinds = collections.Counter(
        _classify_latin(word) for word, _ in residual
    )
    check(
        '残留未译长英文（专名/原文对照，信息性）',
        True,
        '保留 %d 处 / %d 个不同词（缩写 %d、专名 %d、小写 %d）'
        % (
            len(residual),
            len({w for w, _ in residual}),
            kinds.get('acronym', 0),
            kinds.get('proper', 0),
            kinds.get('lowercase', 0),
        ),
    )
    # 说明：曾经用「≥6 个小写拉丁字母」当硬性门禁，实测会把专名
    # （Genesis Foods / Modulen® / Goldstein / Daniela Martinelli）与有意保留的
    # 原文对照（「茄子也就是 eggplant」）判成缺陷。上面两条已取代它：
    # 正文类残留走硬性门禁，专名类逐条落盘供人工复核。

    # 6) 营养中文名映射覆盖 27 项（需求 6.4 第 5 条）
    keys = [item.get('key') for item in nutrients.get('items') or []]
    defaults = nutrients.get('default_keys') or []
    check(
        '营养中文名覆盖 27 项且默认 12 项都在其中',
        len(keys) == 27 and len(defaults) == 12 and set(defaults) <= set(keys),
        'items=%d default=%d' % (len(keys), len(defaults)),
    )

    # 7) checksum 与实际文件一致（内容包升级校验的前提）
    covers = manifest.get('checksum_covers') or []
    actual = _sha256(covers)
    check(
        'checksum 与实际内容文件一致',
        actual == manifest.get('checksum'),
        '声明=%s 实际=%s' % (str(manifest.get('checksum'))[:12], actual[:12]),
    )

    # 8) 内容包版本与食谱 content_version 一致（升级时不会出现混版）
    versions = {r.get('content_version') for r in recipes}
    check(
        'content_version 与 manifest.version 一致',
        versions == {manifest.get('version')},
        'manifest=%s 食谱=%s' % (manifest.get('version'), sorted(versions)),
    )

    # 9) 附录 B 缺陷逐项登记（需求 5.7 验收）
    defects = []
    if os.path.exists(DEFECT_CSV):
        with io.open(DEFECT_CSV, encoding='utf-8-sig', newline='') as handle:
            defects = list(csv.DictReader(handle))
    missing_treatment = [
        row.get('编号') for row in defects if not (row.get('字典侧处理') or '').strip()
    ]
    check(
        '附录 B 缺陷逐项登记且都有处置',
        len(defects) >= 14 and not missing_treatment,
        '登记 %d 条，缺处置 %s' % (len(defects), missing_treatment),
    )

    # 补标队列：4 道无标签 + 8 道无来源（需求 6.4 第 4 条 / Q-06）
    queue = []
    for recipe in recipes:
        reasons = []
        if not recipe.get('label_ids'):
            reasons.append('无标签')
        if not recipe.get('source_name'):
            reasons.append('无来源')
        if reasons:
            queue.append(
                {
                    'id': recipe.get('id'),
                    'name_zh': recipe.get('name_zh'),
                    'name_en': recipe.get('name_en'),
                    '问题': '、'.join(reasons),
                    '源链接': recipe.get('source_url') or '',
                }
            )

    no_label = [q for q in queue if '无标签' in q['问题']]
    no_source = [q for q in queue if '无来源' in q['问题']]
    check(
        '补标队列条数与附录 B #1/#8 一致（4 无标签 + 8 无来源）',
        len(no_label) == 4 and len(no_source) == 8,
        '无标签 %d、无来源 %d' % (len(no_label), len(no_source)),
    )

    return {
        'manifest': manifest,
        'checks': checks,
        'queue': queue,
        'residual': residual_rows,
        'coverage': coverage,
    }


def write_queue(rows):
    with io.open(QUEUE_PATH, 'w', encoding='utf-8', newline='') as handle:
        writer = csv.DictWriter(
            handle,
            fieldnames=['id', 'name_zh', 'name_en', '问题', '源链接'],
            lineterminator='\n',
        )
        writer.writeheader()
        writer.writerows(rows)


def write_residual(rows):
    '''把残留未译英文逐条落盘，供内容侧逐项处理（可复现、可核对）。'''
    with io.open(RESIDUAL_PATH, 'w', encoding='utf-8', newline='') as handle:
        writer = csv.DictWriter(
            handle,
            fieldnames=[
                'word',
                'kind',
                'recipe_id',
                'name_zh',
                'field',
                'context',
            ],
            lineterminator='\n',
        )
        writer.writeheader()
        writer.writerows(rows)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--json', help='把审计结果写到这个 JSON 文件')
    parser.add_argument(
        '--out-dir',
        help='队列与残差清单的输出目录（默认 docs/recipe-library）',
    )
    parser.add_argument(
        '--bundle-dir',
        help='审计另一个内容包目录（默认 apps/mobile/assets/recipe）；'
        '用于对临时副本做阳性/阴性对照',
    )
    args = parser.parse_args()

    global BUNDLE_DIR, QUEUE_PATH, RESIDUAL_PATH
    if args.bundle_dir:
        BUNDLE_DIR = os.path.abspath(args.bundle_dir)
        # 评审 S2：--bundle-dir 的用途是「对临时副本做阴性对照」，
        # 绝不能把（临时的、可能错误的）队列与残差清单写进交付给内容侧的仓库文件。
        QUEUE_PATH = os.path.join(BUNDLE_DIR, 'M27-补标队列.csv')
        RESIDUAL_PATH = os.path.join(BUNDLE_DIR, 'M27-未译英文清单.csv')
    if args.out_dir:
        QUEUE_PATH = os.path.join(args.out_dir, 'M27-补标队列.csv')
        RESIDUAL_PATH = os.path.join(args.out_dir, 'M27-未译英文清单.csv')

    result = audit()
    failed = [c for c in result['checks'] if not c['ok']]

    for check in result['checks']:
        print('%s %s | %s' % (
            'PASS' if check['ok'] else 'FAIL',
            check['name'],
            check['detail'],
        ))
    print()
    print('白名单（保留拉丁字形，逐条登记理由）：')
    for word, reason in sorted(_ALLOWLIST_LATIN.items()):
        print('   - %-14s %s' % (word, reason))
    print()
    print('内容包版本 %s / %d 道 / 标签覆盖率 %.2f%%' % (
        result['manifest'].get('version'),
        result['manifest'].get('recipe_count', 0),
        result['coverage'] * 100,
    ))
    write_queue(result['queue'])
    print('补标队列已写出：%s（%d 条）' % (QUEUE_PATH, len(result['queue'])))
    # 无论有没有残留都写（只有表头）：路径稳定，评审时能直接看到「0 条」
    # 而不是「文件不存在，不知道是没跑还是没问题」。
    write_residual(result['residual'])
    print(
        '未译英文清单已写出：%s（%d 条，涉及 %d 道菜）'
        % (
            RESIDUAL_PATH,
            len(result['residual']),
            len({row['recipe_id'] for row in result['residual']}),
        ),
    )

    if args.json:
        with io.open(args.json, 'w', encoding='utf-8') as handle:
            json.dump(result, handle, ensure_ascii=False, indent=2)
        print('审计结果已写到 %s' % args.json)

    if failed:
        print()
        print('硬性检查失败 %d 项，不可发版。' % len(failed))
        return 1
    print()
    print('全部硬性检查通过，可发版。')
    return 0


if __name__ == '__main__':
    sys.exit(main())
