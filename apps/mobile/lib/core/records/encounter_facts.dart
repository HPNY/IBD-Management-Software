library;

/// V13-31：就诊事件（Encounter）的展示与摘要辅助。
///
/// PRD §2.8：本模块只记录事实（日期、类型、机构、科室、主诉、处理、
/// 是否住院、出院小结路径、备注），不写诊断结论与治疗建议。
/// 就诊摘要（§2.4.2）可以引用最近一次就诊，但引用是「原文搬运」，
/// 不在这里生成新的判断。

import '../exam/exam_type.dart';
import 'nutrition_facts.dart';
import 'record_entities.dart';

/// 行 → 类型；未知编码不猜，返回 null（调用方显示「未记录类型」）。
EncounterType? encounterTypeOfRow(Map<String, dynamic> row) {
  final raw = row['encounter_type'] ?? row['encounterType'];
  return encounterTypeFromCode(raw == null ? null : '$raw');
}

String encounterTypeLabelOfRow(Map<String, dynamic> row) =>
    encounterTypeOfRow(row)?.label ?? '未记录类型';

String? _text(Map<String, dynamic> row, String key) {
  final v = row[key];
  if (v == null) return null;
  final s = '$v'.trim();
  return s.isEmpty ? null : s;
}

/// 一条就诊记录的「事实串」：日期 · 类型 · 机构/科室 · 医生 · 主诉 · 处理。
/// 空字段直接跳过，不写「无」——留空与「没有」是两件事。
String encounterFactLine(Map<String, dynamic> row) {
  final parts = <String>[];
  final date = _text(row, 'visit_date') ?? _text(row, 'date');
  if (date != null) parts.add(date);
  parts.add(encounterTypeLabelOfRow(row));
  final facility = _text(row, 'facility');
  final department = _text(row, 'department');
  final site = [facility, department].whereType<String>().join(' · ');
  if (site.isNotEmpty) parts.add(site);
  final doctor = _text(row, 'doctor');
  if (doctor != null) parts.add('医生 $doctor');
  final complaint = _text(row, 'chief_complaint');
  if (complaint != null) parts.add('主诉：$complaint');
  final management = _text(row, 'management');
  if (management != null) parts.add('处理：$management');
  final admitted = _text(row, 'admitted_at');
  final discharged = _text(row, 'discharged_at');
  if (admitted != null || discharged != null) {
    parts.add('住院 ${admitted ?? '?'} → ${discharged ?? '?'}');
  }
  final admissionNo = _text(row, 'admission_no');
  if (admissionNo != null) parts.add('住院号 $admissionNo');
  return parts.join(' · ');
}

/// 就诊摘要引用的「最近一次就诊」一行；没有记录返回 null。
///
/// 只取一条：摘要是对外汇报文本，堆一长串就诊流水会淹没重点。
String? latestEncounterSummaryLine(Iterable<Map<String, dynamic>> rows) {
  final list = rows.toList();
  if (list.isEmpty) return null;
  list.sort((a, b) {
    final da = _text(a, 'visit_date') ?? _text(a, 'date') ?? '';
    final db = _text(b, 'visit_date') ?? _text(b, 'date') ?? '';
    return db.compareTo(da);
  });
  return '最近就诊：${encounterFactLine(list.first)}';
}

/// 列表卡片用：住院/急诊的补充字段（没有就返回空列表）。
List<String> encounterExtraFacts(Map<String, dynamic> row) {
  final out = <String>[];
  final admitted = _text(row, 'admitted_at');
  final discharged = _text(row, 'discharged_at');
  if (admitted != null) out.add('入院 $admitted');
  if (discharged != null) out.add('出院 $discharged');
  final no = _text(row, 'admission_no');
  if (no != null) out.add('住院号 $no');
  final path = _text(row, 'discharge_summary_path');
  if (path != null) out.add('出院小结 $path');
  final note = _text(row, 'note');
  if (note != null) out.add('备注 $note');
  return out;
}

