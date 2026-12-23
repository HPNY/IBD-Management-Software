// R14-12：就诊摘要补患者信息与近期检查段 + 分享 / 复制。
//
// 约定：widget 测试必须注入 loader / 回调（真实 sqflite 在 FakeAsync 下永不返回），
// 且禁止 pumpAndSettle（会永久挂起），只 pump 固定次数。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/records/encounter_facts.dart';
import 'package:ibd_mobile/features/analysis/clinical_pages.dart';

import 'support/advisory_copy_guard.dart';

const List<Map<String, dynamic>> _kSampleExams = [
  {
    'date': '2026-01-05',
    'type': '肠镜',
    'body_part': '全结肠',
    'diagnosis': '黏膜愈合',
  },
  {
    'date': '2026-03-11',
    'type': '超声',
    'body_part': '腹部',
    'diagnosis': '',
  },
];

String _sampleSummary() => composeVisitSummary(
      localId: 'abcdef0123456789',
      latestNutrition: {
        'record_date': '2026-12-01',
        'weight_kg': 62.0,
        'height_cm': 170.5,
      },
      exams: _kSampleExams,
      encounterLine: '最近就诊：2026-11-20 · 门诊 · 消化内科',
      medLine: '美沙拉嗪 1g 每日三次',
      labs: const [
        {'date': '2026-10-30', 'key': 'crp', 'value': '3.2'},
      ],
      labValueLine: 'CRP=3.2 mg/L',
      injections: const [],
      symptom: null,
      now: DateTime(2026, 12, 22),
    );

Future<void> _pumpPage(
  WidgetTester tester, {
  required VisitSummaryLoader loader,
  VisitSummaryShare? share,
  VisitSummaryCopy? copy,
}) async {
  tester.view.physicalSize = const Size(390, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: VisitSummaryPage(loader: loader, share: share, copy: copy),
    ),
  );
  // 禁止 pumpAndSettle；固定 pump 三次让异步 loader 落地。
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

String _pageText(WidgetTester tester) =>
    tester.widget<SelectableText>(find.byType(SelectableText)).data ?? '';

