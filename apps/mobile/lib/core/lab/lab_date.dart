/// V13-24：检验报告日期四层优先级提取（PRD §2.1.1）。
///
/// 顺序固定，命中即止，并记录 `date_source` 供追溯：
/// 1. 样本号中的 8 位日期：`(20\d{6})G\d+`（如 `20240305G1234`）
/// 2. 采集日期：`采集日期：2024-03-05`
/// 3. 报告时间：`报告时间：2024/3/6 09:20`（只取日期，忽略时分）
/// 4. 文件名日期：`血常规_2024.03.05.pdf`
///
/// 四层都未命中时返回 null，由调用方落「解析待核对队列」并提示，
/// **不静默猜一个日期**（猜错会把整份报告挂到错误的时间点上）。
///
/// 注意：`26G123` 这类短编号不会被当作样本号——样本号必须以 `20` 开头、
/// 共 8 位日期，且前后不能紧贴其它数字（`120240105G1` 也不算）。
library;

/// 日期来源（写入 `labs.date_source`，用于追溯）。
enum LabDateSource {
  sample('sample', '样本号'),
  collected('collected', '采集日期'),
  reported('reported', '报告时间'),
  filename('filename', '文件名'),

  /// App 扩展值：用户手工录入/修正的日期，报告里取不到。
  /// PRD 的枚举只有四层，这里额外区分「人工确认」，便于统计解析覆盖率。
  manual('manual', '手工录入');

  const LabDateSource(this.code, this.label);

  final String code;
  final String label;
}

/// 一次日期提取的结果：日期 + 命中层级 + 命中的原文片段。
class LabDateHit {
  const LabDateHit(
      {required this.date, required this.source, required this.matched});

  final DateTime date;
  final LabDateSource source;
  final String matched;

  /// `YYYY-MM-DD`，与库内 `labs.date` 口径一致。
  String get iso => _iso(date);

  String get sourceLabel => source.label;
}

final RegExp _sampleNumberRe = RegExp(r'(?<!\d)(20\d{6})[Gg]\d+');
final RegExp _collectedRe = RegExp(
  r'采集日期\s*[:：]?\s*(20\d{2})\s*[.\-/年]\s*(\d{1,2})\s*[.\-/月]\s*(\d{1,2})',
);
final RegExp _reportedRe = RegExp(
  r'报告时间\s*[:：]?\s*(20\d{2})\s*[.\-/年]\s*(\d{1,2})\s*[.\-/月]\s*(\d{1,2})',
);
final RegExp _fileNameRe = RegExp(
  r'(20\d{2})\s*[.\-/年]\s*(\d{1,2})\s*[.\-/月]\s*(\d{1,2})',
);

/// 从报告正文 + 文件名里按四层优先级提取日期；都没有命中返回 null。
LabDateHit? extractLabDate({String? text, String? fileName}) {
  final body = (text ?? '').trim();

  // 1. 样本号
  final sample = _sampleNumberRe.firstMatch(body);
  if (sample != null) {
    final d = _dateFromText(sample.group(1)!);
    if (d != null) {
      return LabDateHit(
          date: d, source: LabDateSource.sample, matched: sample.group(0)!);
    }
  }

  // 2. 采集日期
  final collected = _collectedRe.firstMatch(body);
  if (collected != null) {
    final d = _validDate(
      int.tryParse(collected.group(1)!),
      int.tryParse(collected.group(2)!),
      int.tryParse(collected.group(3)!),
    );
    if (d != null) {
      return LabDateHit(
          date: d,
          source: LabDateSource.collected,
          matched: collected.group(0)!);
    }
  }

  // 3. 报告时间（只取日期，忽略时分）
  final reported = _reportedRe.firstMatch(body);
  if (reported != null) {
    final d = _validDate(
      int.tryParse(reported.group(1)!),
      int.tryParse(reported.group(2)!),
      int.tryParse(reported.group(3)!),
    );
    if (d != null) {
      return LabDateHit(
          date: d, source: LabDateSource.reported, matched: reported.group(0)!);
    }
  }

  // 4. 文件名兜底
  final name = (fileName ?? '').trim();
  if (name.isEmpty) return null;
  final file = _fileNameRe.firstMatch(name);
  if (file == null) return null;
  final d = _validDate(
    int.tryParse(file.group(1)!),
    int.tryParse(file.group(2)!),
    int.tryParse(file.group(3)!),
  );
  if (d == null) return null;
  return LabDateHit(
      date: d, source: LabDateSource.filename, matched: file.group(0)!);
}

/// 只从正文提取（不给文件名兜底）。用于「用户已手工选过文件、只想看正文」的场景。
LabDateHit? extractLabDateFromText(String? text) => extractLabDate(text: text);

/// 把 `2024/3/5`、`2024.03.05`、`2024-3-5` 归一成 `2024-03-05`；不合法返回 null。
String? normalizeLabDate(String? raw) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) return null;
  final m = RegExp(r'^(20\d{2})\s*[.\-/年]\s*(\d{1,2})\s*[.\-/月]\s*(\d{1,2})')
      .firstMatch(text);
  if (m == null) return null;
  final d = _validDate(int.tryParse(m.group(1)!), int.tryParse(m.group(2)!),
      int.tryParse(m.group(3)!));
  return d == null ? null : _iso(d);
}

/// `date_source` 编码 → 中文标签；空值/未知值显示「未记录」。
String labDateSourceLabel(String? code) {
  final key = (code ?? '').trim();
  if (key.isEmpty) return '未记录';
  for (final s in LabDateSource.values) {
    if (s.code == key) return s.label;
  }
  return '未识别来源（$key）';
}

/// 未知编码归一为 [LabDateSource.manual]（不丢记录，只标来源不明）。
LabDateSource labDateSourceFromCode(String? code) {
  final key = (code ?? '').trim();
  for (final s in LabDateSource.values) {
    if (s.code == key) return s;
  }
  return LabDateSource.manual;
}

DateTime? _dateFromText(String eightDigits) {
  if (eightDigits.length != 8) return null;
  return _validDate(
    int.tryParse(eightDigits.substring(0, 4)),
    int.tryParse(eightDigits.substring(4, 6)),
    int.tryParse(eightDigits.substring(6, 8)),
  );
}

/// 校验真实存在的日期（拒绝 2024-02-30 这类「数字合法但日期不存在」）。
DateTime? _validDate(int? y, int? m, int? d) {
  if (y == null || m == null || d == null) return null;
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  if (y < 1990 || y > 2100) return null;
  final dt = DateTime(y, m, d);
  if (dt.year != y || dt.month != m || dt.day != d) return null;
  return dt;
}

String _iso(DateTime d) {
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}
