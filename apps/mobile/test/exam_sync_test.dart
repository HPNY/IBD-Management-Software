import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/exam/exam_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

/// V13-18 检查记录服务端化：断网先落本机，联网同步不重复。
void main() {
  setUpAll(sqfliteFfiInit);

  group('推送载荷', () {
    test('包含幂等键、报告索引与评分三拆，且不伪造空字段', () {
      final payload = ExamSyncPayload.of(const {
        'date': '2026-12-01',
        'type': '肠镜',
        'type_code': 'colonoscopy',
        'findings': '回肠末端充血',
        'score_type': 'SES-CD',
        'score_value': 12.0,
        'score_raw': 'SES-CD 12',
        'report_path': 'exams/2026-12-01/a.pdf',
        'comparison': '较上次好转',
      });
      expect(payload['clientRecordKey'], 'exam|2026-12-01|colonoscopy');
      expect(payload['reportPath'], 'exams/2026-12-01/a.pdf');
      expect((payload['activityScore'] as Map)['scoreType'], 'SES-CD');
      expect((payload['activityScore'] as Map)['scoreValue'], 12.0);
      expect(payload['deviceId'], 'mobile');
    });

    test('字段为空不阻塞：只带必填项，不产生空字符串键', () {
      final payload = ExamSyncPayload.of(const {
        'date': '2026-12-01',
        'type': '',
        'type_code': '',
        'report_path': '',
      });
      expect(payload['date'], '2026-12-01');
      expect(payload['typeCode'], 'other');
      expect(payload.containsKey('reportPath'), isFalse);
      expect(payload.containsKey('activityScore'), isFalse);
    });
  });

  group('同步服务', () {
    late Database db;
    late ExamRepository repo;
    late _MemoryGateway gateway;
    late ExamSyncService service;

    setUp(() async {
      db = await openTestDb('ibders_exam_sync');
      repo = ExamRepository(database: db);
      gateway = _MemoryGateway();
      service = ExamSyncService(gateway: gateway, repo: repo);
    });

    tearDown(() async {
      await db.close();
    });

    Future<String> seedExam({String date = '2026-12-01'}) => repo.insert(
          date: date,
          type: '肠镜',
          typeCode: 'colonoscopy',
          findings: '回肠末端充血',
          reportPath: 'exams/$date/a.pdf',
        );

    test('首次推送成功并回写 server_id，待推送队列清空', () async {
      final id = await seedExam();
      expect(await repo.countPendingSync(), 1);

      final report = await service.pushPending();

      expect(report.ok, isTrue);
      expect(report.pushed, 1);
      expect(report.duplicates, 0);
      expect(report.summary, contains('新推送 1 条'));
      expect(gateway.calls, 1);
      expect(await repo.countPendingSync(), 0);

      final rows = await db.query('exams', where: 'id = ?', whereArgs: [id]);
      expect(rows.single['server_id'], 'srv-1');
      expect(rows.single['synced_at'], isNotNull);
    });

    test('断网后重推同一记录：服务端返回重复，本机不新增行', () async {
      await seedExam();
      // 模拟断网期间另一台设备已推送同一条：本机 server_id 仍为空。
      gateway.duplicateOnAll = true;

      final report = await service.pushPending();

      expect(report.pushed, 0);
      expect(report.duplicates, 1);
      expect(report.summary, contains('已存在 1 条'));
      expect(await repo.countPendingSync(), 0);
      final all = await repo.listAll();
      expect(all.length, 1);
    });

    test('推送失败：计入 failed，本机保留待推送状态，不清空数据', () async {
      await seedExam();
      gateway.failure = 'SocketException: 网络不可用';

      final report = await service.pushPending();

      expect(report.ok, isFalse);
      expect(report.failed, 1);
      expect(report.error, contains('网络不可用'));
      expect(report.firstErrorKey, 'exam|2026-12-01|colonoscopy');
      expect(await repo.countPendingSync(), 1);
      expect((await repo.listAll()).single['findings'], '回肠末端充血');
    });

    test('服务端未返回 id 视为失败，不写入空的 server_id', () async {
      await seedExam();
      gateway.emptyId = true;

      final report = await service.pushPending();

      expect(report.failed, 1);
      expect(await repo.countPendingSync(), 1);
      final row = (await repo.listAll()).single;
      expect(row['server_id'], anyOf(isNull, ''));
    });

    test('没有待推送记录时报告为空而不是报错', () async {
      final report = await service.pushPending();
      expect(report.ok, isTrue);
      expect(report.summary, '没有待推送的检查记录');
      expect(gateway.calls, 0);
    });

    test('未配置网关时给出明确原因，不静默成功', () async {
      final bare = ExamSyncService(repo: repo);
      final report = await bare.pushPending();
      expect(report.ok, isTrue);
      expect(report.error, '未配置服务端连接');
    });
  });
}

/// 记录调用次数与幂等键的内存网关（不起 HTTP 服务）。
class _MemoryGateway implements ExamPushGateway {
  int calls = 0;
  bool duplicateOnAll = false;
  bool emptyId = false;
  String? failure;
  final List<Map<String, dynamic>> payloads = [];

  @override
  Future<Map<String, dynamic>> createExam(Map<String, dynamic> payload) async {
    calls += 1;
    payloads.add(payload);
    if (failure != null) {
      throw Exception(failure);
    }
    if (emptyId) {
      return {'date': payload['date']};
    }
    return {
      'id': 'srv-$calls',
      if (duplicateOnAll) 'duplicate': true,
    };
  }
}
