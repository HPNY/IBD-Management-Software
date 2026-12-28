import json, re, sys, io

BASE = r'C:\\Users\\huangmingyu\\Desktop\\IBD Management Software\\gutfriendly-recipes\\zh'
IN = BASE + r'\\batches\\batch_03_in.json'
OUT = BASE + r'\\trans\\batch_03_out.json'

def load(p):
    with io.open(p, encoding='utf-8') as f:
        return json.load(f)

src = load(IN)
dst = load(OUT)

results = []
def check(name, ok, detail=''):
    results.append((name, ok, detail))

check('1. 输出 JSON 可解析', True, 'parsed %d items' % len(dst))
check('2. 条数等于输入条数', len(src) == len(dst), '%d vs %d' % (len(dst), len(src)))

ids_ok = len(src) == len(dst) and all(a.get('id') == b.get('id') for a, b in zip(src, dst))
check('3. id 一致且顺序一致', ids_ok, 'all ids match in order' if ids_ok else 'MISMATCH')

len_ok = True
len_detail = []
for a, b in zip(src, dst):
    if len(a.get('ingredients', [])) != len(b.get('ingredients', [])):
        len_ok = False; len_detail.append('%s ingredients %d->%d' % (a['id'], len(a.get('ingredients',[])), len(b.get('ingredients',[]))))
    if len(a.get('steps', [])) != len(b.get('steps', [])):
        len_ok = False; len_detail.append('%s steps %d->%d' % (a['id'], len(a.get('steps',[])), len(b.get('steps',[]))))
check('4. ingredients/steps 长度逐条相等', len_ok, '; '.join(len_detail) if len_detail else 'all %d recipes match' % len(src))

HAN = re.compile(u'[\u4e00-\u9fff]')
han_bad = []
for b in dst:
    fields = [('name', b.get('name')), ('notes', b.get('notes'))]
    for i, v in enumerate(b.get('ingredients', [])):
        fields.append(('ingredients[%d]' % i, v))
    for i, v in enumerate(b.get('steps', [])):
        fields.append(('steps[%d]' % i, v))
    for label, v in fields:
        if v is None:
            continue
        if not isinstance(v, str):
            han_bad.append('%s %s not str' % (b['id'], label)); continue
        if v.strip() == '':
            continue
        if not HAN.search(v):
            han_bad.append('%s %s: %r' % (b['id'], label, v[:60]))
check('5. 非空字段含中文字符', not han_bad, '; '.join(han_bad) if han_bad else 'all non-empty fields contain Han')

num_bad = []
for a, b in zip(src, dst):
    src_text = ' '.join([a.get('name') or ''] + list(a.get('ingredients', [])) + list(a.get('steps', [])) + ([a['notes']] if a.get('notes') else []))
    dst_text = ' '.join([b.get('name') or ''] + list(b.get('ingredients', [])) + list(b.get('steps', [])) + ([b['notes']] if b.get('notes') else []))
    nums = re.findall(r'\d+', src_text)
    for n in set(nums):
        if n not in dst_text:
            num_bad.append('%s missing number %s' % (a['id'], n))
check('6. 输入数字均保留', not num_bad, '; '.join(sorted(set(num_bad))) if num_bad else 'all numbers preserved')

print('=== batch_03 self-check ===')
for name, ok, detail in results:
    print('%-4s %s | %s' % ('PASS' if ok else 'FAIL', name, detail))
print('=== %d/%d passed ===' % (sum(1 for _, ok, _ in results if ok), len(results)))
sys.exit(0 if all(ok for _, ok, _ in results) else 1)
