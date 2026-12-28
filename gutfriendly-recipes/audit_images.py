# -*- coding: utf-8 -*-
'''需求 7.1「图片可缓存率」抽样实测：抽样 50 条，HTTP 200 且 > 1 KB 计为可缓存，阈值 ≥99%。

判定口径与 audit_bundle.py 的 Q-09 门槛一致（需求 6.4 第 2 条）。
确定性：固定取内容包前 50 道（按 bundle 顺序），可复现。
'''

import io
import json
import os
import sys
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
BUNDLE = os.path.normpath(
    os.path.join(HERE, '..', 'apps', 'mobile', 'assets', 'recipe', 'recipes.json')
)
SAMPLE = 50
MIN_BYTES = 1024
TIMEOUT = 15


def probe(url):
    '''返回 (ok, size, note)。只看响应头，不下载整张图。'''
    request = urllib.request.Request(
        url,
        method='GET',
        headers={'User-Agent': 'Mozilla/5.0 (IBDers content audit)'},
    )
    try:
        with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
            status = response.getcode()
            length = response.headers.get('Content-Length')
            # 只读响应头判断体积，不下载整张图。
            # 注意不能发 Range：服务端会返回 206，而需求口径是 HTTP 200。
            size = int(length) if length is not None else 0
            return status == 200, size, 'HTTP %s' % status
    except urllib.error.HTTPError as exc:
        return False, 0, 'HTTP %s' % exc.code
    except Exception as exc:  # noqa: BLE001 - 网络失败要变成可判定结论
        return False, 0, '%s: %s' % (type(exc).__name__, str(exc)[:60])


def main():
    with io.open(BUNDLE, encoding='utf-8') as handle:
        recipes = json.load(handle)
    sample = recipes[:SAMPLE]
    print('抽样 %d 条（内容包共 %d 道）' % (len(sample), len(recipes)))
    print()

    cacheable = 0
    failures = []
    for index, recipe in enumerate(sample, start=1):
        url = recipe.get('image_url')
        if not url:
            failures.append((recipe.get('name_zh'), 'no url'))
            continue
        ok, size, note = probe(url)
        good = ok and size > MIN_BYTES
        if good:
            cacheable += 1
        else:
            failures.append((recipe.get('name_zh'), '%s, %d bytes' % (note, size)))
        print('  [%2d/%d] %s %-40s %s %d B' % (
            index,
            len(sample),
            'OK  ' if good else 'FAIL',
            (recipe.get('name_zh') or '')[:40],
            note,
            size,
        ))

    rate = cacheable / float(len(sample))
    print()
    print('可缓存率：%d/%d = %.1f%%（阈值 ≥99%%）' % (
        cacheable, len(sample), rate * 100
    ))
    if failures:
        print('不可缓存明细：')
        for name, note in failures:
            print('   - %s | %s' % (name, note))
    print()
    print('PASS' if rate >= 0.99 else 'FAIL')
    return 0 if rate >= 0.99 else 1


if __name__ == '__main__':
    sys.exit(main())
