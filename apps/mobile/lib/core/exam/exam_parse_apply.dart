/// V13-27：检查报告解析结果的落库编排（PRD §2.1.5 第 5/6 步）。
///
/// 页面只负责选文件、读文本、弹提示；「逐条判定 → 入队 / 写入 / 记账」
/// 放在这里，便于用真实 sqlite 直接测：
/// ① 缺日期或缺关键结论 → 待核对队列 pending，不写 exams；
/// ② 三项齐全 → `ExamRepository.insertWithDedupe`（同日同类型不新增行）；
/// ③ 写入与入队都往已处理清单记一笔（kind=exam，去重键 `exam|日期|类型`），
///    同名同大小再次上传只累加处理时间并落 `skipped_duplicate`。
library;

import 'dart:convert';

import '../db/repositories.dart';
import '../parse/parse_review.dart';
import '../parse/processed_pdf.dart';
import 'activity_score.dart';
import 'exam_parse.dart';
import 'exam_type.dart';

/// 一次检查报告解析的落库结果，页面据此拼提示文案。
class ExamParseApplyReport {
  const ExamParseApplyReport({
    required this.saved,
    required this.duplicates,
    required this.queued,
    required this.failed,
    required this.summaries,
    required this.duplicateUpload,
  });

  /// 新写入 exams 的条数。
  final int saved;

  /// 同日同类型已存在、未新增行的条数。
  final int duplicates;

  /// 进了待核对队列的条数。
  final int queued;

  /// 单条写入抛错、既没写也没入队的条数（只提示，不静默丢弃）。
  final int failed;

  /// 新写入记录的摘要（日期 · 类型 · 项目）。
  final List<String> summaries;

  /// 这份报告（同名同大小）此前已处理过，本次只记账不重复写入。
  final bool duplicateUpload;

  bool get isEmpty =>
      saved == 0 && duplicates == 0 && queued == 0 && failed == 0;

  /// 解析日志一行：各计数 + 首个摘要。
  String get summary {
    final parts = <String>[
      '保存 $saved',
      '重复 $duplicates',
      '待核对 $queued',
      if (failed > 0) '失败 $failed',
      if (summaries.isNotEmpty) summaries.first,
    ];
    return parts.join(' · ');
  }

  /// 直接给用户看的多行提示。
  String get message {
    final parts = <String>[
      if (saved > 0) '已保存 $saved 条：${summaries.join('；')}',
      if (duplicates > 0) '重复 $duplicates 条（同日同类型已存在，未新增行）',
      if (queued > 0) '待核对 $queued 条（缺日期或关键结论，已进待核对队列）',
      if (failed > 0) '失败 $failed 条（单条写入出错，未保存）',
      if (duplicateUpload) '这份报告此前已处理过（同名同大小），本次按重复跳过记账',
    ];
    if (parts.isEmpty) {
      return '没有解析出可保存的检查记录，可在「设置 → 解析待核对队列」里查看原因。';
    }
    return parts.join('\n');
  }
}

/// 把一次解析的多条结果按 PRD §2.1.5 第 5/6 步落库。
///
/// 三个仓储都可注入，生产由页面省略参数走 LocalDb；测试传 ffi 库。
Future<ExamParseApplyReport> applyExamParseResults({
  required String fileName,
  required String content,
  required List<ExamParseResult> results,
  ExamRepository? exams,
  ParseReviewQueueRepository? reviewQueue,
  ProcessedPdfRepository? processedPdfs,
}) async {
  final examRepo = exams ?? ExamRepository();
  final reviewRepo = reviewQueue ?? ParseReviewQueueRepository();
  final processedRepo = processedPdfs ?? ProcessedPdfRepository();

  var saved = 0;
  var duplicates = 0;
  var queued = 0;
  var failed = 0;
  var duplicateUpload = false;
  final summaries = <String>[];

  for (final r in results) {
    final decision = decideExamParseReview(result: r);
    if (decision != null) {
      try {
        await reviewRepo.add(
          fileName: fileName,
          recognizedFields: _recognized(r),
          missingFields: decision.missingFields,
          reason: decision.reason,
        );
        queued += 1;
      } catch (_) {
        // 入队失败也不能让用户以为已处理：计入失败并继续其余记录。
        failed += 1;
      }
      duplicateUpload = await _logProcessed(
            repo: processedRepo,
            fileName: fileName,
            content: content,
            result: r,
          ) ||
          duplicateUpload;
      continue;
    }
    try {
      final row = await examRepo.insertWithDedupe(
        date: r.dateIso!,
        type: r.typeLabel,
        typeCode: r.typeCode,
        bodyPart: r.bodyPart,
        findings: r.findings,
        diagnosis: r.diagnosis,
        score: r.score?.raw,
        scoreType: r.score?.type.code,
        scoreValue: r.score?.value,
        scoreRaw: r.score?.raw,
        note: r.note,
      );
      if (row.duplicate) {
        duplicates += 1;
      } else {
        saved += 1;
        summaries.add(r.summary);
      }
    } catch (_) {
      // 单条写库失败不影响其余记录，但要显式告知，不静默丢弃。
      failed += 1;
    }
    duplicateUpload = await _logProcessed(
          repo: processedRepo,
          fileName: fileName,
          content: content,
          result: r,
        ) ||
        duplicateUpload;
  }

  return ExamParseApplyReport(
    saved: saved,
    duplicates: duplicates,
    queued: queued,
    failed: failed,
    summaries: summaries,
    duplicateUpload: duplicateUpload,
  );
}

/// 已识别字段：只列真拿到的，没拿到的交给 missingFields 说明。
List<String> _recognized(ExamParseResult r) => [
      if (r.dateIso != null) '日期',
      if (r.type != ExamType.other) '类型',
      if ((r.findings ?? '').trim().isNotEmpty) '关键结论',
      if (r.projects.isNotEmpty) '项目',
    ];

/// 已处理清单记账；返回本次是否「同名同大小重复」。
Future<bool> _logProcessed({
  required ProcessedPdfRepository repo,
  required String fileName,
  required String content,
  required ExamParseResult result,
}) async {
  final date = result.dateIso;
  if (date == null) return false;
  try {
    final res = await repo.add(
      fileName: fileName,
      fileSize: content.length,
      date: date,
      kind: ProcessedPdfKind.exam,
      dedupeKey: buildExamDedupeKey(date, result.typeCode),
      resultSummary: jsonEncode({
        'projects': result.projects,
        'findings': result.findings,
      }),
    );
    return res.duplicate;
  } catch (_) {
    // 记账失败不影响主流程。
    return false;
  }
}
