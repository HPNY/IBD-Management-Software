/// V13-27：检查/影像报告文本解析（PRD v1.3 §2.1.5）。
///
/// 管线与 Skill 侧试跑口径一致：
/// ① 类型识别走六值枚举（§2.1.4）；② 日期按「检查日期 > 报告日期 >
/// 报告时间 > 样本号/超声号 > 文件名」五层优先级，命中即止并记录来源；
/// ③ 机构/关键结论/活动度评分/报告索引一律原文摘录，不改写；
/// ④ 同一报告单多个项目共用同一段所见 → 合并 1 条、备注列全部项目名，
/// 不同日期或不同部位有独立结论段才分条（§2.1.4 合并与分条规则）；
/// ⑤ 日期或关键结论缺失 → 进待核对队列，不静默写入。
///
/// 本文件只做「文本 → 结构化草稿」，不写库：写库由调用方依次走
/// ExamRepository（记录级去重）、ParseReviewQueueRepository（失败入队）、
/// ProcessedPdfRepository（已处理清单），三步都不在这里。
library;

import '../parse/parse_review.dart';
import 'activity_score.dart';
import 'exam_type.dart';

/// 检查类日期来源（PRD §2.1.5 第 3 步，五层，命中即止）。
enum ExamDateSource {
  examDate('exam_date', '检查日期'),
  reportDate('report_date', '报告日期'),
  reportTime('report_time', '报告时间'),
  sampleNo('sample_no', '样本号/超声号'),
  filename('filename', '文件名');

  const ExamDateSource(this.code, this.label);

  final String code;
  final String label;
}

/// 五层优先级的中文标签；空值显示「未识别」。
String examDateSourceLabel(String? code) {
  final key = (code ?? '').trim();
  if (key.isEmpty) return '未识别';
  for (final s in ExamDateSource.values) {
    if (s.code == key) return s.label;
  }
  return '未识别来源（$key）';
}

/// 一次日期提取的结果：日期 + 命中层级 + 命中的原文片段。
class ExamDateHit {
  const ExamDateHit(
      {required this.date, required this.source, required this.matched});

  final DateTime date;
  final ExamDateSource source;
  final String matched;

  /// `YYYY-MM-DD`，与 `exams.date` 口径一致。
  String get iso => _iso(date);

  String get sourceLabel => source.label;
}

final RegExp _examDateRe = RegExp(
  r'检查日期\s*[:：]?\s*(20\d{2})\s*[.\-/年]\s*(\d{1,2})\s*[.\-/月]\s*(\d{1,2})',
);
final RegExp _reportDateRe = RegExp(
  r'报告日期\s*[:：]?\s*(20\d{2})\s*[.\-/年]\s*(\d{1,2})\s*[.\-/月]\s*(\d{1,2})',
);
final RegExp _reportTimeRe = RegExp(
  r'报告时间\s*[:：]?\s*(20\d{2})\s*[.\-/年]\s*(\d{1,2})\s*[.\-/月]\s*(\d{1,2})',
);
// 样本号/超声号：`20240305G1234` 或「超声号：20240305」。
final RegExp _sampleNoDateRe = RegExp(r'(?<!\d)(20\d{6})(?=[Gg]\d+)');
final RegExp _sampleNoLabelRe =
    RegExp(r'(?:样本号|标本号|条码号|超声号|检查号|编号)[^\d]{0,8}(20\d{6})');
final RegExp _fileNameDateRe = RegExp(
  r'(20\d{2})\s*[.\-/年]\s*(\d{1,2})\s*[.\-/月]\s*(\d{1,2})',
);
// 文件名里还有「20240307肠镜报告」这种不带分隔符的 8 位日期，
// 单独一条规则接住，否则只能落到「未识别日期」。
final RegExp _fileNameCompactRe =
    RegExp(r'(?<!\d)(20\d{2})(\d{2})(\d{2})(?!\d)');

