import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/records/disease_facts.dart';
import 'package:ibd_mobile/core/records/record_repositories.dart';
import 'package:ibd_mobile/features/records/disease_page.dart';

class _FakeDiseaseRepo extends DiseaseEventRepository {
  _FakeDiseaseRepo({List<Map<String, dynamic>>? rows}) : _rows = rows ?? [];

  final List<Map<String, dynamic>> _rows;
  final List<Map<String, dynamic>> inserted = [];
  int _seq = 0;

  @override
  Future<List<Map<String, dynamic>>> listAll({String? type}) async {
    final code = diseaseEventTypeFromCode(type)?.code;
    if (type != null && type.trim().isNotEmpty && code == null) return const [];
    final list = code == null
        ? [..._rows]
        : [
            for (final r in _rows)
              if (r['event_type'] == code) r
          ];
    list.sort((a, b) => '${b['event_date']}'.compareTo('${a['event_date']}'));
    return list;
  }

  @override
  Future<String> insert({
    required String date,
    String? type,
    String? description,
    String? note,
  }) async {
    final day = date.trim();
    if (day.isEmpty) {
      throw ArgumentError.value(date, 'diseaseEvent', '疾病事件必须填写发生日期');
    }
    final row = {
      'id': 'D${_seq++}',
      'event_date': day,
      'event_type': diseaseEventTypeOrDefault(type).code,
      'description':
          (description ?? '').trim().isEmpty ? null : description!.trim(),
      'note': (note ?? '').trim().isEmpty ? null : note!.trim(),
      'created_at': '2026-01-01T00:00:00.000',
    };
    inserted.add(row);
    _rows.add(row);
    return '${row['id']}';
  }
}

Map<String, dynamic> _row({
  required String date,
  required String type,
  String? description,
  String? note,
  String id = 'D1',
}) =>
    {
      'id': id,
      'event_date': date,
      'event_type': type,
      'description': description,
      'note': note,
      'created_at': '${date}T00:00:00.000',
    };

Future<void> _pump(WidgetTester tester, Widget page) async {
  await tester.pumpWidget(MaterialApp(home: page));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('空库显示空态与边界说明', (tester) async {
    await _pump(tester, DiseaseEventPage(repo: _FakeDiseaseRepo()));
    expect(find.text('暂无疾病事件。\n记录确诊 / 复发 / 并发症后，时间轴会自动出现。'), findsOneWidget);
    expect(find.text('记录一次疾病事件'), findsOneWidget);
    expect(find.textContaining('不给治疗建议'), findsOneWidget);
  });

  testWidgets('列表按类型筛选，空描述显示「未填写描述」', (tester) async {
    final repo = _FakeDiseaseRepo(
      rows: [
        _row(date: '2026-05-01', type: 'relapse', description: '腹痛反复'),
        _row(date: '2026-01-01', type: 'diagnosis', id: 'D2'),
      ],
    );
    await _pump(tester, DiseaseEventPage(repo: repo));
    expect(find.text('腹痛反复'), findsOneWidget);
    expect(find.text('未填写描述'), findsOneWidget);
    expect(find.text('确诊 1'), findsOneWidget);

    await tester.tap(find.text('确诊 1'));
    await tester.pump();
    expect(find.text('腹痛反复'), findsNothing);
    expect(find.text('未填写描述'), findsOneWidget);
  });

  testWidgets('记录一次疾病事件：保存后写入仓储并出现在列表', (tester) async {
    final repo = _FakeDiseaseRepo();
    await _pump(tester, DiseaseEventPage(repo: repo));

    await tester.tap(find.text('记录一次疾病事件'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('记录一次疾病事件'), findsWidgets);

    // 日期必填：先空提交，出现校验提示。
    await tester.tap(find.text('保存'));
    await tester.pump();
    expect(find.text('请填写事件日期'), findsOneWidget);

    // 页面顶部新增了搜索框（也是 TextField），所以字段必须限定在弹窗内取：
    // 0=日期、1=描述、2=备注（DropdownButtonFormField 不算 TextField）。
    final dialogFields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(dialogFields.at(0), '2026-07-01');
    await tester.enterText(dialogFields.at(1), '确诊当日行肠镜');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(repo.inserted, hasLength(1));
    expect(repo.inserted.first['event_date'], '2026-07-01');
    expect(repo.inserted.first['event_type'], 'diagnosis');
    expect(repo.inserted.first['description'], '确诊当日行肠镜');
    expect(find.text('确诊当日行肠镜'), findsOneWidget);
    expect(find.textContaining('已记录一次确诊'), findsOneWidget);
  });
}