void main() {
  group('R14-12 患者基本信息段', () {
    test('本机没有姓名/性别/年龄时写「未填写」，不编造', () {
      final joined = patientInfoLines().join('\n');
      expect(joined, contains('姓名：未填写'));
      expect(joined, contains('性别：未填写'));
      expect(joined, contains('年龄：未填写'));
      expect(joined, isNot(contains('男')));
      expect(joined, isNot(RegExp(r'\d+\s*岁')));
    });

    test('本机身份编号只留前 8 位，空值写未填写', () {
      expect(maskedLocalId(null), kUnknownInfoLabel);
      expect(maskedLocalId('   '), kUnknownInfoLabel);
      expect(maskedLocalId('abcdef0123456789'), 'abcdef01…');
      expect(maskedLocalId('abcdef01'), 'abcdef01');
    });

    test('身高体重取最近一条营养记录，整数不带小数点', () {
      final joined = patientInfoLines(
        localId: 'u-1',
        latestNutrition: {
          'record_date': '2026-12-01',
          'weight_kg': 62.0,
          'height_cm': 170.5,
        },
      ).join('\n');
      expect(joined, contains('身高 170.5 cm'));
      expect(joined, contains('体重 62 kg'));
      expect(joined, contains('（记录于 2026-12-01）'));
    });

    test('有营养记录但缺身高体重时说明缺项，不写假数值', () {
      final joined = patientInfoLines(
        latestNutrition: {'record_date': '2026-12-01'},
      ).join('\n');
      expect(joined, contains('身高/体重：未填写'));
    });
  });

  group('R14-12 近期检查段', () {
    test('无记录写「暂无检查记录」', () {
      expect(recentExamLines(const []), ['暂无检查记录']);
    });

    test('按日期倒序，每条「日期 · 类型 · 部位 · 结论」', () {
      final lines = recentExamLines(_kSampleExams);
      expect(lines, hasLength(2));
      expect(lines.first, '- 2026-03-11 · 超声 · 腹部');
      expect(lines[1], '- 2026-01-05 · 肠镜 · 全结肠 · 结论：黏膜愈合');
    });

    test('最多 5 条，超出补一行条数说明', () {
      final rows = [
        for (var i = 1; i <= 7; i++)
          {'date': '2026-01-${i.toString().padLeft(2, '0')}', 'type': '其他'},
      ];
      final lines = recentExamLines(rows);
      expect(lines, hasLength(6));
      expect(lines.last, '（仅显示最近 5 条，共 7 条）');
    });

    test('type 为空时回落六值名，不出现空段', () {
      expect(
        recentExamLines([
          {'date': '2026-02-02'},
        ]),
        ['- 2026-02-02 · 其他'],
      );
    });
  });

  group('composeVisitSummary', () {
    test('含患者基本信息与近期检查两段，且顺序固定', () {
      final text = _sampleSummary();
      expect(text, contains('【患者基本信息】'));
      expect(text, contains('【近期检查】'));
      expect(
        text.indexOf('【患者基本信息】'),
        lessThan(text.indexOf('【最近就诊】')),
      );
      expect(text, contains('本机身份编号：abcdef01…'));
      expect(text, contains('身高 170.5 cm · 体重 62 kg'));
    });

    test('页脚保留非诊断声明，且全文不含建议类措辞', () {
      final text = _sampleSummary();
      expect(text, contains('非诊断、非治疗建议'));
      expect(advisoryHitsIn(text), isEmpty);
    });

    test('只搬运检查原值，不生成判断句', () {
      final text = composeVisitSummary(
        exams: const [
          {
            'date': '2026-03-11',
            'type': '超声',
            'body_part': '腹部',
            'diagnosis': '肠壁增厚',
          },
        ],
        now: DateTime(2026, 12, 22),
      );
      expect(text, contains('结论：肠壁增厚'));
      expect(text, isNot(contains('提示')));
      expect(text, isNot(contains('考虑')));
    });

    test('护栏自检：原样搬运的医生原文能被检出，且不被删除或改写', () {
      final text = composeVisitSummary(
        medLine: '建议停药观察',
        now: DateTime(2026, 12, 22),
      );
      expect(text, contains('建议停药观察'));
      expect(advisoryHitsIn(text), ['建议停药']);
    });
  });

  group('VisitSummaryPage 分享 / 复制', () {
    testWidgets('注入 loader：页面显示患者信息与近期检查段', (tester) async {
      await _pumpPage(tester, loader: () async => _sampleSummary());
      final text = _pageText(tester);
      expect(text, contains('【患者基本信息】'));
      expect(text, contains('【近期检查】'));
      expect(text, contains('- 2026-03-11 · 超声 · 腹部'));
      expect(find.text('分享摘要'), findsOneWidget);
      expect(find.text('复制摘要'), findsOneWidget);
    });

    testWidgets('分享按钮走注入的 share 回调，分享完整摘要文本', (tester) async {
      String? shared;
      await _pumpPage(
        tester,
        loader: () async => _sampleSummary(),
        share: (t) async => shared = t,
      );
      await tester.tap(find.text('分享摘要'));
      await tester.pump();
      expect(shared, isNotNull);
      expect(shared, contains('【患者基本信息】'));
      expect(shared, contains('【近期检查】'));
    });

    testWidgets('复制按钮走注入的 copy 回调并给出可见反馈', (tester) async {
      String? copied;
      await _pumpPage(
        tester,
        loader: () async => _sampleSummary(),
        copy: (t) async => copied = t,
      );
      await tester.tap(find.text('复制摘要'));
      await tester.pump();
      await tester.pump();
      expect(copied, isNotNull);
      expect(copied, contains('【近期检查】'));
      expect(find.text('已复制摘要文本'), findsOneWidget);
    });

    testWidgets('loader 失败时显示失败提示，不显示空白摘要', (tester) async {
      await _pumpPage(
        tester,
        loader: () async => throw StateError('db closed'),
      );
      expect(find.textContaining('生成失败：Bad state'), findsOneWidget);
      expect(find.text('生成失败，可点「重新生成」重试'), findsOneWidget);
      expect(find.byType(SelectableText), findsNothing);
    });
  });
}
