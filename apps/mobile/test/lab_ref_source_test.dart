import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/lab/lab_dictionary.dart';
import 'package:ibd_mobile/core/lab/lab_panels.dart';
import 'package:ibd_mobile/core/lab/lab_ref_source.dart';
import 'package:ibd_mobile/features/lab/lab_entry_page.dart';

import 'support/test_db.dart';

/// V13-09：LabItem 参考范围来源优先级（pdf / mapping）。
///
/// 验收（docs/PRD-v1.3-工作清单.md:57）：
/// 1) PDF 自带范围时 refSource=pdf 且值等于原文；
/// 2) 缺失时 refSource=mapping 且回退默认；
/// 3) 并存时展示 PDF 值并有来源标记。
void main() {
  group('解析优先级', () {
    test('PDF 未提供范围 → refSource=mapping 且回退映射表默认值', () {
      final r = resolveRefRange(mappingMin: 40, mappingMax: 55);
      expect(r.source, RefSource.mapping);
      expect(r.refMin, 40);
      expect(r.refMax, 55);
      expect(r.displayRef, '40–55');
      expect(r.sourceLabel, '来自映射表');
      expect(r.note, contains('映射表'));
    });

    test('PDF 自带范围 → refSource=pdf 且值等于报告原文', () {
      final r = resolveRefRange(
        mappingMin: 40,
        mappingMax: 55,
        pdf: const PdfRefRange(min: 35, max: 50, text: '35–50'),
      );
      expect(r.source, RefSource.pdf);
      expect(r.refMin, 35);
      expect(r.refMax, 50);
      expect(r.displayRef, '35–50');
      expect(r.sourceLabel, '报告原文');
      // 并存：映射侧值不丢，仅作兜底展示
      expect(r.mappingMin, 40);
      expect(r.mappingMax, 55);
      expect(r.partialPdf, isFalse);
    });

    test('并存时展示 PDF 值：LabItemSpec 判定用 PDF 上限', () {
      const spec = LabItemSpec(
        nameNorm: '白蛋白',
        unit: 'g/L',
        refMin: 40,
        refMax: 55,
      );
      final withPdf = spec.withPdfRange(
        const PdfRefRange(min: 35, max: 50, text: '35–50'),
      );
      expect(withPdf.displayRef, '35–50');
      expect(withPdf.effectiveRefSource, RefSource.pdf);
      expect(withPdf.refSourceLabel, '报告原文');
      expect(withPdf.flagOf(52), 'high');
      // 映射侧值原样保留，未被覆盖
      expect(withPdf.refMin, 40);
      expect(withPdf.refMax, 55);
      expect(withPdf.refDisplayNote, contains('报告原文'));
    });

    test('PDF 只给一侧边界 → 另一侧沿用映射值并标 partialPdf', () {
      final r = resolveRefRange(
        mappingMin: 40,
        mappingMax: 55,
        pdf: const PdfRefRange(max: 50, text: '<50'),
      );
      expect(r.source, RefSource.pdf);
      expect(r.refMax, 50);
      expect(r.refMin, 40);
      expect(r.partialPdf, isTrue);
      expect(r.displayRef, '40–50');
      expect(r.note, contains('沿用映射表'));
    });

    test('定性结果 → 不参与数值比较，参考范围留空', () {
      final r = resolveRefRange(
        mappingMin: 0,
        mappingMax: 1,
        pdf: const PdfRefRange(text: '阴性', qualitative: true),
      );
      expect(r.qualitative, isTrue);
      expect(r.source, RefSource.pdf);
      expect(r.refMin, isNull);
      expect(r.refMax, isNull);
      expect(r.displayRef, '');
      expect(r.note, contains('定性'));

      const spec = LabItemSpec(
        nameNorm: '粪便隐血',
        unit: '',
        refMin: 0,
        refMax: 1,
      );
      final q = spec.withPdfRange(
        const PdfRefRange(text: '阴性', qualitative: true),
      );
      expect(q.flagOf(5), isNull);
      expect(q.displayRef, '');
    });

    test('字典中 pdf 来源但无区间 → 展示空且不误标映射表', () {
      final fob = labMetricByCode('FOB')!;
      final spec = fob.toLabItemSpec();
      expect(fob.refSource, 'pdf');
      expect(spec.effectiveRefSource, RefSource.pdf);
      expect(spec.displayRef, '');
      expect(spec.refSourceLabel, '报告原文');
    });

    test('formatRefRange 覆盖四种形态', () {
      expect(formatRefRange(40, 55), '40–55');
      expect(formatRefRange(null, 5), '<5');
      expect(formatRefRange(90, null), '>90');
      expect(formatRefRange(null, null), '');
      expect(formatRefRange(5.0, 5.0), '5–5');
    });

    test('RefSource.parse 兼容入库值与中文标签', () {
      expect(RefSource.parse('pdf'), RefSource.pdf);
      expect(RefSource.parse('报告原文'), RefSource.pdf);
      expect(RefSource.parse('mapping'), RefSource.mapping);
      expect(RefSource.parse(null), RefSource.mapping);
      expect(RefSource.parse('未知值'), RefSource.mapping);
    });
  });

  group('UI 来源标记', () {
    testWidgets('并存展示 PDF 值并标「报告原文」，缺失标「来自映射表」', (tester) async {
      tester.view.physicalSize = const Size(390, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: LabEntryPage(
            labRepo: LabRepository(database: null),
            seedParsedItems: const [
              {
                'nameNorm': '白蛋白',
                'nameRaw': 'ALB',
                'value': 38,
                'valueText': '38',
                'unit': 'g/L',
                'refMin': 35,
                'refMax': 50,
              },
            ],
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // 白蛋白映射表默认 40–55，报告原文 35–50 → 展示 PDF 值 + 来源标记
      expect(find.textContaining('参考 35–50（报告原文）'), findsOneWidget);
      // 血红蛋白未提供报告范围 → 回退映射表并标注来源
      expect(
        find.textContaining('参考 130–175（来自映射表）'),
        findsOneWidget,
      );
      expect(find.textContaining('参考范围：报告原文'), findsWidgets);
    });
  });

  group('落库与迁移', () {
    test('refSource=pdf 随记录入库并可读回；缺字段默认 mapping', () async {
      final db = await openTestDb('lab_ref_source_roundtrip');
      final repo = LabRepository(database: db);
      final labId = await repo.insert(
        date: '2026-12-01',
        hospital: '测试医院',
        items: [
          {
            'nameNorm': '白蛋白',
            'nameRaw': 'ALB',
            'value': 38.0,
            'unit': 'g/L',
            'refMin': 35,
            'refMax': 50,
            'refSource': 'pdf',
            'refText': '35–50',
            'flag': 'low',
          },
          {
            'nameNorm': '血红蛋白',
            'nameRaw': 'Hb',
            'value': 120.0,
            'unit': 'g/L',
            'refMin': 130,
            'refMax': 175,
            'flag': 'low',
          },
        ],
      );
      final all = await repo.listAll();
      final lab = all.firstWhere((l) => l['id'] == labId);
      final items = (lab['items'] as List).cast<Map<String, dynamic>>();
      final alb = items.firstWhere((i) => i['name_norm'] == '白蛋白');
      expect(alb['ref_source'], 'pdf');
      expect(alb['ref_text'], '35–50');
      expect(alb['ref_min'], 35);
      expect(alb['ref_max'], 50);
      final hb = items.firstWhere((i) => i['name_norm'] == '血红蛋白');
      expect(hb['ref_source'], 'mapping');
      expect(hb['ref_text'], isNull);

      // 宽表不受影响：同一事务双写仍然生效
      final wide = await repo.wideRow(labId);
      final values = (wide['values'] as Map).cast<String, dynamic>();
      expect(values['m_ALB'], 38.0);
      expect(values['m_HB'], 120.0);

      await db.close();
    });

    test('v11 → v12 迁移：补 ref_source/ref_text，历史行默认 mapping 且幂等', () async {
      sqfliteFfiInit();
      final factory = databaseFactoryFfi;
      final dbPath = p.join(
        await factory.getDatabasesPath(),
        'ibd_lab_ref_source_migration_test.db',
      );
      await factory.deleteDatabase(dbPath);

      var db = await factory.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: 11,
          onCreate: (db, _) async {
            await db.execute('''
              CREATE TABLE lab_items (
                id TEXT PRIMARY KEY,
                lab_id TEXT NOT NULL,
                name_norm TEXT NOT NULL,
                name_raw TEXT NOT NULL,
                value REAL NOT NULL,
                unit TEXT,
                ref_min REAL,
                ref_max REAL,
                flag TEXT
              )
            ''');
          },
        ),
      );
      await db.insert('lab_items', {
        'id': 'legacy-1',
        'lab_id': 'lab-1',
        'name_norm': '白蛋白',
        'name_raw': 'ALB',
        'value': 38.0,
        'ref_min': 40,
        'ref_max': 55,
        'flag': 'low',
      });
      await db.close();

      db = await factory.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: 12,
          onUpgrade: (db, from, to) async {
            if (from < 12) await addLabItemRefSourceColumns(db);
          },
        ),
      );

      final cols = await db.rawQuery('PRAGMA table_info(lab_items)');
      final names = cols.map((c) => '${c['name']}').toSet();
      expect(names, containsAll(['ref_source', 'ref_text']));

      final rows = await db.query('lab_items');
      expect(rows.single['ref_source'], 'mapping');
      expect(rows.single['ref_text'], isNull);
      // 历史参考值不被改写
      expect(rows.single['ref_min'], 40);
      expect(rows.single['ref_max'], 55);

      // 幂等：重复执行不抛错、不改数据
      await addLabItemRefSourceColumns(db);
      final again = await db.query('lab_items');
      expect(again.single['ref_source'], 'mapping');

      await db.close();
      await factory.deleteDatabase(dbPath);
    });
  });
}