/// 录入校验：只记事实，但至少要有「主诉」或「处理」，否则只是一条空壳。
String? encounterDraftIssue({
  required String date,
  required String chiefComplaint,
  required String management,
}) {
  if (date.trim().isEmpty) return '请选择就诊日期';
  if (chiefComplaint.trim().isEmpty && management.trim().isEmpty) {
    return '请至少填写主诉或处理，就诊记录才有意义';
  }
  return null;
}

// ---------------------------------------------------------------------------
// R14-12：就诊摘要的「患者基本信息」段与「近期检查」段
// ---------------------------------------------------------------------------

/// R14-12：本机没有的字段统一写「未填写」——不猜、不编造。
const String kUnknownInfoLabel = '未填写';

/// R14-12：本机身份编号脱敏展示（只留前 8 位，避免整串外泄）。
String maskedLocalId(String? id) {
  final s = (id ?? '').trim();
  if (s.isEmpty) return kUnknownInfoLabel;
  return s.length <= 8 ? s : '${s.substring(0, 8)}…';
}

/// R14-12：数值展示，整数不带小数点（62.0 → 62，62.5 → 62.5）。
String _numText(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  return v.toStringAsFixed(1);
}

/// R14-12：患者基本信息段（不含标题，每项一行）。
///
/// 只写本机已有的字段：本机身份编号来自 LocalIdentity；身高/体重取最近一条
/// 营养记录。姓名、性别、年龄本机没有采集入口，一律写「未填写」，不编造。
List<String> patientInfoLines({
  String? localId,
  Map<String, dynamic>? latestNutrition,
}) {
  final lines = <String>[
    '姓名：$kUnknownInfoLabel',
    '性别：$kUnknownInfoLabel',
    '年龄：$kUnknownInfoLabel',
    '本机身份编号：${maskedLocalId(localId)}（本机生成，不含姓名与证件号）',
  ];
  final row = latestNutrition;
  if (row == null) {
    lines.add('身高/体重：$kUnknownInfoLabel');
    return lines;
  }
  final parts = <String>[];
  final height = heightOfRow(row);
  final weight = weightOfRow(row);
  if (height != null) parts.add('身高 ${_numText(height)} cm');
  if (weight != null) parts.add('体重 ${_numText(weight)} kg');
  if (parts.isEmpty) {
    lines.add('身高/体重：$kUnknownInfoLabel（有营养记录但缺身高体重）');
    return lines;
  }
  final date = '${row['record_date'] ?? ''}'.trim();
  lines.add('身高/体重：${parts.join(' · ')}${date.isEmpty ? '' : '（记录于 $date）'}');
  return lines;
}

/// R14-12：近期检查段（不含标题）：最近 [limit] 条，每条
/// 「日期 · 类型 · 部位 · 结论（有则显示）」；部位/结论为空就跳过该段
/// （留空与「没有」是两件事，不写「无」）。
///
/// 结论是报告原值，不做解读、不截断；超出 [limit] 时补一行条数说明。
List<String> recentExamLines(
  Iterable<Map<String, dynamic>> rows, {
  int limit = 5,
}) {
  final list = rows.toList()
    ..sort((a, b) => _examDate(b).compareTo(_examDate(a)));
  if (list.isEmpty) return const ['暂无检查记录'];
  final shown = list.take(limit).map(_examLine).toList();
  if (list.length > limit) {
    shown.add('（仅显示最近 $limit 条，共 ${list.length} 条）');
  }
  return shown;
}

String _examDate(Map<String, dynamic> row) =>
    '${row['date'] ?? row['exam_date'] ?? ''}'.trim();

String _examLine(Map<String, dynamic> row) {
  final parts = <String>[];
  final date = _examDate(row);
  if (date.isNotEmpty) parts.add(date);
  parts.add(examTypeRawOfRow(row));
  final bodyPart = '${row['body_part'] ?? ''}'.trim();
  if (bodyPart.isNotEmpty) parts.add(bodyPart);
  final conclusion = '${row['diagnosis'] ?? ''}'.trim();
  if (conclusion.isNotEmpty) parts.add('结论：$conclusion');
  return '- ${parts.join(' · ')}';
}