/// 按五层优先级从报告正文 + 文件名里提取日期；都没命中返回 null。
ExamDateHit? extractExamDate({String? text, String? fileName}) {
  final body = (text ?? '').trim();

  final exam = _examDateRe.firstMatch(body);
  final byExam = _dateFromGroups(exam);
  if (byExam != null) {
    return ExamDateHit(
        date: byExam,
        source: ExamDateSource.examDate,
        matched: exam!.group(0)!);
  }

  final report = _reportDateRe.firstMatch(body);
  final byReport = _dateFromGroups(report);
  if (byReport != null) {
    return ExamDateHit(
        date: byReport,
        source: ExamDateSource.reportDate,
        matched: report!.group(0)!);
  }

  // 报告时间只取日期，忽略时分。
  final time = _reportTimeRe.firstMatch(body);
  final byTime = _dateFromGroups(time);
  if (byTime != null) {
    return ExamDateHit(
        date: byTime,
        source: ExamDateSource.reportTime,
        matched: time!.group(0)!);
  }

  final sample = _sampleNoDateRe.firstMatch(body);
  if (sample != null) {
    final d = _dateFromDigits(sample.group(1)!);
    if (d != null) {
      return ExamDateHit(
          date: d, source: ExamDateSource.sampleNo, matched: sample.group(0)!);
    }
  }
  final labelled = _sampleNoLabelRe.firstMatch(body);
  if (labelled != null) {
    final d = _dateFromDigits(labelled.group(1)!);
    if (d != null) {
      return ExamDateHit(
          date: d,
          source: ExamDateSource.sampleNo,
          matched: labelled.group(0)!);
    }
  }

  final name = (fileName ?? '').trim();
  if (name.isEmpty) return null;
  final file = _fileNameDateRe.firstMatch(name);
  final byFile = _dateFromGroups(file);
  if (byFile != null) {
    return ExamDateHit(
        date: byFile,
        source: ExamDateSource.filename,
        matched: file!.group(0)!);
  }
  // 无分隔符的 8 位日期（20240307肠镜报告.txt）兜底。
  final compact = _fileNameCompactRe.firstMatch(name);
  final byCompact = _dateFromGroups(compact);
  if (byCompact == null) return null;
  return ExamDateHit(
      date: byCompact,
      source: ExamDateSource.filename,
      matched: compact!.group(0)!);
}

/// 一份检查报告的解析草稿（可能缺字段，缺失项写进 [missingFields]）。
class ExamParseResult {
  const ExamParseResult({
    required this.title,
    required this.type,
    this.dateIso,
    this.dateSource,
    this.institution,
    this.bodyPart,
    this.findings,
    this.diagnosis,
    this.score,
    this.projects = const [],
  });

  /// 报告原名称（取正文首行），只做留档，不参与去重。
  final String title;

  final ExamType type;

  /// `YYYY-MM-DD`；五层都没命中时为 null。
  final String? dateIso;
  final ExamDateSource? dateSource;
  final String? institution;
  final String? bodyPart;

  /// 关键结论原文摘录（不改写）。缺失时进待核对队列。
  final String? findings;
  final String? diagnosis;
  final ActivityScore? score;

  /// 同一报告单里的检查项目名（合并 1 条时写进备注）。
  final List<String> projects;

  String get typeCode => type.code;
  String get typeLabel => type.label;
  String get dateDisplay => dateIso ?? '未识别';
  String get dateSourceLabel => examDateSourceLabel(dateSource?.code);

  /// 备注：列出同一报告单的全部项目名（PRD §2.1.4）。
  String? get note => projects.isEmpty ? null : '包含项目：${projects.join('、')}';

  /// 缺失字段（检查写入要求「日期 + 类型 + 关键结论」三项齐全）。
  List<String> get missingFields => [
        if (dateIso == null) '日期',
        if ((findings ?? '').trim().isEmpty) '关键结论',
      ];

  bool get ready => missingFields.isEmpty;

  /// 列表/对话框里的一行摘要。
  String get summary {
    final parts = <String>[dateDisplay, typeLabel];
    if ((bodyPart ?? '').trim().isNotEmpty) parts.add(bodyPart!.trim());
    if (!ready) parts.add('缺 ${missingFields.join('、')}');
    return parts.join(' · ');
  }

