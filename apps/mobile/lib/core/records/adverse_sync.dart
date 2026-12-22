import '../api/ibd_api_client.dart';
import 'record_repositories.dart';

/// R14-07：把本机不良反应事件推到服务端已有接口（T12 的「接现有 API」）。
///
/// 服务端 `POST /api/v1/medications/:id/adverse-events` 早已存在，此前 App 只在本机
/// 记录，没有同步通路。本文件只做一件事：逐条推送尚未推送的事件，推成功后回写
/// `server_id`，因此重复点同步不会在服务端建出第二条。
///
/// 不做因果判断、不给处理建议；失败的行留在本机，下次再试。
abstract class AdversePushGateway {
  Future<Map<String, dynamic>> createAdverseEvent(
    Map<String, dynamic> payload,
  );
}

class IbdApiAdverseGateway implements AdversePushGateway {
  IbdApiAdverseGateway(this.api);

  final IbdApiClient api;

  @override
  Future<Map<String, dynamic>> createAdverseEvent(
    Map<String, dynamic> payload,
  ) {
    return api.createAdverseEvent(
      medicationId: '${payload['medicationId'] ?? ''}',
      title: '${payload['title'] ?? ''}',
      severity: '${payload['severity'] ?? 'mild'}',
      occurredAt: '${payload['occurredAt'] ?? ''}',
      notes: payload['notes'] == null ? null : '${payload['notes']}',
    );
  }
}

class AdverseSyncReport {
  const AdverseSyncReport({
    required this.pushed,
    required this.failed,
    this.error,
    this.firstErrorKey,
  });

  /// 新推送成功的条数。
  final int pushed;

  /// 失败条数（网络、鉴权、归属校验、服务端异常）。
  final int failed;
  final String? error;
  final String? firstErrorKey;

  bool get ok => failed == 0 && error == null;

  String get summary {
    if (pushed == 0 && failed == 0) {
      return error ?? '没有待同步的不良反应';
    }
    final parts = <String>[
      if (pushed > 0) '已同步 $pushed 条',
      if (failed > 0) '失败 $failed 条',
    ];
    return parts.join('，');
  }
}

/// 本机行 → 服务端推送载荷（纯函数，便于单测断言字段口径）。
class AdverseSyncPayload {
  static Map<String, dynamic> of(Map<String, dynamic> row) {
    String text(String column) => (row[column] ?? '').toString().trim();
    final notes = text('notes');
    final severity = text('severity');
    return {
      'medicationId': text('medication_id'),
      'title': text('title'),
      'severity': severity.isEmpty ? 'mild' : severity,
      'occurredAt': text('occurred_at'),
      if (notes.isNotEmpty) 'notes': notes,
    };
  }
}

/// 逐条推送本机未同步的不良反应；失败不抛，计入报告。
class AdverseSyncService {
  AdverseSyncService(
      {AdversePushGateway? gateway, AdverseEventRepository? repo})
      : _gateway = gateway,
        _repo = repo ?? AdverseEventRepository();

  final AdversePushGateway? _gateway;
  final AdverseEventRepository _repo;

  Future<AdverseSyncReport> pushPending({
    AdversePushGateway? gateway,
    int limit = 50,
  }) async {
    final gw = gateway ?? _gateway;
    if (gw == null) {
      return const AdverseSyncReport(
        pushed: 0,
        failed: 0,
        error: '未配置服务端连接',
      );
    }
    final rows = await _repo.pendingSync(limit: limit);
    var pushed = 0;
    var failed = 0;
    String? error;
    String? firstErrorKey;
    for (final row in rows) {
      final id = (row['id'] ?? '').toString();
      final key = '${row['medication_id'] ?? ''}|${row['title'] ?? ''}|'
          '${row['occurred_at'] ?? ''}';
      try {
        final res = await gw.createAdverseEvent(AdverseSyncPayload.of(row));
        final serverId = (res['id'] ?? '').toString();
        if (serverId.isEmpty) {
          failed += 1;
          error ??= '服务端未返回事件 id';
          firstErrorKey ??= key;
          continue;
        }
        await _repo.markSynced(id, serverId);
        pushed += 1;
      } catch (e) {
        failed += 1;
        error ??= e.toString();
        firstErrorKey ??= key;
      }
    }
    return AdverseSyncReport(
      pushed: pushed,
      failed: failed,
      error: error,
      firstErrorKey: firstErrorKey,
    );
  }
}
