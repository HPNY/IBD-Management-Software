import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../auth/auth_session.dart';
import 'api_config.dart';

class PresignResult {
  PresignResult({
    required this.objectKey,
    required this.uploadUrl,
    required this.method,
    required this.headers,
    required this.expiresAt,
    required this.driver,
  });

  final String objectKey;
  final String uploadUrl;
  final String method;
  final Map<String, String> headers;
  final String expiresAt;
  final String driver;

  factory PresignResult.fromJson(Map<String, dynamic> json) {
    final rawHeaders = json['headers'];
    return PresignResult(
      objectKey: json['objectKey'] as String,
      uploadUrl: json['uploadUrl'] as String,
      method: (json['method'] as String?) ?? 'PUT',
      headers: rawHeaders is Map
          ? rawHeaders.map((k, v) => MapEntry(k.toString(), v.toString()))
          : <String, String>{},
      expiresAt: (json['expiresAt'] as String?) ?? '',
      driver: (json['driver'] as String?) ?? 'local',
    );
  }
}

class ParseJobDto {
  ParseJobDto({
    required this.id,
    required this.status,
    required this.objectKey,
    this.items = const [],
    this.engine,
    this.error,
  });

  final String id;
  final String status;
  final String objectKey;
  final List<dynamic> items;

  /// T2：解析引擎（skill|ai）；旧任务无此字段（服务端迁移前的历史数据）
  final String? engine;
  final String? error;

  factory ParseJobDto.fromJson(Map<String, dynamic> json) {
    return ParseJobDto(
      id: json['id'] as String,
      status: (json['status'] as String?) ?? 'queued',
      objectKey: (json['objectKey'] as String?) ?? '',
      items: (json['items'] as List?) ?? const [],
      engine: json['engine'] as String?,
      error: json['error'] as String?,
    );
  }
}

/// M-28 内容包读取接口前缀（服务端 `@Public()`：食谱不含用户数据，
/// App 可能在登录前就展示食谱）。
const String kRecipeContentPackPath = '/api/v1/recipe-content/pack';

class IbdApiException implements Exception {
  IbdApiException(this.message, {this.body, this.statusCode});

  final String message;
  final String? body;
  final int? statusCode;

  @override
  String toString() =>
      body == null || body!.isEmpty ? message : '$message\n$body';
}

/// 业务 API：自动附带 Bearer；401 时尝试 refresh 一次。
class IbdApiClient {
  IbdApiClient(this.config, this.session, {http.Client? client})
      : _client = client ?? http.Client();

  final ApiConfig config;
  final AuthSession session;
  final http.Client _client;

  Future<http.Response> _send(
    String method,
    Uri uri, {
    Map<String, String>? headers,
    Object? body,
    bool auth = true,
    bool isJsonBody = true,
  }) async {
    Future<http.Response> once() async {
      final h = {
        if (isJsonBody && body != null) 'content-type': 'application/json',
        // S5-1g：带 accessToken 的受保护请求统一附带 X-PoP（每个请求尝试新 nonce，
        // 签名 `METHOD|uri.path|nonce`，pathname 不含 query/hash）；auth=false 时不带。
        if (auth) ...await session.authHeadersFor(method, uri.path),
        ...?headers,
      };
      final encoded =
          body == null ? null : (body is String ? body : jsonEncode(body));
      switch (method) {
        case 'GET':
          return _client.get(uri, headers: h);
        case 'POST':
          return _client.post(uri, headers: h, body: encoded);
        case 'PUT':
          return _client.put(uri, headers: h, body: encoded);
        case 'PATCH':
          return _client.patch(uri, headers: h, body: encoded);
        case 'DELETE':
          return _client.delete(uri, headers: h, body: encoded);
        default:
          throw ArgumentError('unsupported $method');
      }
    }

    var res = await once();
    if (res.statusCode == 401 && auth) {
      // 刷新成功后重签：once() 会为新 token 重新生成 X-PoP nonce/签名。
      final ok = await session.tryRefresh();
      if (ok) res = await once();
    }
    return res;
  }