  /// 合并同一报告单的两个片段：项目名取并集，所见/结论取首个非空。
  ExamParseResult mergedWith(ExamParseResult other) {
    final merged = <String>[...projects];
    for (final p in other.projects) {
      if (!merged.contains(p)) merged.add(p);
    }
    return ExamParseResult(
      title: title.isEmpty ? other.title : title,
      type: type,
      dateIso: dateIso ?? other.dateIso,
      dateSource: dateSource ?? other.dateSource,
      institution: institution ?? other.institution,
      bodyPart: bodyPart ?? other.bodyPart,
      findings: findings ?? other.findings,
      diagnosis: diagnosis ?? other.diagnosis,
      score: score ?? other.score,
      projects: merged,
    );
  }
}

/// 解析一份检查报告正文（PRD §2.1.5 第 2–4 步）。
///
/// 只做文本抽取：不判断临床意义，不改写原文；解析不出来就留空并让
/// [ExamParseResult.missingFields] 说明缺什么。
/// [titleHint] 用于「多份报告共用同一个标题」的切块场景：切块从报告头
/// 开始，标题落在第一块之前，需要显式传进来，否则每块都会丢类型。
ExamParseResult parseExamReport({
  required String text,
  String? fileName,
  String? titleHint,
}) {
  final body = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines =
      body.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  if (lines.isEmpty) {
    return const ExamParseResult(title: '', type: ExamType.other);
  }

  // 类型：只看标题行。绝不把「检查项目：肠镜」这类字段行当作类型依据，
  // 否则同一份报告列了多个项目时，类型会被项目名带偏。
  final titleLine = _reportTitleLine(lines) ?? (titleHint ?? '').trim();
  final title = _clip(titleLine.isEmpty ? lines.first : titleLine, 60);
  final type = titleLine.isEmpty ? ExamType.other : examTypeFromText(titleLine);

  final date = extractExamDate(text: body, fileName: fileName);

  return ExamParseResult(
    title: title,
    type: type,
    dateIso: date?.iso,
    dateSource: date?.source,
    institution: _institution(lines),
    bodyPart: _labeledValue(lines, const ['部位', '检查部位']),
    findings: _labeledValue(lines, const [
      '检查所见',
      '内镜所见',
      '超声所见',
      '影像所见',
      '所见',
      '检查结论',
      '结论',
      '诊断意见',
      '印象',
      '提示',
    ]),
    // 诊断/结论是两段：检查所见里没有结论时，结论段仍要留档。
    diagnosis: _labeledValue(lines, const ['诊断', '病理诊断', '检查结论', '结论']),
    score: _scoreOf(body),
    projects: _projects(body, title),
  );
}

/// 一份正文里含多份报告时按「报告头」切块，再按 §2.1.4 合并/分条。
///
/// 报告头只认三种标签行（检查日期/报告日期/报告时间）；只有一处时
/// 不切块，避免把「报告日期」标签本身当成第二份报告。
List<ExamParseResult> splitExamReports(String text, {String? fileName}) {
  final body = text.replaceAll('\r\n', '\n');
  final headers = _reportHeaderOffsets(body);
  if (headers.length <= 1) {
    return mergeExamParseResults(
        [parseExamReport(text: body, fileName: fileName)]);
  }
  // 切块从报告头开始，标题/机构落在第一块之前，先取出来当提示。
  final prefixLines = body
      .substring(0, headers.first)
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
  final hint = _reportTitleLine(prefixLines);
  final results = <ExamParseResult>[];
  for (var i = 0; i < headers.length; i++) {
    final start = headers[i];
    final end = i + 1 < headers.length ? headers[i + 1] : body.length;
    final block = body.substring(start, end).trim();
    if (block.isEmpty) continue;
    results.add(parseExamReport(
      text: block,
      fileName: fileName,
      titleHint: hint,
    ));
  }
  return mergeExamParseResults(results);
}

