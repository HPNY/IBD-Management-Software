import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/exam/activity_score.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// V13-12：activity_score 三拆与 SES-CD 0–56 口径。
///
/// 覆盖：量程边界（56 通过 / 57 标超出量程）、分段四档、非 SES-CD 无分段、
/// 类型推断、原文逐字保留、旧行（仅 score 列）读取不报错、v14→v15 迁移幂等。
void main() {
  group('SES-CD 量程与分段（0–56）', () {
    test('56 在量程内；57 标「超出量程」但不拒绝保存', () {
      const ok = ActivityScore(
        type: ExamScoreType.sesCd,
        value: 56,
        raw: 'SES-CD 56',
      );
      expect(ok.outOfRange, isFalse);
      expect(ok.bandLabel, '≥16 重度');
      expect(ok.display, 'SES-CD 56 · ≥16 重度');

      final over =
          ActivityScore.fromInput('SES-CD 57', type: ExamScoreType.sesCd);
      expect(over, isNotNull);
      expect(over!.value, 57);
      expect(over.raw, 'SES-CD 57');
      expect(over.outOfRange, isTrue);
      expect(over.bandLabel, kScoreOutOfRange);
      expect(over.display, 'SES-CD 57 · 超出量程');
    });

    test('分段边界：0/2 静止缓解、3/6 轻度、7/15 中度、16/56 重度', () {
      expect(sesCdBand(0), '0–2 静止/缓解');
      expect(sesCdBand(2), '0–2 静止/缓解');
      expect(sesCdBand(3), '3–6 轻度');
      expect(sesCdBand(6), '3–6 轻度');
      expect(sesCdBand(7), '7–15 中度');
      expect(sesCdBand(15), '7–15 中度');
      expect(sesCdBand(16), '≥16 重度');
      expect(sesCdBand(kSesCdMax), '≥16 重度');
      expect(sesCdBand(null), isNull);
    });

    test('负值算超出量程；有类型无值时给「分段缺失」', () {
      expect(sesCdBand(-1), kScoreOutOfRange);
      const noValue = ActivityScore(
        type: ExamScoreType.sesCd,
        raw: '未提供',
      );
      expect(noValue.hasValue, isFalse);
      expect(noValue.outOfRange, isFalse);
      expect(noValue.bandLabel, kScoreBandMissing);
      expect(noValue.display, 'SES-CD 未提供 · 分段缺失');
    });
  });

  group('非 SES-CD 评分', () {
    test('IBUS-SAS 无统一分段 → 分段缺失，数值仍记录', () {
      final s = ActivityScore.fromInput(
        'IBUS-SAS 86',
        type: ExamScoreType.ibusSas,
      );
      expect(s!.value, 86);
      expect(s.bandLabel, kScoreBandMissing);
      expect(s.display, 'IBUS-SAS 86 · 分段缺失');
    });

    test('Limberg 罗马数字转数值，原文逐字保留', () {
      expect(inferType('Limberg II', null), ExamScoreType.limberg);
      final a =
          ActivityScore.fromInput('Limberg II', type: ExamScoreType.limberg);
      expect(a!.value, 2);
      expect(a.raw, 'Limberg II');
      expect(a.bandLabel, kScoreBandMissing);
    });

    test('其他评分按原文记录，无分段', () {
      final a =
          ActivityScore.fromInput('粪便钙卫蛋白 320', type: ExamScoreType.other);
      expect(a!.value, 320);
      expect(a.display, 'OTHER 320 · 分段缺失');
    });
  });

  group('类型推断与原文保留', () {
    test('关键词推断：SES-CD / IBUS-SAS / Limberg / 其他', () {
      expect(inferType('SES-CD 12', null), ExamScoreType.sesCd);
      expect(inferType('ses-cd：12', null), ExamScoreType.sesCd);
      expect(inferType('IBUS-SAS 86', null), ExamScoreType.ibusSas);
      expect(inferType('Limberg III', null), ExamScoreType.limberg);
      expect(inferType(null, '肠镜 SESCD 8'), ExamScoreType.sesCd);
      expect(inferType('12 分', null), ExamScoreType.other);
    });

    test('examScoreTypeFromCode 兼容旧编码写法', () {
      expect(examScoreTypeFromCode('SES-CD'), ExamScoreType.sesCd);
      expect(examScoreTypeFromCode('ses_cd'), ExamScoreType.sesCd);
      expect(examScoreTypeFromCode('IBUSSAS'), ExamScoreType.ibusSas);
      expect(examScoreTypeFromCode('limberg'), ExamScoreType.limberg);
      expect(examScoreTypeFromCode(null), ExamScoreType.other);
      expect(examScoreTypeFromCode(''), ExamScoreType.other);
    });

    test('fromInput 逐字保留原文；显式类型也不猜数值', () {
      final a =
          ActivityScore.fromInput('SES-CD 12', type: ExamScoreType.sesCd)!;
      expect(a.raw, 'SES-CD 12');
      expect(a.value, 12);

      final b = ActivityScore.fromInput('12 分', type: ExamScoreType.sesCd);
      expect(b!.raw, '12 分');
      expect(b.value, isNull);
      expect(b.bandLabel, kScoreBandMissing);

      expect(ActivityScore.fromInput('   '), isNull);
      expect(ActivityScore.fromInput(null), isNull);
    });
  });

  group('ActivityScore.ofRow 读取存储行', () {
    test('新数据：三列齐全按列取值，raw 原样', () {
      final s = ActivityScore.ofRow(<String, dynamic>{
        'score_type': 'SES-CD',
        'score_value': 12.0,
        'score_raw': 'SES-CD 12（狭窄项另计）',
      })!;
      expect(s.type, ExamScoreType.sesCd);
      expect(s.value, 12);
      expect(s.raw, 'SES-CD 12（狭窄项另计）');
      expect(s.display, 'SES-CD 12 · 7–15 中度');
    });

    test('旧数据（只有 score 列）不报错：类型推断、raw 原样', () {
      final legacy =
          ActivityScore.ofRow(<String, dynamic>{'score': 'SES-CD 12'})!;
      expect(legacy.type, ExamScoreType.sesCd);
      expect(legacy.value, 12);
      expect(legacy.raw, 'SES-CD 12');

      final qualitative =
          ActivityScore.ofRow(<String, dynamic>{'score': '阴性'})!;
      expect(qualitative.type, ExamScoreType.other);
      expect(qualitative.value, isNull);
      expect(qualitative.raw, '阴性');
      expect(qualitative.display, 'OTHER 阴性 · 分段缺失');
    });

    test('无任何评分信息返回 null（不伪造）', () {
      expect(
          ActivityScore.ofRow(
              <String, dynamic>{'id': 'x', 'date': '2026-01-01'}),
          isNull);
      expect(
        ActivityScore.ofRow(<String, dynamic>{'score': null, 'findings': null}),
        isNull,
      );
    });
  });

  test('v14 → v15：旧 exams 无评分列，迁移保留原文、推断类型、幂等', () async {
    sqfliteFfiInit();
    final factory = databaseFactoryFfi;
    final path = p.join(
      await factory.getDatabasesPath(),
      'ibders_migration_v14_v15_test.db',
    );
    await factory.deleteDatabase(path);
    addTearDown(() => factory.deleteDatabase(path));

    var db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 14,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE exams (
              id TEXT PRIMARY KEY,
              date TEXT NOT NULL,
              type TEXT NOT NULL,
              body_part TEXT,
              findings TEXT,
              diagnosis TEXT,
              score TEXT,
              comparison TEXT,
              created_at TEXT NOT NULL
            )
          ''');
          Future<void> seed(String id, String? score) => db.insert('exams', {
                'id': id,
                'date': '2026-12-01',
                'type': '腹部超声',
                'score': score,
                'created_at': '2026-12-01T00:00:00.000',
              });
          await seed('a', 'SES-CD 12');
          await seed('b', '12');
          await seed('c', '阴性');
          await seed('d', '12 分');
          await seed('e', null);
        },
      ),
    );
    await db.close();

    db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 15,
        onUpgrade: (db, from, to) async {
          if (from < 15) await LocalDb.instance.addExamScoreColumns(db);
        },
      ),
    );
    addTearDown(() => db.close());

    final cols = (await db.rawQuery('PRAGMA table_info(exams)'))
        .map((c) => '${c['name']}')
        .toSet();
    expect(
      cols,
      containsAll(<String>[
        'score_type',
        'score_value',
        'score_raw',
        'score_table_version',
      ]),
    );

    final rows = await db.query('exams', orderBy: 'id');
    final byId = {for (final r in rows) '${r['id']}': r};

    // 原文原样保留；旧 score 列不动（兼容旧版本读取）。
    expect(byId['a']!['score_raw'], 'SES-CD 12');
    expect(byId['a']!['score_type'], 'SES-CD');
    expect(byId['a']!['score_value'], isNull);
    expect(byId['a']!['score'], 'SES-CD 12');

    // 整体是数字的原文回填数值；其余一律不猜。
    expect(byId['b']!['score_type'], 'OTHER');
    expect((byId['b']!['score_value'] as num).toDouble(), 12);
    expect(byId['c']!['score_raw'], '阴性');
    expect(byId['c']!['score_value'], isNull);
    expect(byId['d']!['score_value'], isNull);
    expect(byId['e']!['score_raw'], isNull);
    expect(byId['e']!['score_type'], '');

    // 迁移后读取语义正确。
    final a = ActivityScore.ofRow(byId['a']!)!;
    expect(a.type, ExamScoreType.sesCd);
    expect(a.value, 12);
    expect(a.display, 'SES-CD 12 · 7–15 中度');
    final c = ActivityScore.ofRow(byId['c']!)!;
    expect(c.raw, '阴性');
    expect(c.value, isNull);

    // 幂等：重复调用不报错、列数不变。
    await LocalDb.instance.addExamScoreColumns(db);
    final after = await db.rawQuery('PRAGMA table_info(exams)');
    expect(after.length, cols.length);
  });
}
