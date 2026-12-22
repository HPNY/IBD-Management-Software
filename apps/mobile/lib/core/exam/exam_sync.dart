import 'dart:convert';

import '../api/ibd_api_client.dart';
import '../db/repositories.dart';
import '../exam/exam_type.dart';
import '../lab/lab_record_key.dart';

/// 服务端检查记录网关（只做一件事：POST 一条检查，返回服务端记录）。
///
/// 抽成接口是为了让「断网重传不重复」可以在无网络环境下单测：
/// 内存实现只记录调用与幂等键，不必起 HTTP 服务。
abstract class ExamPushGateway {
  Future<Map<String, dynamic>> createExam(Map<String, dynamic> payload);
}

class IbdApiExamGateway implements ExamPushGateway {
  IbdApiExamGateway(this.api);

  final IbdApiClient api;

  @override
  Future<Map<String, dynamic>> createExam(Map<String, dynamic> payload) {
    return api.createExam(payload);
  }
}

class ExamSyncReport {
  const ExamSyncReport({
    required this.pushed,
    required this.duplicates,
    required this.failed,
    this.error,
    this.firstErrorKey,
  });

  /// 新推送成功（服务端新建）的条数。
  final int pushed;

  /// 服务端已有同一去重键、按重复返回的条数（不新增行）。
  final int duplicates;

  /// 失败的条数（网络、鉴权、服务端异常）。
  final int failed;
  final String? error;
  final String? firstErrorKey;

  bool get ok => failed == 0;

  String get summary {
    if (pushed == 0 && duplicates == 0 && failed == 0) {
      return '没有待推送的检查记录';
    }
    final parts = <String>[
      if (pushed > 0) '新推送 $pushed 条',
      if (duplicates > 0) '已存在 $duplicates 条（未重复新增）',
      if (failed > 0) '失败 $failed 条',
    ];
    return parts.join('，');
  }
}

/// V13-18：把本机尚未推送的检查记录推到服务端。
///
/// 幂等口径：`clientRecordKey = exam|日期|typeCode`，与本机记录级去重键同源。
/// 服务端 `(patientId, clientRecordKey)` 唯一，因此断网期间重复点击同步、
/// 或多端各推一次，都只会命中已有行，不会产生第二条记录。
class ExamSyncService {
  ExamSyncService({ExamPushGateway? gateway, ExamRepository? repo})
      : _gateway = gateway,
        _repo = repo ?? ExamRepository();

  final ExamPushGateway? _gateway;
  final ExamRepository _repo;

  Future<ExamSyncReport> pushPending({
    ExamPushGateway? gateway,
    int limit = 50,
  }) async {
    final gw = gateway ?? _gateway;
    if (gw == null) {
      return const ExamSyncReport(
        pushed: 0,
        duplicates: 0,
        failed: 0,
        error: '未配置服务端连接',
      );
    }
    final rows = await _repo.pendingSync(limit: limit);
    var pushed = 0;
    var duplicates = 0;
    var failed = 0;
    String? error;
    String? firstErrorKey;
    for (final row in rows) {
      final id = row['id'] as String? ?? '';
      final date = (row['date'] ?? '').toString();
      final typeCode = examTypeCodeOfRow(row);
      final key = buildExamRecordKey(date: date, type: typeCode);
      try {
        final res = await gw.createExam(ExamSyncPayload.of(row));
        final serverId = (res['id'] ?? '').toString();
        if (serverId.isEmpty) {
          failed += 1;
          error ??= '服务端未返回记录 id';
          firstErrorKey ??= key;
          continue;
        }
        await _repo.markSynced(id, serverId);
        if (res['duplicate'] == true) {
          duplicates += 1;
        } else {
          pushed += 1;
        }
      } catch (e) {
        failed += 1;
        error ??= e.toString();
        firstErrorKey ??= key;
      }
    }
    return ExamSyncReport(
      pushed: pushed,
      duplicates: duplicates,
      failed: failed,
      error: error,
      firstErrorKey: firstErrorKey,
    );
  }
}

/// 本机行 → 服务端推送载荷（纯函数，便于单测断言字段口径）。
class ExamSyncPayload {
  static Map<String, dynamic> of(Map<String, dynamic> row) {
    String text(String column) => (row[column] ?? '').toString().trim();
    final date = text('date');
    final typeCode = examTypeCodeOfRow(row);
    final scoreType = text('score_type');
    return {
      'date': date,
      'type': text('type'),
      'typeCode': typeCode,
      if (text('body_part').isNotEmpty) 'bodyPart': text('body_part'),
      if (text('findings').isNotEmpty) 'findings': text('findings'),
      if (text('diagnosis').isNotEmpty) 'diagnosis': text('diagnosis'),
      if (scoreType.isNotEmpty)
        'activityScore': {
          'scoreType': scoreType,
          if (row['score_value'] != null) 'scoreValue': row['score_value'],
          if (text('score_raw').isNotEmpty) 'scoreRaw': text('score_raw'),
          if (text('score_table_version').isNotEmpty)
            'tableVersion': text('score_table_version'),
        },
      // 报告索引只是字符串；原件是否已按「用完即删」删除，由客户端声明。
      if (text('report_path').isNotEmpty) 'reportPath': text('report_path'),
      if (text('comparison').isNotEmpty) 'comparison': text('comparison'),
      'clientRecordKey': buildExamRecordKey(date: date, type: typeCode),
      'deviceId': 'mobile',
      'hlcWallMs': DateTime.now().millisecondsSinceEpoch,
      'hlcCounter': 0,
    };
  }
}

/// 便于在日志/错误信息里定位一条检查（不含报告原文）。
String examSyncLabel(Map<String, dynamic> row) {
  final type = (row['type'] ?? '').toString().trim();
  return '${row['date'] ?? ''} $type'.trim();
}

/// 调试/导出用：把一条本机检查转成推送载荷（不发送）。
String encodeExamPayload(Map<String, dynamic> row) {
  return jsonEncode({
    'date': row['date'],
    'type': row['type'],
    'typeCode': examTypeCodeOfRow(row),
    'clientRecordKey': buildExamRecordKey(
      date: (row['date'] ?? '').toString(),
      type: examTypeCodeOfRow(row),
    ),
    'reportPath': row['report_path'],
  });
}
