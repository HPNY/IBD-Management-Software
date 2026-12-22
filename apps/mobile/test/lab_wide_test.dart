import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/lab/lab_dictionary.dart';
import 'package:ibd_mobile/core/lab/lab_wide.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

import 'support/test_db.dart';

/// V13-08：检验长表 → 宽表（解析中间态 + 存储）。
///
/// 口径：每份报告长表 N 行 + 宽表 1 行；列 = 核心 14 ∪ 历史可选，
/// 未测留空、只增不删；重解析不产生重复列。
void main() {
  late Database db;
  late LabRepository repo;

  setUp(() async {
    db = await openTestDb('ibders_lab_wide');
    repo = LabRepository(database: db);
  });

  tearDown(() async {
    await db.close();
  });

  Map<String, dynamic> item(String name, num value, String unit) => {
        'nameNorm': name,
        'nameRaw': name,
        'value': value,
        'unit': unit,
      };

  test('1 份报告：长表行数＝items 数，宽表恰 1 行且数值对得上', () async {
    final items = [
      item('超敏C反应蛋白', 5.2, 'mg/L'),
      item('血沉', 18, 'mm/h'),
      item('粪便钙卫蛋白', 320, 'μg/g'),
    ];
    final id = await repo.insert(
      date: '2026-12-01',
      hospital: '某院',
      items: items,
    );

    final long =
        await db.query('lab_items', where: 'lab_id = ?', whereArgs: [id]);
    final wide =
        await db.query('lab_wide', where: 'lab_id = ?', whereArgs: [id]);

    expect(long.length, items.length);
    expect(wide.length, 1);
    expect(wide.single['m_CRP'], closeTo(5.2, 1e-9));
    expect(wide.single['m_ESR'], closeTo(18, 1e-9));
    expect(wide.single['m_FCP'], closeTo(320, 1e-9));
    expect(wide.single['date'], '2026-12-01');
  });

  test('未测列留空且不报错；宽表列只增不删', () async {
    final first = await repo.insert(
      date: '2026-12-02',
      items: [item('超敏C反应蛋白', 6, 'mg/L'), item('血红蛋白', 120, 'g/L')],
    );
    final colsAfterFirst = await LabWideWriter.valueColumns(db);

    // 第二份只测 1 项：其余列应为 NULL，且不得抛错
    final second = await repo.insert(
      date: '2026-12-09',
      items: [item('超敏C反应蛋白', 9, 'mg/L')],
    );
    final colsAfterSecond = await LabWideWriter.valueColumns(db);

    expect(colsAfterSecond.containsAll(colsAfterFirst), isTrue,
        reason: '列集合只能增长，不得删除旧列');

    final rows = await db.query('lab_wide');
    final byId = {for (final r in rows) '${r['lab_id']}': r};
    expect(byId[first]!['m_HB'], closeTo(120, 1e-9));
    expect(byId[second]!['m_HB'], isNull, reason: '未测指标留空');
    expect(byId[second]!['m_CRP'], closeTo(9, 1e-9));
  });

  test('出现新可选指标时自动加列，旧行该列为空', () async {
    final old = await repo.insert(
      date: '2026-11-01',
      items: [item('超敏C反应蛋白', 4, 'mg/L')],
    );
    final before = await LabWideWriter.valueColumns(db);
    expect(before.contains('m_TG'), isFalse);

    final fresh = await repo.insert(
      date: '2026-11-15',
      items: [item('甘油三酯', 2.5, 'mmol/L')],
    );
    final after = await LabWideWriter.valueColumns(db);

    expect(after.contains('m_TG'), isTrue, reason: '新可选指标应自动加列');
    expect(after.length, before.length + 1);

    final rows = await db.query('lab_wide');
    final byId = {for (final r in rows) '${r['lab_id']}': r};
    expect(byId[old]!['m_TG'], isNull, reason: '旧行缺列留空');
    expect(byId[fresh]!['m_TG'], closeTo(2.5, 1e-9));
    expect(byId[fresh]!['m_CRP'], isNull);
  });

  test('重解析不产生重复列、同一报告宽表不重复行', () async {
    await repo.insert(
      date: '2026-10-01',
      items: [item('超敏C反应蛋白', 3, 'mg/L'), item('血沉', 10, 'mm/h')],
    );
    final cols1 = await LabWideWriter.valueColumns(db);
    final reg1 = (await db.query('lab_metric_columns')).length;

    // 同结构第二份报告：列数与登记表行数不变
    await repo.insert(
      date: '2026-10-02',
      items: [item('超敏C反应蛋白', 3.5, 'mg/L'), item('血沉', 12, 'mm/h')],
    );
    final cols2 = await LabWideWriter.valueColumns(db);
    final reg2 = (await db.query('lab_metric_columns')).length;
    expect(cols2.length, cols1.length);
    expect(reg2, reg1);

    // 同一 labId 重写（重解析同报告）：宽表仍 1 行
    const labId = 'fixed-lab-id';
    await db.insert('labs', {
      'id': labId,
      'date': '2026-10-03',
      'source': 'parse',
      'created_at': DateTime.now().toIso8601String(),
    });
    final items = [item('超敏C反应蛋白', 8, 'mg/L')];
    await LabWideWriter.writeRow(db,
        labId: labId, date: '2026-10-03', items: items);
    await LabWideWriter.writeRow(db,
        labId: labId, date: '2026-10-03', items: items);
    final rows =
        await db.query('lab_wide', where: 'lab_id = ?', whereArgs: [labId]);
    expect(rows.length, 1);
    expect(rows.single['m_CRP'], closeTo(8, 1e-9));
  });

  test('字典外条目只进长表，计入 skipped 且不加列', () async {
    final id = await repo.insert(
      date: '2026-10-05',
      items: [
        item('超敏C反应蛋白', 3, 'mg/L'),
        item('红细胞压积', 0.42, ''),
      ],
    );
    final long =
        await db.query('lab_items', where: 'lab_id = ?', whereArgs: [id]);
    final wide =
        await db.query('lab_wide', where: 'lab_id = ?', whereArgs: [id]);
    final cols = await LabWideWriter.valueColumns(db);

    expect(long.length, 2, reason: '字典外条目仍进长表');
    expect(wide.single['m_CRP'], closeTo(3, 1e-9));
    expect(cols.any((c) => c.contains('红细胞压积')), isFalse);
    expect(cols.length, 1);
  });

  test('定性结果宽表落 NULL（长表 NOT NULL 限制待 V13-10）', () async {
    const labId = 'qualitative-lab';
    await db.insert('labs', {
      'id': labId,
      'date': '2026-10-06',
      'source': 'parse',
      'created_at': DateTime.now().toIso8601String(),
    });
    // 宽表写入器对非数值结果落 NULL，不臆造数值。
    final res = await LabWideWriter.writeRow(
      db,
      labId: labId,
      date: '2026-10-06',
      items: [
        {
          'nameNorm': '粪便隐血',
          'nameRaw': '粪便隐血',
          'value': null,
          'unit': '',
          'valueText': '阴性'
        },
      ],
    );
    expect(res.metricCount, 0);
    final wide =
        await db.query('lab_wide', where: 'lab_id = ?', whereArgs: [labId]);
    expect(wide.single['m_FOB'], isNull);

    // V13-10：lab_items.value 已可空，定性原文经长表入库（value 为空、
    // 原文在 value_text、定性标记为 1），宽表仍落 NULL。
    await db.insert('lab_items', {
      'id': 'qualitative-item',
      'lab_id': labId,
      'name_norm': '粪便隐血',
      'name_raw': '粪便隐血',
      'value': null,
      'unit': '',
      'value_text': '阴性',
      'value_qualitative': 1,
    });
    final item = (await db.query('lab_items',
            where: 'id = ?', whereArgs: ['qualitative-item']))
        .single;
    expect(item['value'], isNull);
    expect(item['value_text'], '阴性');
    expect(item['value_qualitative'], 1);
    expect(
      (await db.query('lab_wide', where: 'lab_id = ?', whereArgs: [labId]))
          .single['m_FOB'],
      isNull,
    );
  });

  test('rebuildAll：由长表回填宽表（迁移/备份导入路径）', () async {
    // 直接写长表，模拟旧库/备份导入（无宽表行）
    await db.insert('labs', {
      'id': 'legacy-1',
      'date': '2026-09-01',
      'source': 'import',
      'created_at': DateTime.now().toIso8601String(),
    });
    await db.insert('lab_items', {
      'id': 'legacy-item-1',
      'lab_id': 'legacy-1',
      'name_norm': '超敏C反应蛋白',
      'name_raw': '超敏C反应蛋白',
      'value': 7.5,
      'unit': 'mg/L',
    });

    final rebuilt = await LabWideWriter.rebuildAll(db);
    expect(rebuilt, 1);
    final wide = await db
        .query('lab_wide', where: 'lab_id = ?', whereArgs: ['legacy-1']);
    expect(wide.single['m_CRP'], closeTo(7.5, 1e-9));

    // 幂等：再跑一次不新增行
    expect(await LabWideWriter.rebuildAll(db), 1);
    expect((await db.query('lab_wide')).length, 1);
  });

  test('字典 40 项列名唯一且全部以 m_ 开头', () async {
    final names = <String>{};
    for (final m in kLabDictionary) {
      final col = labWideColumnName(m.code);
      expect(col.startsWith('m_'), isTrue);
      expect(names.add(col), isTrue, reason: '列名碰撞：${m.code} → $col');
    }
    expect(names.length, 40);
    expect(labWideColumnName('LDL-C'), 'm_LDL_C');
  });

  test('LabRepository.wideRow 可读回宽表值', () async {
    final id = await repo.insert(
      date: '2026-10-07',
      items: [item('甘油三酯', 1.8, 'mmol/L')],
    );
    final row = await repo.wideRow(id);
    expect(row['lab_id'], id);
    expect((row['values'] as Map)['m_TG'], closeTo(1.8, 1e-9));
    expect(await repo.wideRow('missing-id'), isEmpty);
  });
}
