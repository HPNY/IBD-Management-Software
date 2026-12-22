import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/records/adverse_sync.dart';
import 'package:ibd_mobile/core/records/record_repositories.dart';
import 'support/test_db.dart';

class _FakeGateway implements AdversePushGateway {
  _FakeGateway({this.fail = false});

  final bool fail;
  final List<Map<String, dynamic>> calls = [];

  @override
  Future<Map<String, dynamic>> createAdverseEvent(
    Map<String, dynamic> payload,
  ) async {
    calls.add(payload);
    if (fail) throw Exception('boom');
    return {'id': 'srv-${calls.length}'};
  }
}

void main() {
  test('载荷口径：只推服务端需要的字段，备注为空不推', () {
    final payload = AdverseSyncPayload.of({
      'medication_id': ' M1 ',
      'title': ' 带状疱疹 ',
      'severity': 'moderate',
      'occurred_at': ' 2026-12-01 ',
      'notes': '   ',
    });
    expect(payload, {
      'medicationId': 'M1',
      'title': '带状疱疹',
      'severity': 'moderate',
      'occurredAt': '2026-12-01',
    });
    final withNotes = AdverseSyncPayload.of({
      'medication_id': 'M1',
      'title': '反复感染',
      'severity': '',
      'occurred_at': '2026-12-02',
      'notes': ' 两周后缓解 ',
    });
    expect(withNotes['severity'], 'mild');
    expect(withNotes['notes'], '两周后缓解');
  });

  test('推送成功后回写 server_id，重复同步不再推', () async {
    final db = await openTestDb('ibders_adverse_sync_ok');
    final repo = AdverseEventRepository(database: db);
    await repo.insert(
      medicationId: 'M1',
      title: '带状疱疹',
      severity: 'moderate',
      occurredAt: '2026-12-01',
    );
    await repo.insert(
      medicationId: 'M1',
      title: '反复感染',
      occurredAt: '2026-12-05',
      notes: '门诊已处理',
    );
    final gateway = _FakeGateway();
    final service = AdverseSyncService(gateway: gateway, repo: repo);

    final first = await service.pushPending();
    expect(first.ok, isTrue);
    expect(first.pushed, 2);
    expect(first.failed, 0);
    expect(gateway.calls, hasLength(2));
    expect(gateway.calls.first['medicationId'], 'M1');
    expect(await repo.countPendingSync(), 0);

    final second = await service.pushPending();
    expect(second.pushed, 0);
    expect(gateway.calls, hasLength(2));
    expect(second.summary, '没有待同步的不良反应');
    await db.close();
  });

  test('推送失败留在本机，可下次再试', () async {
    final db = await openTestDb('ibders_adverse_sync_fail');
    final repo = AdverseEventRepository(database: db);
    await repo.insert(
      medicationId: 'M1',
      title: '带状疱疹',
      occurredAt: '2026-12-01',
    );
    final service = AdverseSyncService(
      gateway: _FakeGateway(fail: true),
      repo: repo,
    );

    final report = await service.pushPending();
    expect(report.ok, isFalse);
    expect(report.failed, 1);
    expect(report.error, contains('boom'));
    expect(report.firstErrorKey, contains('M1'));
    expect(await repo.countPendingSync(), 1);
    await db.close();
  });

  test('未配置服务端连接时说明清楚，不当作同步成功', () async {
    final db = await openTestDb('ibders_adverse_sync_none');
    final repo = AdverseEventRepository(database: db);
    await repo.insert(
      medicationId: 'M1',
      title: '带状疱疹',
      occurredAt: '2026-12-01',
    );
    final report = await AdverseSyncService(repo: repo).pushPending();
    expect(report.ok, isFalse);
    expect(report.summary, '未配置服务端连接');
    expect(await repo.countPendingSync(), 1);
    await db.close();
  });

  test('v31：server_id / synced_at 列幂等补齐', () async {
    final db = await openTestDb('ibders_adverse_sync_cols');
    await LocalDb.instance.addAdverseSyncColumns(db);
    await LocalDb.instance.addAdverseSyncColumns(db);
    final info = await db.rawQuery('PRAGMA table_info(adverse_events)');
    final names = [for (final r in info) '${r['name']}'];
    expect(names, contains('server_id'));
    expect(names, contains('synced_at'));
    await db.close();
  });
}