  void _ensureOk(http.Response res, String op) {
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw IbdApiException(
        '$op failed: HTTP ${res.statusCode}',
        body: utf8.decode(res.bodyBytes, allowMalformed: true),
        statusCode: res.statusCode,
      );
    }
  }

  Map<String, dynamic> _json(http.Response res) =>
      jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;

  Future<List<dynamic>> listLabs() async {
    final res = await _send('GET', config.uri('/api/v1/labs'));
    _ensureOk(res, 'listLabs');
    return jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
  }

  Future<Map<String, dynamic>> createLab({
    required String date,
    String? hospital,
    required List<Map<String, dynamic>> items,
    String source = 'manual',
    String deviceId = 'mobile',
  }) async {
    final res = await _send(
      'POST',
      config.uri('/api/v1/labs'),
      body: {
        'date': date,
        if (hospital != null && hospital.isNotEmpty) 'hospital': hospital,
        'items': items,
        'source': source,
        'deviceId': deviceId,
      },
    );
    _ensureOk(res, 'createLab');
    return _json(res);
  }

  /// V13-18：推送一条检查记录（报告索引只存字符串）。
  ///
  /// 服务端按 `(patientId, clientRecordKey)` 幂等：重复推送返回已有记录并带
  /// `duplicate: true`，因此断网重传不会产生第二条。
  Future<Map<String, dynamic>> createExam(Map<String, dynamic> payload) async {
    final res = await _send(
      'POST',
      config.uri('/api/v1/exams'),
      body: payload,
    );
    _ensureOk(res, 'createExam');
    return _json(res);
  }

  /// R14-07：推送一条不良反应事件到服务端（挂在某种用药下）。
  ///
  /// 服务端 `POST /api/v1/medications/:id/adverse-events`，需要该用药属于
  /// 当前用户；归属校验失败返回 404/403，由调用方计入失败、不丢本机记录。
  Future<Map<String, dynamic>> createAdverseEvent({
    required String medicationId,
    required String title,
    String severity = 'mild',
    required String occurredAt,
    String? notes,
  }) async {
    final res = await _send(
      'POST',
      config.uri('/api/v1/medications/${medicationId.trim()}/adverse-events'),
      body: {
        'title': title,
        'severity': severity,
        'occurredAt': occurredAt,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
      },
    );
    _ensureOk(res, 'createAdverseEvent');
    return _json(res);
  }

  Future<List<dynamic>> listAdverseEvents(String medicationId) async {
    final res = await _send(
      'GET',
      config.uri('/api/v1/medications/${medicationId.trim()}/adverse-events'),
    );
    _ensureOk(res, 'listAdverseEvents');
    return jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
  }

  Future<List<dynamic>> listExams({String? patientId}) async {
    final res = await _send(
      'GET',
      config.uri(
        '/api/v1/exams${patientId == null || patientId.isEmpty ? '' : '?patientId=$patientId'}',
      ),
    );
    _ensureOk(res, 'listExams');
    return jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
  }

  Future<PresignResult> presign({
    required String filename,
    String contentType = 'application/octet-stream',
    int expiresInSec = 900,
  }) async {
    final res = await _send(
      'POST',
      config.uri('/api/v1/files/presign'),
      body: {
        'filename': filename,
        'contentType': contentType,
        'expiresInSec': expiresInSec,
      },
    );
    _ensureOk(res, 'presign');
    return PresignResult.fromJson(_json(res));
  }

  Future<void> uploadBytes({
    required PresignResult presign,
    required Uint8List bytes,
    String? contentType,
  }) async {
    final headers = {
      ...presign.headers,
      if (contentType != null) 'content-type': contentType,
    };
    final uri = Uri.parse(presign.uploadUrl);
    // 直传 URL 不带 JWT（local 用 HMAC；s3 用预签名）
    final streamed = http.Request(presign.method, uri)
      ..headers.addAll(headers)
      ..bodyBytes = bytes;
    final res = await _client.send(streamed);
    final body = await res.stream.bytesToString();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw IbdApiException('upload failed: HTTP ${res.statusCode}',
          body: body);
    }
  }

  Future<ParseJobDto> enqueueParse({
    required String objectKey,
    String? hospitalHint,
    String? reportType,
  }) async {
    final res = await _send(
      'POST',
      config.uri('/api/v1/parse/jobs'),
      body: {
        'objectKey': objectKey,
        if (hospitalHint != null && hospitalHint.isNotEmpty)
          'hospitalHint': hospitalHint,
        if (reportType != null && reportType.isNotEmpty)
          'reportType': reportType,
      },
    );
    _ensureOk(res, 'enqueueParse');
    return ParseJobDto.fromJson(_json(res));
  }

  Future<ParseJobDto> getParseJob(String id) async {
    final res = await _send('GET', config.uri('/api/v1/parse/jobs/$id'));
    _ensureOk(res, 'getParseJob');
    return ParseJobDto.fromJson(_json(res));
  }

  /// 用完即删：删除该 job 的云端 PDF 原件（幂等）。
  Future<bool> deleteParseSource(String jobId) async {
    final res = await _send(
      'POST',
      config.uri('/api/v1/parse/jobs/$jobId/delete-source'),
      body: const {},
    );
    _ensureOk(res, 'deleteParseSource');
    return _json(res)['sourceDeleted'] == true;
  }

  /// @Deprecated 服务端为防 IDOR 已拒绝裸 objectKey 删除。
  /// 请使用 [deleteParseSource]（带 job 归属校验）。
  Future<void> deleteObject(String objectKey) async {
    final res = await _send(
      'DELETE',
      config.uri('/api/v1/files/object', {'objectKey': objectKey}),
    );
    _ensureOk(res, 'deleteObject');
  }

  Future<List<dynamic>> listProtocols() async {
    final res = await _send('GET', config.uri('/api/v1/injections/protocols'));
    _ensureOk(res, 'listProtocols');
    return jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
  }

  Future<Map<String, dynamic>> generateSchedule({
    required String drugKey,
    required String startDate,
    String? untilDate,
  }) async {
    final res = await _send(
      'POST',
      config.uri('/api/v1/injections/schedule'),
      body: {
        'drugKey': drugKey,
        'startDate': startDate,
        if (untilDate != null) 'untilDate': untilDate,
      },
    );
    _ensureOk(res, 'generateSchedule');
    return _json(res);
  }

  Future<List<dynamic>> listInjections() async {
    final res = await _send('GET', config.uri('/api/v1/injections'));
    _ensureOk(res, 'listInjections');
    return jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
  }

  Future<List<dynamic>> listDueReminders() async {
    final res = await _send('GET', config.uri('/api/v1/reminders/due'));
    _ensureOk(res, 'listDueReminders');
    return jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
  }

  Future<Map<String, dynamic>> completeInjection(
    String id, {
    String? actualDate,
    bool rescheduleDelay = true,
  }) async {
    final res = await _send(
      'POST',
      config.uri('/api/v1/injections/$id/complete'),
      body: {
        if (actualDate != null) 'actualDate': actualDate,
        'rescheduleDelay': rescheduleDelay,
      },
    );
    _ensureOk(res, 'completeInjection');
    return _json(res);
  }

  // T6：原 ensureInjectionReminderRule（/reminders 同步）为无调用方死代码，
  // 已删除（本地提醒为权威，local-first 语义；服务端 reminder_rules 表保留不动）。

  Future<List<dynamic>> listCurrentMedications() async {
    final res = await _send('GET', config.uri('/api/v1/medications/current'));
    _ensureOk(res, 'listCurrentMedications');
    return jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
  }

  Future<Map<String, dynamic>> medicationTimeline() async {
    final res = await _send('GET', config.uri('/api/v1/medications/timeline'));
    _ensureOk(res, 'medicationTimeline');
    return _json(res);
  }

  Future<Map<String, dynamic>> createMedication(
      Map<String, dynamic> body) async {
    final res =
        await _send('POST', config.uri('/api/v1/medications'), body: body);
    _ensureOk(res, 'createMedication');
    return _json(res);
  }

  Future<List<dynamic>> geoCities() async {
    final res = await _send('GET', config.uri('/api/v1/geo-community/cities'));
    _ensureOk(res, 'geoCities');
    return _json(res) as List<dynamic>;
  }

  Future<List<dynamic>> geoPosts(String city) async {
    final res = await _send(
      'GET',
      config
          .uri('/api/v1/geo-community/posts?city=${Uri.encodeComponent(city)}'),
    );
    _ensureOk(res, 'geoPosts');
    return _json(res) as List<dynamic>;
  }

  Future<Map<String, dynamic>> createGeoPost({
    required String city,
    required String content,
    String? nickname,
  }) async {
    final res = await _send(
      'POST',
      config.uri('/api/v1/geo-community/posts'),
      body: {
        'city': city,
        'content': content,
        if (nickname != null) 'nickname': nickname,
      },
    );
    _ensureOk(res, 'createGeoPost');
    return _json(res);
  }

  Future<Map<String, dynamic>> drugReviewSummary(String drug) async {
    final res = await _send(
      'GET',
      config.uri(
          '/api/v1/drug-reviews/summary?drug=${Uri.encodeComponent(drug)}'),
    );
    _ensureOk(res, 'drugReviewSummary');
    return _json(res);
  }

  Future<Map<String, dynamic>> confirmDoctorGrant(
    String code, {
    List<String>? scope,
    String? wrappedDek,
  }) async {
    final res = await _send(
      'POST',
      config.uri('/api/v1/doctor-grants/confirm'),
      body: {
        'code': code,
        if (scope != null) 'scope': scope,
        if (wrappedDek != null) 'wrappedDek': wrappedDek,
      },
    );
    _ensureOk(res, 'confirmDoctorGrant');
    return _json(res);
  }

  Future<Map<String, dynamic>> revokeDoctorGrant(String grantId) async {
    final res = await _send(
      'POST',
      config.uri('/api/v1/doctor-grants/$grantId/revoke'),
    );
    _ensureOk(res, 'revokeDoctorGrant');
    return _json(res);
  }

  /// T5：患者侧我的授权列表（/doctor-grants/mine，确认后 code 服务端脱敏为 null）
  Future<List<Map<String, dynamic>>> myDoctorGrants() async {
    final res = await _send('GET', config.uri('/api/v1/doctor-grants/mine'));
    _ensureOk(res, 'myDoctorGrants');
    return _decodeObjectList(res);
  }

  /// T5：患者侧医生建议列表（/doctor-patient/notes）
  Future<List<Map<String, dynamic>>> doctorPatientNotes() async {
    final res = await _send('GET', config.uri('/api/v1/doctor-patient/notes'));
    _ensureOk(res, 'doctorPatientNotes');
    return _decodeObjectList(res);
  }

  /// T5：患者侧授权审计列表（/doctor-patient/audits）
  Future<List<Map<String, dynamic>>> doctorPatientAudits() async {
    final res = await _send('GET', config.uri('/api/v1/doctor-patient/audits'));
    _ensureOk(res, 'doctorPatientAudits');
    return _decodeObjectList(res);
  }

  /// 解码顶层数组（或 {items|notes|audits|grants: [...]} 包装）为对象列表。
  List<Map<String, dynamic>> _decodeObjectList(http.Response res) {
    final dynamic data = jsonDecode(utf8.decode(res.bodyBytes));
    final List<dynamic> list = data is List
        ? data
        : (data is Map
            ? (data['items'] ??
                data['notes'] ??
                data['audits'] ??
                data['grants'] ??
                const []) as List<dynamic>
            : const []);
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> updateMedication(
      String id, Map<String, dynamic> body) async {
    final res =
        await _send('PATCH', config.uri('/api/v1/medications/$id'), body: body);
    _ensureOk(res, 'updateMedication');
    return _json(res);
  }

  Future<Map<String, dynamic>> stopMedication(
    String id, {
    String? reason,
    String? endDate,
  }) async {
    final res = await _send(
      'POST',
      config.uri('/api/v1/medications/$id/stop'),
      body: {
        if (reason != null) 'reason': reason,
        if (endDate != null) 'endDate': endDate,
      },
    );
    _ensureOk(res, 'stopMedication');
    return _json(res);
  }

  Future<Map<String, dynamic>> switchMedication(
      Map<String, dynamic> body) async {
    final res = await _send(
      'POST',
      config.uri('/api/v1/medications/switch'),
      body: body,
    );
    _ensureOk(res, 'switchMedication');
    return _json(res);
  }

  Future<Map<String, dynamic>> addAdverseEvent(
    String medId,
    Map<String, dynamic> body,
  ) async {
    final res = await _send(
      'POST',
      config.uri('/api/v1/medications/$medId/adverse-events'),
      body: body,
    );
    _ensureOk(res, 'addAdverseEvent');
    return _json(res);
  }

  // ---------------------------------------------------------------- M-28 内容包

  /// M-28：取当前发布版本的 `manifest.json` 原文。
  ///
  /// 公开接口（`auth: false`）：食谱内容不含用户数据，且 App 可能在登录前展示食谱。
  /// 返回 null 表示服务端还没发布过任何版本（404 `no_release`）——那是正常态，
  /// 调用方按「没有更新」处理，不要当错误报给用户。
  Future<Uint8List?> recipePackManifest() async {
    final res = await _send(
      'GET',
      config.uri('$kRecipeContentPackPath/manifest'),
      auth: false,
    );
    if (res.statusCode == 404) return null;
    _ensureOk(res, 'recipePackManifest');
    // 用 bodyBytes 而不是 body：校验和算的是**字节**，
    // 经 body 解码再编码一遍可能改变非 ASCII 内容的字节表示。
    return res.bodyBytes;
  }

  /// M-28：下载一个内容包文件。[name] 不带扩展名（`recipes` / `labels` /
  /// `nutrients_zh`），与契约 §4.3 的 `/files/:name` 一致。
  Future<Uint8List> recipePackFile(String name) async {
    final res = await _send(
      'GET',
      config.uri('$kRecipeContentPackPath/files/$name'),
      auth: false,
    );
    _ensureOk(res, 'recipePackFile($name)');
    return res.bodyBytes;
  }

  void dispose() => _client.close();
}
