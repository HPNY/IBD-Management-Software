# -*- coding: utf-8 -*-
'''从 3 个 CSV 重新生成 M27-需求跟踪表 xlsx（交付物，附录 C）。

为什么需要它：xlsx 是**派生交付物**，CSV 才是事实源。手工同步会漂移——
本脚本就是为了让「功能点清单 / 数据字典 / 数据缺陷清单」三份 CSV 与 Excel 永远一致。

用法：
    python gutfriendly-recipes/make_tracking_xlsx.py
    python gutfriendly-recipes/make_tracking_xlsx.py --check   # 只校验是否已同步
'''

import argparse
import csv
import io
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DOCS = os.path.normpath(os.path.join(HERE, '..', 'docs', 'recipe-library'))

# (sheet 名, csv 文件名, 列宽)
SHEETS = (
    (
        '功能点清单',
        'M27-功能点清单-v3.0.csv',
        [11, 22, 6, 8, 8, 40, 46, 10, 46, 12],
    ),
    (
        '数据字典',
        'M27-数据字典-v3.0.csv',
        [18, 46, 18, 8, 48, 26],
    ),
    (
        '数据缺陷清单',
        'M27-数据缺陷清单-v3.0.csv',
        [10, 14, 14, 56, 52, 8],
    ),
)

OUT_NAME = 'M27-需求跟踪表-v3.1.xlsx'
HEADER_FILL = '1F4E79'
HEADER_FONT = 'FFFFFF'

# 功能点状态着色：一眼看出哪些做完了、哪些还没动。
STATUS_FILLS = (
    ('已完成', 'E2EFDA'),
    ('进行中', 'FFF2CC'),
    ('阻塞', 'FCE4D6'),
    ('未开始', 'F2F2F2'),
)


def read_csv(name):
    path = os.path.join(DOCS, name)
    with io.open(path, encoding='utf-8-sig', newline='') as handle:
        return list(csv.reader(handle))


def status_column_index(header):
    for index, name in enumerate(header):
        if name.strip() == '状态':
            return index
    return None


def build(workbook):
    from openpyxl.styles import Alignment, Border, Font, PatternFill, Side

    thin = Side(style='thin', color='BFBFBF')
    border = Border(left=thin, right=thin, top=thin, bottom=thin)
    for sheet_name, csv_name, widths in SHEETS:
        rows = read_csv(csv_name)
        if not rows:
            continue
        ws = workbook.create_sheet(sheet_name)
        header = rows[0]
        for col, width in enumerate(widths, start=1):
            ws.column_dimensions[
                ws.cell(row=1, column=col).column_letter
            ].width = width

        for col, value in enumerate(header, start=1):
            cell = ws.cell(row=1, column=col, value=value)
            cell.font = Font(bold=True, color=HEADER_FONT, size=10)
            cell.fill = PatternFill('solid', fgColor=HEADER_FILL)
            cell.alignment = Alignment(
                horizontal='center', vertical='center', wrap_text=True
            )
            cell.border = border
        ws.row_dimensions[1].height = 26

        status_index = status_column_index(header)
        for row_index, row in enumerate(rows[1:], start=2):
            for col_index, value in enumerate(row, start=1):
                cell = ws.cell(row=row_index, column=col_index, value=value)
                cell.font = Font(size=10)
                cell.alignment = Alignment(vertical='top', wrap_text=True)
                cell.border = border
            if status_index is not None and status_index < len(row):
                status = row[status_index]
                for prefix, color in STATUS_FILLS:
                    if status.startswith(prefix):
                        ws.cell(
                            row=row_index, column=status_index + 1
                        ).fill = PatternFill('solid', fgColor=color)
                        break

        ws.freeze_panes = 'A2'
        ws.auto_filter.ref = ws.dimensions


def snapshot():
    '''把现有 xlsx 的三个 sheet 读成可比较的文本。'''
    import openpyxl

    path = os.path.join(DOCS, OUT_NAME)
    if not os.path.exists(path):
        return None
    workbook = openpyxl.load_workbook(path)
    out = {}
    for ws in workbook.worksheets:
        out[ws.title] = [
            ['' if c.value is None else str(c.value) for c in row]
            for row in ws.iter_rows()
        ]
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(
        description='从 CSV 重新生成 M27 需求跟踪表 xlsx'
    )
    parser.add_argument(
        '--check',
        action='store_true',
        help='只校验 xlsx 是否与 CSV 同步（不同步则退出码 1）',
    )
    args = parser.parse_args(argv)

    expected = {}
    for sheet_name, csv_name, _ in SHEETS:
        expected[sheet_name] = read_csv(csv_name)

    if args.check:
        current = snapshot()
        if current is None:
            print('FAIL xlsx 不存在：%s' % OUT_NAME)
            return 1
        failed = False
        for sheet_name, rows in expected.items():
            if sheet_name not in current:
                print('FAIL 缺少 sheet：%s' % sheet_name)
                failed = True
                continue
            if current[sheet_name] != rows:
                print(
                    'FAIL %s 与 CSV 不同步（xlsx %d 行 / csv %d 行）'
                    % (sheet_name, len(current[sheet_name]), len(rows)),
                )
                failed = True
            else:
                print('PASS %s 与 CSV 一致（%d 行）' % (sheet_name, len(rows)))
        print()
        print('不同步，请跑 python gutfriendly-recipes/make_tracking_xlsx.py'
              if failed else '全部同步')
        return 1 if failed else 0

    import openpyxl

    workbook = openpyxl.Workbook()
    workbook.remove(workbook.active)
    build(workbook)
    out_path = os.path.join(DOCS, OUT_NAME)
    workbook.save(out_path)
    size = os.path.getsize(out_path)
    print('已生成 %s（%d bytes）' % (out_path, size))
    for sheet_name, rows in expected.items():
        print('  %s：%d 行 × %d 列' % (sheet_name, len(rows), len(rows[0])))
    print()
    print('校验：python gutfriendly-recipes/make_tracking_xlsx.py --check')
    return 0


if __name__ == '__main__':
    sys.exit(main())
