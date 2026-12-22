/// R14-11：发作预警评估记录的落库层（PRD §2.7.3）。
///
/// 每次评估只存「时间 / 级别 / 触发项 / 提示」，不存诊断结论、不存置信度；
/// 级别只接受 green / yellow / red 三值，认不出来的值直接拒绝（不猜）。
library;

import 'dart:convert';

import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/flare/flare_service.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';

/// 预警级别编码（与 `FlareLevel.name` 一致）。
String flareLevelCode(FlareLevel level) => level.name;

/// 反查级别；空值或未知值返回 null（由调用方决定如何显示，不静默当成绿色）。
FlareLevel? flareLevelFromCode(String? code) {
  switch ((code ?? '').trim()) {
    case 'green':
      return FlareLevel.green;
    case 'yellow':
      return FlareLevel.yellow;
    case 'red':
      return FlareLevel.red;
    default:
      return null;
  }
}

const Map<String, String> kFlareLevelLabels = {
  'green': '正常',
  'yellow': '关注',
  'red': '警告',
};

/// 级别显示文案；未知编码原样显示（保留可追溯性），空值显示「未标注」。
String flareLevelLabelOf(String? code) {
  final level = flareLevelFromCode(code);
  if (level != null) return kFlareLevelLabels[level.name]!;
  final raw = (code ?? '').trim();
  return raw.isEmpty ? '未标注' : raw;
}

/// 一条评估记录。reasons 是「依据」列表，落库为 JSON 数组。
class FlareAssessment {
  FlareAssessment({
    required this.id,
    required this.assessedAt,
    required this.level,
    required this.headline,
    required this.reasons,
    required this.advice,
  });

  final String id;
  final String assessedAt;
  final String level;
  final String headline;
  final List<String> reasons;
  final String advice;

  /// 级别文案（未知编码原样显示）。
  String get levelLabel => flareLevelLabelOf(level);

  FlareLevel? get parsedLevel => flareLevelFromCode(level);

  factory FlareAssessment.fromRow(Map<String, dynamic> row) => FlareAssessment(
        id: '${row['id'] ?? ''}',
        assessedAt: '${row['assessed_at'] ?? ''}',
        level: '${row['level'] ?? ''}',
        headline: '${row['headline'] ?? ''}',
        reasons: decodeFlareReasons(row['reasons']),
        advice: '${row['advice'] ?? ''}',
      );
}

/// reasons 列可能是 JSON 数组字符串、普通字符串或 null，统一还原成列表。
List<String> decodeFlareReasons(Object? raw) {
  if (raw is List) {
    return raw.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList();
  }
  final text = '${raw ?? ''}'.trim();
  if (text.isEmpty) return const [];
  if (text.startsWith('[')) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is List) {
        return decoded
            .map((e) => '$e'.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
    } catch (_) {
      // 历史脏数据：按原文一行返回，不丢信息。
      return [text];
    }
  }
  return [text];
}

class FlareAssessmentRepository {
  FlareAssessmentRepository({Database? database}) : _dbOverride = database;

  static const String table = 'flare_assessments';

  final Database? _dbOverride;

  Future<Database> get _db async {
    final injected = _dbOverride;
    if (injected != null) return injected;
    return LocalDb.instance.database;
  }

  /// 落库一次评估；返回新记录 id。
  Future<String> insert({
    required String level,
    required String headline,
    required List<String> reasons,
    required String advice,
    DateTime? at,
  }) async {
    final parsed = flareLevelFromCode(level);
    if (parsed == null) {
      throw ArgumentError.value(
        level,
        'level',
        '预警级别必须是 green / yellow / red 之一',
      );
    }
    final db = await _db;
    final id = const Uuid().v4();
    await db.insert(table, {
      'id': id,
      'assessed_at': (at ?? DateTime.now()).toIso8601String(),
      'level': parsed.name,
      'headline': headline.trim(),
      'reasons': jsonEncode(
        reasons.map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
      ),
      'advice': advice.trim(),
      'created_at': DateTime.now().toIso8601String(),
    });
    return id;
  }

  /// 最近若干条评估（新的在前）。
  Future<List<FlareAssessment>> listAll({int limit = 20}) async {
    final db = await _db;
    final rows = await db.query(
      table,
      orderBy: 'assessed_at DESC, created_at DESC',
      limit: limit <= 0 ? null : limit,
    );
    return rows.map(FlareAssessment.fromRow).toList();
  }

  Future<int> count() async {
    final db = await _db;
    final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM $table');
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  /// 只清本机评估记录，不动症状/排便/检验原始数据。
  Future<int> clear() async {
    final db = await _db;
    return db.delete(table);
  }
}
