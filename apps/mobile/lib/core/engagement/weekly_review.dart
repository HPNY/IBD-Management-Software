import 'streak.dart' show dayOnly, isIsoDay, isoDayOf;

/// G1 MVP-3：每周回顾卡的事实层（纯函数，便于测试）。
///
/// 只描述本机记录里已经发生的事实：记录天数、症状均值/分布、下次排期、
/// 漏记提示。不做评分、徽章、排行、好坏评判，也不发任何网络请求。

class WeeklyFact {
  const WeeklyFact({
    required this.label,
    required this.value,
    this.comparison,
  });

  final String label;
  final String value;

  /// 与上周同期的纯数值比较（仅在两周都有记录时给出）。
  final String? comparison;
}

class WeeklyReview {
  const WeeklyReview({
    required this.weekStart,
    required this.weekEnd,
    required this.elapsedDays,
    required this.recordedDays,
    required this.missedDays,
    required this.recordedToday,
    required this.facts,
    this.nextInjectionLabel,
    this.nextRecheckLabel,
  });

  /// 本周一（本地日期）。
  final DateTime weekStart;

  /// 本周日（本地日期）。
  final DateTime weekEnd;

  /// 本周已过去的天数（含今天），1..7。
  final int elapsedDays;

  /// 本周一至今已有症状日记记录的天数（含仅补录/极简打卡）。
  final int recordedDays;

  /// 本周一至今未记录的天数。
  final int missedDays;

  /// 今天是否已有记录。
  final bool recordedToday;

  /// 仅包含本周有数据的核心症状事实。
  final List<WeeklyFact> facts;

  /// 下次注射倒计时（如「23 天」「逾期 2 天」）；无计划时为 null。
  final String? nextInjectionLabel;

  /// 下次复查倒计时（如「肠镜 · 12 天」）；无复查提醒时为 null。
  final String? nextRecheckLabel;

  bool get hasData => recordedDays > 0;

  bool get isEmpty => !hasData;

  String get headline =>
      hasData ? '本周已记录 $recordedDays / $elapsedDays 天' : '本周还没有记录';

  /// 漏记提示：只陈述事实 + 给补录出口，不惩罚、不制造焦虑。
  String? get missedHint {
    if (recordedDays == 0) return '本周前 $elapsedDays 天还没有记录。';
    if (missedDays > 0) {
      return '本周有 $missedDays 天未记录。漏记没有关系，想补记可随时补录。';
    }
    return null;
  }
}

DateTime _weekStartOf(DateTime d) =>
    DateTime(d.year, d.month, d.day - (d.weekday - 1));

