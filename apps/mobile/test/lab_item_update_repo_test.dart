import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

import 'support/test_db.dart';

/// P1-3：单条 lab_item 的「值 + 单位」修正。
///
/// 三条口径必须同时成立，否则界面「改了没生效」：
/// ①长表 value/value_text/value_operator/value_qualitative/flag 同步；
/// ②corrected = 1 留痕；③同一事务内重写 lab_wide（宽表整行替换）。
void main() {
  late Database db;
  late LabRepository repo;

  setUp(() async {
    db = await openTestDb('ibders_lab_item_update');
    repo = LabRepository(database: db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<String> seedLab() => repo.insert(
        date: '2026-12-01',
        hospital: '某院',
        items: [
          {
            'nameNorm': '超敏C反应蛋白',
            'nameRaw': '超敏C反应蛋白',
            'value': 3.1,
            'unit': 'mg/L',
            'refMax': 5.0,
          },
        ],
      );

  Future<Map<String, dynamic>> onlyItem(String labId) async {
    final rows = await db.query('lab_items', where: 'lab_id = ?', whereArgs: [labId]);
    expect(rows, hasLength(1));
    return rows.first;
  }

  test('改数值：长表值/原文/flag/corrected 与宽表同事务一起更新', () async {
    final labId = await seedLab();
    final item = await onlyItem(labId);
    expect(item['value'], 3.1);
    expect(item['flag'], isNull);

    await repo.updateItemValue('${item['id']}', valueText: '8.8');

    final after = await onlyItem(labId);
    expect(after['value'], 8.8);
    expect(after['value_text'], '8.8');
    expect(after['value_operator'], '');
    expect(after['value_qualitative'], 0);
    // 参考上限 5.0 来自字典；8.8 > 5.0 → 偏高。
    expect(after['flag'], 'high');
    expect(after['corrected'], 1);
    // 单位没动时必须原样保留（unit == null 表示界面没碰单位）。
    expect(after['unit'], 'mg/L');

    final wide = await repo.wideRow(labId);
    final values = wide['values'] as Map<String, double>;
    expect(values['m_CRP'], 8.8);
    expect(values.values, isNot(contains(3.1)));
  });

  test('单位：null 保留、空串清空、非空改写', () async {
    final labId = await seedLab();
    final item = await onlyItem(labId);
    final id = '${item['id']}';

    await repo.updateItemValue(id, valueText: '3.1');
    expect((await onlyItem(labId))['unit'], 'mg/L');

    await repo.updateItemValue(id, valueText: '3.1', unit: '');
    expect((await onlyItem(labId))['unit'], isNull);

    await repo.updateItemValue(id, valueText: '3.1', unit: '  mg/dl  ');
    expect((await onlyItem(labId))['unit'], 'mg/dl');
  });

  test('带运算符的值不进数值比较，宽表留空', () async {
    final labId = await seedLab();
    final item = await onlyItem(labId);

    await repo.updateItemValue('${item['id']}', valueText: '>1800');

    final after = await onlyItem(labId);
    expect(after['value'], isNull);
    expect(after['value_text'], '>1800');
    expect(after['value_operator'], '>');
    expect(after['value_qualitative'], 0);
    expect(after['flag'], isNull);

    final wide = await repo.wideRow(labId);
    final values = wide['values'] as Map<String, double>;
    expect(values.containsKey('m_CRP'), isFalse);
  });

  test('定性值：value 为空、定性标记为 1、不判高低', () async {
    final labId = await seedLab();
    final item = await onlyItem(labId);

    await repo.updateItemValue('${item['id']}', valueText: '阴性');

    final after = await onlyItem(labId);
    expect(after['value'], isNull);
    expect(after['value_text'], '阴性');
    expect(after['value_qualitative'], 1);
    expect(after['flag'], isNull);
    expect(after['corrected'], 1);
  });

  test('不存在的 id 静默返回，不抛异常、不影响其它行', () async {
    final labId = await seedLab();
    await repo.updateItemValue('not-exist', valueText: '9.9');
    final after = await onlyItem(labId);
    expect(after['value'], 3.1);
    expect(after['corrected'], 0);
  });
}
