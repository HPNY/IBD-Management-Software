import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/lab/lab_value.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

import 'support/test_db.dart';

/// V13-10 落库与读取：运算符/定性值不参与数值判定、排序与宽表。
void main() {
  late Database db;
  late LabRepository repo;
  late LabSeriesRepository series;

  setUp(() async {
    db = await openTestDb('ibders_lab_value');
    repo = LabRepository(database: db);
    series = LabSeriesRepository(database: db);
  });

  tearDown(() async {
    await db.close();
  });

  test('`>1800` 入库：value 为空、原文原样、无 high 判定', () async {
    await repo.insert(
      date: '2026-12-01',
      hospital: '测试医院',
      items: [
        {
          'nameNorm': '粪便钙卫蛋白',
          'nameRaw': '粪便钙卫蛋白',
          'value': null,
          'valueText': '>1800',
          'valueOperator': '>',
          'valueQualitative': 0,
          'unit': 'μg/g',
          'refMax': 200,
          'flag': null,
        },
      ],
    );

    final all = await repo.listAll();
    final item = (all.first['items'] as List).first as Map<String, dynamic>;
    expect(item['value'], isNull);
    expect(item['value_text'], '>1800');
    expect(item['value_operator'], '>');
    expect(item['value_qualitative'], 0);
    expect(item['flag'], isNull, reason: '带运算符的值不得出现数值判断');

    // 序列：保留原文行，但不参与数值比较/排序。
    final rows = await series.seriesByName('粪便钙卫蛋白');
    expect(rows, hasLength(1));
    expect(labValueDisplay(rows.first), '>1800');
    expect(labRowComparable(rows.first), isFalse);
    expect(await series.comparableSeriesByName('粪便钙卫蛋白'), isEmpty);
  });

  test('定性「阴性」不参与数值序列', () async {
    await repo.insert(
      date: '2026-12-02',
      items: [
        {
          'nameNorm': '粪便隐血',
          'value': null,
          'valueText': '阴性',
          'valueQualitative': 1,
        },
      ],
    );
    final rows = await series.seriesByName('粪便隐血');
    expect(rows, hasLength(1));
    expect(labValueDisplay(rows.first), '阴性');
    expect(await series.comparableSeriesByName('粪便隐血'), isEmpty);
  });

  test('纯数值仍照常入库并进入宽表', () async {
    await repo.insert(
      date: '2026-12-03',
      items: [
        {
          'nameNorm': '超敏C反应蛋白',
          'value': 6.0,
          'valueText': '6',
          'unit': 'mg/L',
          'refMax': 5.0,
          'flag': 'high',
        },
      ],
    );
    final all = await repo.listAll();
    final item = (all.first['items'] as List).first as Map<String, dynamic>;
    expect(item['value'], 6.0);
    expect(item['flag'], 'high');
    final rows = await series.comparableSeriesByName('超敏C反应蛋白');
    expect(rows, hasLength(1));

    final labId = all.first['id'] as String;
    final wide = await repo.wideRow(labId);
    final wideValues = wide['values'] as Map<String, double>;
    expect(wideValues['m_CRP'], 6.0);
  });

  test('运算符值不写入宽表数值列', () async {
    final id = await repo.insert(
      date: '2026-12-04',
      items: [
        {
          'nameNorm': '粪便钙卫蛋白',
          'value': null,
          'valueText': '>1800',
          'valueOperator': '>',
        },
      ],
    );
    final wide = await repo.wideRow(id);
    final wideValues = wide['values'] as Map<String, double>;
    expect(wideValues.containsKey('m_FCP'), isFalse,
        reason: '运算符值不得被当成 1800 统计');
  });

  test('重复判定包含原文，原文不同不算重复', () async {
    Future<void> save(String text) => repo.insert(
          date: '2026-12-05',
          hospital: '同院',
          items: [
            {
              'nameNorm': '粪便钙卫蛋白',
              'value': null,
              'valueText': text,
              'valueOperator': text.startsWith('>') ? '>' : '',
            },
          ],
        );
    await save('>1800');
    await save('>1800');
    await save('阴性');
    final groups = await repo.duplicateGroups();
    expect(groups, hasLength(1));
    expect(groups.first, hasLength(2));
  });
}