double? _numOf(Map<String, dynamic> row, String snake, String camel) {
  final v = row[snake] ?? row[camel];
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

String _fmt(double v) {
  final rounded = double.parse(v.toStringAsFixed(1));
  if (rounded == rounded.roundToDouble()) return rounded.round().toString();
  return rounded.toStringAsFixed(1);
}

String _fmtAbs(double v) => _fmt(v.abs());

class _Series {
  const _Series(this.avg, this.count);
  final double avg;
  final int count;
}

_Series _series(
  Iterable<Map<String, dynamic>> rows,
  String snake,
  String camel,
) {
  final values =
      rows.map((r) => _numOf(r, snake, camel)).whereType<double>().toList();
  if (values.isEmpty) return const _Series(0, 0);
  final avg = values.reduce((a, b) => a + b) / values.length;
  return _Series(avg, values.length);
}

String? _compare(double current, Iterable<double> previous,
    {required bool pain}) {
  final list = previous.toList();
  if (list.isEmpty) return null;
  final prevAvg = list.reduce((a, b) => a + b) / list.length;
  final diff = current - prevAvg;
  if (diff.abs() < 0.5) return '与上周同期接近';
  if (pain) {
    return diff < 0
        ? '较上周同期平均低 ${_fmtAbs(diff)} 分'
        : '较上周同期平均高 ${_fmtAbs(diff)} 分';
  }
  return diff < 0
      ? '较上周同期平均少 ${_fmtAbs(diff)} 次'
      : '较上周同期平均多 ${_fmtAbs(diff)} 次';
}

/// 基于本机症状记录生成本周回顾事实。
WeeklyReview buildWeeklyReview({
  required List<Map<String, dynamic>> symptomRows,
  DateTime? now,
  String? nextInjectionLabel,
  String? nextRecheckLabel,
}) {
  final today = dayOnly(now ?? DateTime.now());
  final weekStart = _weekStartOf(today);
  final weekEnd = DateTime(weekStart.year, weekStart.month, weekStart.day + 6);
  final todayKey = isoDayOf(today);
  final startKey = isoDayOf(weekStart);
  final prevStartKey =
      isoDayOf(DateTime(weekStart.year, weekStart.month, weekStart.day - 7));
  final prevEndKey =
      isoDayOf(DateTime(weekStart.year, weekStart.month, weekStart.day - 1));

  final elapsedDays = today.difference(weekStart).inDays + 1;
  final byDate = <String, Map<String, dynamic>>{};
  for (final row in symptomRows) {
    final d = (row['date'] ?? '').toString().trim();
    if (!isIsoDay(d)) continue;
    if (d.compareTo(startKey) >= 0 && d.compareTo(todayKey) <= 0) {
      byDate[d] = row;
    }
  }
  final currentRows = byDate.values.toList();
  final recordedDays = byDate.length;
  final recordedToday = byDate.containsKey(todayKey);
  final missedDays = elapsedDays - recordedDays;
  final prevRows = <Map<String, dynamic>>[];
  for (final row in symptomRows) {
    final d = (row['date'] ?? '').toString().trim();
    if (d.compareTo(prevStartKey) >= 0 && d.compareTo(prevEndKey) <= 0) {
      prevRows.add(row);
    }
  }

  final facts = <WeeklyFact>[];
  if (recordedDays > 0) {
    final pain = _series(currentRows, 'pain_level', 'painLevel');
    if (pain.count > 0) {
      final prevPain = prevRows
          .map((r) => _numOf(r, 'pain_level', 'painLevel'))
          .whereType<double>()
          .toList();
      facts.add(WeeklyFact(
        label: '腹痛',
        value: '平均 ${_fmt(pain.avg)} 分（${pain.count} 天有记录）',
        comparison: _compare(pain.avg, prevPain, pain: true),
      ));
    }
    final diarrhea = _series(currentRows, 'diarrhea_count', 'diarrheaCount');
    if (diarrhea.count > 0) {
      final prevDiarrhea = prevRows
          .map((r) => _numOf(r, 'diarrhea_count', 'diarrheaCount'))
          .whereType<double>()
          .toList();
      facts.add(WeeklyFact(
        label: '腹泻次数',
        value: '平均 ${_fmt(diarrhea.avg)} 次/天（${diarrhea.count} 天有记录）',
        comparison: _compare(diarrhea.avg, prevDiarrhea, pain: false),
      ));
    }
    final stoolCounts = <int, int>{};
    for (final row in currentRows) {
      final v = _numOf(row, 'stool_type', 'stoolType');
      if (v == null) continue;
      final t = v.round();
      if (t < 1 || t > 7) continue;
      stoolCounts[t] = (stoolCounts[t] ?? 0) + 1;
    }
    if (stoolCounts.isNotEmpty) {
      final entries = stoolCounts.entries.toList()
        ..sort((a, b) {
          final c = b.value.compareTo(a.value);
          return c != 0 ? c : a.key.compareTo(b.key);
        });
      final top = entries.first;
      facts.add(WeeklyFact(
        label: 'Bristol',
        value: '最常记录 ${top.key} 型（${top.value} 天）',
      ));
    }
    var better = 0, same = 0, worse = 0, other = 0;
    for (final row in currentRows) {
      final v = (row['overall_feeling'] ?? row['overallFeeling'] ?? '')
          .toString()
          .trim();
      if (v.isEmpty) continue;
      if (v == 'better') {
        better++;
      } else if (v == 'same') {
        same++;
      } else if (v == 'worse') {
        worse++;
      } else {
        other++;
      }
    }
    final feelingTotal = better + same + worse + other;
    if (feelingTotal > 0) {
      final parts = <String>[];
      if (better > 0) parts.add('比昨天好 $better 天');
      if (same > 0) parts.add('和昨天差不多 $same 天');
      if (worse > 0) parts.add('比昨天差 $worse 天');
      if (other > 0) parts.add('其他 $other 天');
      facts.add(WeeklyFact(label: '整体感受', value: parts.join(' · ')));
    }
  }

  return WeeklyReview(
    weekStart: weekStart,
    weekEnd: weekEnd,
    elapsedDays: elapsedDays,
    recordedDays: recordedDays,
    missedDays: missedDays,
    recordedToday: recordedToday,
    facts: List.unmodifiable(facts),
    nextInjectionLabel: nextInjectionLabel,
    nextRecheckLabel: nextRecheckLabel,
  );
}
