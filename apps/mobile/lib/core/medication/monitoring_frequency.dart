/// V13-22 / PRD §2.2.4：监测频率枚举与逾期判定。
///
/// 规则（PRD §2.2.4）：
/// - `as_directed`（按医嘱）**不判逾期**，只提示「按医嘱复查」；医生给出具体频率时才用枚举值。
/// - `per_injection`（每次注射后核对）不按日期判逾期。
/// - `P1M`/`P3M`/`P6M`/`P12M` 由「最近一次结果日期 + 月数」得到期日，**到期后第 1 天即逾期**。
/// - 逾期只提示，不生成医嘱、不改排期。
library;

/// 监测频率枚举（`monitoring_items.planned_frequency`）。
enum MonitoringFrequency {
  asDirected('as_directed', '按医嘱', null),
  p1m('P1M', '每 1 个月', 1),
  p3m('P3M', '每 3 个月', 3),
  p6m('P6M', '每 6 个月', 6),
  p12m('P12M', '每 12 个月', 12),
  perInjection('per_injection', '每次注射后核对', null);

  const MonitoringFrequency(this.code, this.label, this.months);

  /// 稳定编码，落库用（P1M 等保持大写）。
  final String code;

  /// 中文标签。
  final String label;

  /// 月数；`null` 表示不按日期判逾期。
  final int? months;

  /// 是否参与逾期判定。
  bool get judgesOverdue => months != null;
}

const List<MonitoringFrequency> kMonitoringFrequencies =
    MonitoringFrequency.values;

/// V13-29：「不设频率（仅记录）」——不是 PRD 枚举里的第七个值，
/// 只是允许先建监测项、频率留空；留空与 `as_directed` 一样不判逾期。
const String kMonitoringFrequencyUnset = '';

/// 可创建状态共 7 种：PRD 六值 + 不设频率（仅记录）。
const int kMonitoringFrequencyOptionCount = 7;

/// 落库编码：未选择频率写空串，不冒充 `as_directed`。
String monitoringFrequencyCodeOf(MonitoringFrequency? frequency) =>
    frequency?.code ?? kMonitoringFrequencyUnset;

/// 频率中文标签：留空显示「不设频率」。
String monitoringFrequencyOptionLabel(MonitoringFrequency? frequency) =>
    frequency?.label ?? '不设频率（仅记录）';

/// 解析频率编码：忽略大小写、`-` 与空白（`p1m` / `P-1M` 都归 P1M）。
/// 未知或空返回 null，不猜。
MonitoringFrequency? monitoringFrequencyFromCode(String? raw) {
  final text = (raw ?? '').trim().toLowerCase();
  if (text.isEmpty) return null;
  final normalized =
      text.replaceAll('-', '').replaceAll('_', '').replaceAll(' ', '');
  for (final frequency in kMonitoringFrequencies) {
    final code = frequency.code
        .toLowerCase()
        .replaceAll('-', '')
        .replaceAll('_', '')
        .replaceAll(' ', '');
    if (code == normalized) return frequency;
  }
  return null;
}

/// 频率展示文案；未知编码原样带出，避免静默降级成「按医嘱」。
String monitoringFrequencyLabel(String? code) {
  final text = (code ?? '').trim();
  if (text.isEmpty) return '未设置频率';
  final parsed = monitoringFrequencyFromCode(text);
  return parsed?.label ?? '未识别频率（$text）';
}

/// 监测状态：是否逾期 + 一句提示。
class MonitoringStatus {
  const MonitoringStatus({
    required this.frequency,
    required this.overdue,
    required this.hint,
    this.dueDate,
    this.daysOverdue,
  });

  final MonitoringFrequency? frequency;
  final DateTime? dueDate;
  final bool overdue;
  final String hint;
  final int? daysOverdue;
}

/// 判定监测是否逾期。
///
/// - 频率为空/未知 → 不判逾期（`hint` 说明原因）。
/// - `as_directed` → 永不逾期，提示「按医嘱复查」。
/// - `per_injection` → 不按日期判逾期。
/// - 其余 → 到期日 = 最近一次结果日期 + 月数；今天晚于到期日（≥1 天）即逾期。
/// - 没有最近一次结果日期 → 不判逾期（数据不全不能算逾期）。
MonitoringStatus monitoringStatus({
  String? lastDate,
  required String? frequencyCode,
  DateTime? now,
}) {
  final frequency = monitoringFrequencyFromCode(frequencyCode);
  if (frequency == null) {
    return const MonitoringStatus(
      frequency: null,
      overdue: false,
      hint: '未设置监测频率，不判逾期；请按医嘱复查。',
    );
  }
  if (!frequency.judgesOverdue) {
    return MonitoringStatus(
      frequency: frequency,
      overdue: false,
      hint: frequency == MonitoringFrequency.asDirected
          ? '按医嘱复查，不按日期判逾期。'
          : '每次注射后核对，不按日期判逾期。',
    );
  }
  final last = parseDay(lastDate);
  if (last == null) {
    return MonitoringStatus(
      frequency: frequency,
      overdue: false,
      hint: '还没有最近一次结果日期，无法判断逾期。',
    );
  }
  final due = addMonthsClamped(last, frequency.months!);
  final today = parseDay(_iso(now ?? DateTime.now())) ?? last;
  final days = today.difference(due).inDays;
  final overdue = days >= 1;
  return MonitoringStatus(
    frequency: frequency,
    dueDate: due,
    overdue: overdue,
    daysOverdue: overdue ? days : null,
    hint: overdue
        ? '${frequency.label} 应于 ${_iso(due)} 复查，已逾期 $days 天（只提示，不改排期）。'
        : '${frequency.label} 下次应于 ${_iso(due)} 复查。',
  );
}

/// 加月并夹到目标月的最后一天（1/31 + 1 个月 = 2/28 或 2/29）。
DateTime addMonthsClamped(DateTime date, int months) {
  final total = date.month - 1 + months;
  final year = date.year + (total ~/ 12);
  final month = total % 12 + 1;
  final firstOfNext = DateTime(year, month + 1, 1);
  final lastDay = firstOfNext.subtract(const Duration(days: 1)).day;
  final day = date.day <= lastDay ? date.day : lastDay;
  return DateTime(year, month, day);
}

/// 解析 `yyyy-MM-dd` / ISO 日期；失败返回 null（不臆造今天）。
DateTime? parseDay(String? raw) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) return null;
  final head = text.length >= 10 ? text.substring(0, 10) : text;
  final parsed = DateTime.tryParse(head);
  if (parsed == null) return null;
  return DateTime(parsed.year, parsed.month, parsed.day);
}

String _iso(DateTime date) => '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// 逾期监测的展示文案（列表用）。
String monitoringStatusLabel(MonitoringStatus status) {
  if (status.frequency == null) return '未设频率';
  if (!status.overdue) return status.frequency!.label;
  return '${status.frequency!.label} · 逾期 ${status.daysOverdue} 天';
}
