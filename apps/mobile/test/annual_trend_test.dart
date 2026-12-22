import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/report/annual_report.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

Future<void> _lab(Database db, String id, String date) async {
  await db.insert('labs', {
    'id': id,
    'date': date,
    'hospital': '本院',
    'source': 'manual',
    'date_source': '',
    'created_at': '2026-01-01T00:00:00',
  });
}

Future<void> _item(
  Database db,
  String id,
  String labId,
  String name,
  Object? value, {
  String unit = 'mg/L',
  String valueText = '',
  int qualitative = 0,
  String op = '',
}) async {
  await db.insert('lab_items', {
    'id': id,
    'lab_id': labId,
    'name_norm': name,
    'name_raw': name,
    'value': value,
    'unit': unit,
    'value_text': valueText,
    'value_qualitative': qualitative,
    'value_operator': op,
  });
}

void main() {
  setUpAll(sqfliteFfiInit);

  test('R14-08：年度趋势只取当年可比数值，按日期升序并给出摘要', () async {
    final db = await openTestDb('ibders_annual_trend_basic');
    await _lab(db, 'L1', '2025-12-31');
    await _item(db, 'I1', 'L1', '超敏C反应蛋白', 99.0); // 去年，排除
    await _lab(db, 'L2', '2026-01-05');
    await _item(db, 'I2', 'L2', '超敏C反应蛋白', 18.0);
    await _lab(db, 'L3', '2026-06-01');
    await _item(db, 'I3', 'L3', '超敏C反应蛋白', 6.5);
    await _lab(db, 'L4', '2026-12-31');
    await _item(db, 'I4', 'L4', '超敏C反应蛋白', 12.0);
    await _lab(db, 'L5', '2027-01-02');
    await _item(db, 'I5', 'L5', '超敏C反应蛋白', 30.0); // 次年，排除

    final series = await AnnualTrendBuilder(
      labs: LabSeriesRepository(database: db),
    ).build(year: 2026);
    expect(series, hasLength(1));
    final s = series.single;
    expect(s.metric, '超敏C反应蛋白');
    expect(s.points.map((p) => p.date),
        ['2026-01-05', '2026-06-01', '2026-12-31']);
    expect(s.points.map((p) => p.value), [18.0, 6.5, 12.0]);
    expect(s.hasEnough, isTrue);
    expect(s.min, 6.5);
    expect(s.max, 18.0);
    expect(s.summary, '3 个点 · min 6.5 · max 18');
    expect(s.unit, 'mg/L');
    await db.close();
  });

  test('R14-08：运算符/定性结果不进曲线，单点指标仍返回但 hasEnough 为 false', () async {
    final db = await openTestDb('ibders_annual_trend_filter');
    await _lab(db, 'L1', '2026-02-01');
    await _item(db, 'I1', 'L1', '粪便钙卫蛋白', 1800.0, valueText: '>1800', op: '>');
    await _item(db, 'I2', 'L1', '粪便隐血', null,
        unit: '', valueText: '阴性', qualitative: 1);
    await _lab(db, 'L2', '2026-03-01');
    await _item(db, 'I3', 'L2', '血红蛋白', 105.0, unit: 'g/L');

    final series = await AnnualTrendBuilder(
      labs: LabSeriesRepository(database: db),
      metrics: const ['粪便钙卫蛋白', '粪便隐血', '血红蛋白', '血沉'],
    ).build(year: 2026);

    expect(series.map((s) => s.metric), ['血红蛋白']);
    final hb = series.single;
    expect(hb.hasEnough, isFalse);
    expect(hb.points.single.date, '2026-03-01');
    expect(hb.summary, '1 个点 · min 105 · max 105');
    expect(hb.unit, 'g/L');
    await db.close();
  });

  test('R14-08：formatNum 去掉无意义小数位但保留有效精度', () {
    expect(formatNum(18.0), '18');
    expect(formatNum(6.5), '6.5');
    expect(formatNum(6.55), '6.55');
    expect(formatNum(0), '0');
  });
}