/// 合并同一日期、同一六值类型、同一部位的片段（§2.1.4：共用同一段所见）。
List<ExamParseResult> mergeExamParseResults(List<ExamParseResult> results) {
  final out = <ExamParseResult>[];
  for (final r in results) {
    final idx = out.indexWhere((e) =>
        e.dateIso == r.dateIso &&
        e.typeCode == r.typeCode &&
        (e.bodyPart ?? '') == (r.bodyPart ?? ''));
    if (idx < 0) {
      out.add(r);
      continue;
    }
    out[idx] = out[idx].mergedWith(r);
  }
  return out;
}

/// 检查报告入队判定：日期或关键结论缺失、或解析抛错 → 待核对队列。
///
/// 与检验口径（`decideParseReviewWithDate`）一致：解析失败也入队，
/// 但原因写「解析失败」，便于区分是解析器问题还是报告本身缺字段。
ParseReviewDecision? decideExamParseReview({
  required ExamParseResult result,
  Object? error,
}) {
  final missing = <String>[...result.missingFields];
  if (error != null) missing.insert(0, '解析结果');
  if (missing.isEmpty) return null;
  return ParseReviewDecision(
    missingFields: missing,
    reason: error != null ? '解析失败：$error' : '缺少：${missing.join('、')}',
  );
}

/// 解析日志一行：文件名、日期来源、项目数、缺失项。
String examParseLogLine(ExamParseResult r, {String? fileName}) {
  final parts = <String>[
    if ((fileName ?? '').trim().isNotEmpty) fileName!.trim(),
    r.dateDisplay,
    '来源 ${r.dateSourceLabel}',
    r.typeLabel,
    if (r.projects.isNotEmpty) '项目 ${r.projects.length} 项',
    if (!r.ready) '缺 ${r.missingFields.join('、')}',
  ];
  return parts.join(' · ');
}

/// 检查报告是否具备写入条件（日期 + 关键结论）。类型恒有值（未知归 other）。
bool examParseReady(ExamParseResult r) => r.ready;

List<int> _reportHeaderOffsets(String body) {
  final offsets = <int>[];
  for (final m in RegExp(r'(检查日期|报告日期|报告时间)\s*[:：]').allMatches(body)) {
    final lineStart = body.lastIndexOf('\n', m.start) + 1;
    if (offsets.isEmpty || lineStart != offsets.last) offsets.add(lineStart);
  }
  return offsets;
}

List<String> _projects(String body, String title) {
  final out = <String>[];
  final labelled = RegExp(r'^(?:检查项目|项目名称|项目|检查名称)\s*[:：]?\s*(.+)$');
  for (final raw in body.split('\n')) {
    final line = raw.trim();
    final m = labelled.firstMatch(line);
    if (m == null) continue;
    for (final part in m.group(1)!.split(RegExp(r'[、,，/;；]'))) {
      final p = part.trim();
      if (p.isEmpty || p.length > 30 || out.contains(p)) continue;
      out.add(p);
    }
  }
  if (out.isNotEmpty) return out;
  // 标题并列多个项目（如「肠镜+病理检查报告」）也按项目留档。
  final parts = <String>[];
  for (final part in title.split(RegExp(r'[+＋、,，/]'))) {
    final p = part.replaceAll(RegExp(r'(?:检查|报告|所见)+$'), '').trim();
    if (p.length < 2 || p.length > 12 || parts.contains(p)) continue;
    parts.add(p);
  }
  return parts.length >= 2 ? parts : const [];
}

/// 取「标签：值」形式的值；标签后没有值就顺延下一行（最多看 3 行）。
String? _labeledValue(List<String> lines, List<String> labels) {
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    for (final label in labels) {
      final idx = line.indexOf(label);
      if (idx < 0) continue;
      var rest = line.substring(idx + label.length).trim();
      rest = rest.replaceFirst(RegExp(r'^[:：\-—]+'), '').trim();
      if (rest.isNotEmpty) return _clip(rest, 300);
      for (var j = i + 1; j < lines.length && j <= i + 3; j++) {
        final next = lines[j];
        if (_isLabelLine(next)) continue;
        return _clip(next, 300);
      }
    }
  }
  return null;
}

bool _isLabelLine(String line) {
  const labels = [
    '检查日期',
    '报告日期',
    '报告时间',
    '检查项目',
    '项目名称',
    '检查机构',
    '医疗机构',
    '部位',
    '所见',
    '结论',
    '诊断',
    '印象',
  ];
  if (labels.any((l) => line.startsWith(l))) return true;
  // 「检查所见：…」「报告时间：…」这类带冒号的字段行，起始词比 labels 更全，
  // 不认出来的话会被当成报告标题，把「检查所见：第一次。」当标题用。
  return _fieldLabelRe.hasMatch(line);
}

final RegExp _fieldLabelRe = RegExp(
  r'^(?:检查|报告|标本|超声|影像)?(?:日期|时间|所见|结论|诊断|意见|印象|名称|部位|项目|机构|医院|单位|提示|号|结果)\s*[:：]',
);

/// 报告标题行：前 6 行里第一条「像标题」且不是字段行、不是机构名的行。
///
/// 首行常常是机构名（「北京市某医院」），直接拿首行判类型会全部落 other；
/// 而「检查项目：肠镜」这类字段行又不能让项目名冒充报告类型。
String? _reportTitleLine(List<String> lines) {
  for (final line in lines.take(6)) {
    if (_isLabelLine(line)) continue;
    if (_institutionLine(line) != null) continue;
    if (!line.contains(RegExp(r'检查|报告|镜|超声|造影|病理|影像|所见'))) continue;
    return line;
  }
  return null;
}

/// 机构名：只认前 6 行里含「医院/诊所/医疗/中心/卫生院/门诊部」的短行。
///
/// 机构名是整行（「北京市某医院」），不是「标签：值」形式，因此不能
/// 走 `_labeledValue`，否则「XX医院」会把下一行当机构名返回。
String? _institution(List<String> lines) {
  for (final line in lines.take(6)) {
    final hit = _institutionLine(line);
    if (hit != null) return hit;
  }
  return null;
}

/// 单行是否像机构名；像则返回该行（截断到 40 字）。
String? _institutionLine(String line) {
  if (line.length > 40) return null;
  if (!line.contains(RegExp(r'医院|诊所|医疗|中心|卫生院|门诊部'))) return null;
  if (_isLabelLine(line)) return null;
  return _clip(line, 40);
}

ActivityScore? _scoreOf(String body) {
  final type = inferType(body, null);
  if (type == ExamScoreType.other) return null;
  final RegExp re = switch (type) {
    ExamScoreType.sesCd =>
      RegExp(r'SES\s*-?\s*CD[^\d]{0,16}([0-9]+(?:\.[0-9]+)?)'),
    ExamScoreType.ibusSas =>
      RegExp(r'IBUS\s*-?\s*SAS[^\d]{0,20}([0-9]+(?:\.[0-9]+)?)'),
    _ => RegExp(r'Limberg\s*[:：]?\s*([0-4]|[IViv]{1,4})'),
  };
  final m = re.firstMatch(body);
  if (m == null) return null;
  return ActivityScore.fromInput(m.group(0)!, type: type);
}

DateTime? _dateFromGroups(RegExpMatch? m) {
  if (m == null) return null;
  return _validDate(
    int.tryParse(m.group(1)!),
    int.tryParse(m.group(2)!),
    int.tryParse(m.group(3)!),
  );
}

DateTime? _dateFromDigits(String eight) {
  if (eight.length != 8) return null;
  return _validDate(
    int.tryParse(eight.substring(0, 4)),
    int.tryParse(eight.substring(4, 6)),
    int.tryParse(eight.substring(6, 8)),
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

String _clip(String text, int max) {
  final t = text.trim();
  return t.length <= max ? t : '${t.substring(0, max)}…';
}

String _iso(DateTime d) {
  const zero = '0';
  final m = d.month.toString().padLeft(2, zero);
  final day = d.day.toString().padLeft(2, zero);
  return '${d.year}-$m-$day';
}
