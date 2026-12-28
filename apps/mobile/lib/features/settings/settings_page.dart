import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api/api_config.dart';
import '../../core/api/sync_api.dart';
import '../../core/auth/auth_session.dart';
import '../../core/backup/backup_service.dart';
import '../../core/db/local_db.dart';
import '../../core/identity/local_identity.dart';
import '../../core/notify/reminder_prefs.dart';
import '../../core/notify/reminder_scheduler.dart';
import '../../core/push/push_bootstrap.dart';
import '../../core/parse/parse_review.dart';
import '../../core/push/push_service.dart';
import '../../core/skill/local_skill_store.dart';
import '../../core/diagnostics/diagnostics_prefs.dart';
import '../../core/i18n/app_locale.dart';
import '../../core/ui/accessibility.dart';
import '../../core/ui/cards.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';
import '../auth/login_page.dart';
import '../parse/parse_review_page.dart';
import '../parse/processed_pdf_page.dart';
import 'data_check_page.dart';
import 'followup_page.dart';
import '../../core/parse/processed_pdf.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    this.embedded = false,
    this.syncOn = false,
    this.restoreSyncApi,
    this.backupService,
  });

  final bool embedded;
  final bool syncOn;

  /// [pop-restore] 仅供测试注入云端恢复的 SyncApi；null 时用真实网络客户端。
  /// 只用于「从云端恢复（换机）」，不影响普通上传/云同步路径。
  final SyncApi? restoreSyncApi;

  /// 仅供测试注入备份服务；null 时使用真实 [BackupService]。
  final BackupService? backupService;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final BackupService _backup =
      widget.backupService ?? BackupService(context.read<LocalIdentity>().uuid);
  late PushService _push;
  bool _pushReady = false;
  bool _busy = false;
  String? _message;
  Map<String, Object?>? _dbProbe;

  /// T3：本地 Skill 缓存计数（清理后重建以刷新）
  Future<int> _skillCountF = LocalSkillStore.count();

  /// V13-15：解析待核对队列的待核对条数（进入页面返回后刷新）
  Future<int> _reviewPendingF = ParseReviewQueueRepository().countPending();
  // V13-16：已处理 PDF 清单条数（删原件后仍可查处理痕迹）。
  Future<int> _processedCountF = ProcessedPdfRepository().count();

  /// T4：注射提醒提前量配置（默认 {3} 兼容旧行为）
  Set<int> _injLeads = ReminderPrefs.defaultInjectionLeads;

  /// T6：用药/复查提醒配置
  bool _medReminders = false;
  int _medHour = 9;
  List<Map<String, dynamic>> _followups = [];

  @override
  void initState() {
    super.initState();
    _push = PushService(
      identity: context.read<LocalIdentity>(),
      config: ApiConfig.dev(),
    );
    _pushReady = true;
    // T4：读取注射提醒提前量配置（默认 {3}）
    ReminderPrefs.loadInjectionLeads().then((v) {
      if (mounted) setState(() => _injLeads = v);
    });
    // T6：读取用药/复查提醒配置
    ReminderPrefs.loadMedicationEnabled().then((v) {
      if (mounted) setState(() => _medReminders = v);
    });
    ReminderPrefs.loadMedicationHour().then((v) {
      if (mounted) setState(() => _medHour = v);
    });
    ReminderPrefs.loadFollowups().then((v) {
      if (mounted) setState(() => _followups = v);
    });
    // 异步升级到 FCM 真令牌；失败则保持 local 占位
    createPushService(identity: context.read<LocalIdentity>()).then((p) {
      if (!mounted) {
        p.dispose();
        return;
      }
      _push.removeListener(_onPushChanged);
      _push.dispose();
      setState(() {
        _push = p;
      });
      _push.addListener(_onPushChanged);
      _push.load();
    }).catchError((_) {});
    _loadDbProbe();
    _push.addListener(_onPushChanged);
    _push.load();
  }

  @override
  void dispose() {
    if (_pushReady) {
      _push.removeListener(_onPushChanged);
      _push.dispose();
    }
    super.dispose();
  }

  void _onPushChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _editInjectionLeads() async {
    final temp = Set<int>.from(_injLeads);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(_t('settings.injectionLeadTitle')),
          content: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final d
                  in ReminderPrefs.allowedInjectionLeads.toList()..sort())
                FilterChip(
                  label: Text(
                    d == 0
                        ? _t('settings.leadSameDay')
                        : _tf('settings.leadDaysBefore', args: {'n': '$d'}),
                  ),
                  selected: temp.contains(d),
                  onSelected: (sel) => setLocal(() {
                    if (sel) {
                      temp.add(d);
                    } else if (temp.length > 1) {
                      temp.remove(d); // 至少保留一个提前量
                    }
                  }),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(_t('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(_t('save')),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await ReminderPrefs.saveInjectionLeads(temp);
    // T6：统一调度入口重排（注射/用药/复查）
    final saved = await ReminderPrefs.loadInjectionLeads();
    await ReminderScheduler.syncAll();
    if (!mounted) return;
    setState(() {
      _injLeads = saved;
      _message = _tf('settings.msgInjectionRescheduled',
          args: {'a': formatInjectionLeads(saved)});
    });
  }

  Future<void> _toggleMedicationReminders(bool v) async {
    await ReminderPrefs.saveMedicationEnabled(v);
    await ReminderScheduler.syncAll();
    if (!mounted) return;
    setState(() {
      _medReminders = v;
      _message = v
          ? _tf('settings.msgMedicationOn', args: {'h': '$_medHour'})
          : _t('settings.msgMedicationOff');
    });
  }

  Future<void> _pickMedicationHour() async {
    var temp = _medHour;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(_t('settings.medicationTime')),
          content: Slider(
            value: temp.toDouble(),
            min: 0,
            max: 23,
            divisions: 23,
            label: '$temp:00',
            onChanged: (v) => setLocal(() => temp = v.round()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(_t('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(_t('save')),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await ReminderPrefs.saveMedicationHour(temp);
    await ReminderScheduler.syncAll();
    if (!mounted) return;
    setState(() {
      _medHour = temp;
      _message = _tf('settings.msgMedicationTimeChanged', args: {'t': '$temp'});
    });
  }

  /// R14-09：进入复查提醒页（项目列表 + 倒计时），返回后刷新本地配置。
  Future<void> _openFollowups() async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const FollowupPage()));
    if (!mounted) return;
    final rows = await ReminderPrefs.loadFollowups();
    if (!mounted) return;
    setState(() => _followups = rows);
  }

  Future<void> _addFollowup() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now().add(const Duration(days: 7)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    final date = picked.toIso8601String().substring(0, 10);
    final next = [
      ..._followups,
      {
        'id': 'fup-${DateTime.now().microsecondsSinceEpoch}',
        'date': date,
        'hour': 9
      },
    ];
    await ReminderPrefs.saveFollowups(next);
    await ReminderScheduler.syncAll();
    if (!mounted) return;
    setState(() {
      _followups = next;
      _message = _tf('settings.msgFollowupAdded', args: {'d': date});
    });
  }

  Future<void> _removeFollowup(String id) async {
    final next = _followups.where((e) => '${e['id']}' != id).toList();
    await ReminderPrefs.saveFollowups(next);
    await ReminderScheduler.syncAll();
    if (!mounted) return;
    setState(() => _followups = next);
  }

  Future<void> _clearSkillCache() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t('settings.clearCacheTitle')),
        content: Text(_t('settings.clearCacheBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_t('settings.clearAction')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await LocalSkillStore.clearAll();
    if (!mounted) return;
    setState(() {
      _skillCountF = LocalSkillStore.count();
      _message = _t('settings.msgCacheCleared');
    });
  }

  Future<void> _loadDbProbe() async {
    try {
      final probe = await LocalDb.instance.probe();
      if (mounted) setState(() => _dbProbe = probe);
    } catch (e) {
      if (mounted) setState(() => _dbProbe = {'error': e.toString()});
    }
  }

  Future<void> _setPassphraseAndSync() async {
    final ctrl = TextEditingController();
    final identity = context.read<LocalIdentity>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t('settings.setPassphrase')),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: InputDecoration(
            labelText: _t('settings.passphraseHint'),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(_t('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(_t('settings.ok'))),
        ],
      ),
    );
    if (ok != true || ctrl.text.trim().isEmpty) return;
    await _backup.savePassphrase(ctrl.text.trim());
    await identity.setSyncOptIn(true);
    if (mounted) setState(() => _message = _t('settings.msgBackupEnabled'));
  }

  Future<void> _pushCipher() async {
    final identity = context.read<LocalIdentity>();
    if (!identity.syncOptIn) {
      setState(() => _message = _t('settings.msgNeedSyncFirst'));
      return;
    }
    final pass = await _backup.loadPassphrase();
    if (pass == null) {
      setState(() => _message = _t('settings.msgMissingPassphrase'));
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final snap = await _backup.encryptSnapshot(pass);
      final session = await SyncApi(ApiConfig.dev()).syncSession(identity.uuid);
      await SyncApi(ApiConfig.dev()).putCipher(
        token: session['accessToken'] as String,
        appUserId: identity.uuid,
        dataType: 'full',
        cipher: snap['cipher']!,
        nonce: snap['nonce']!,
        mac: snap['mac']!,
        salt: snap['salt'],
        clientUpdatedAt: DateTime.now().toIso8601String(),
        version: DateTime.now().millisecondsSinceEpoch,
      );
      setState(() => _message = _t('settings.msgSnapshotUploaded'));
    } catch (e) {
      setState(() => _message =
          _tf('settings.msgUploadFailed', args: {'e': ibdErrorMessage(e)}));
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _restoreFromCloud() async {
    final identity = context.read<LocalIdentity>();
    final pass = await _backup.loadPassphrase();
    if (pass == null) {
      setState(() => _message = _t('settings.msgNeedPassphrase'));
      return;
    }
    if (!mounted) return;
    // H2：换机后本机 UUID 已变，必须能指定原设备标识才能找回旧快照。
    final idCtrl = TextEditingController(text: identity.uuid);
    final sourceId = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t('settings.restoreFromCloud')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _t('settings.restoreDeviceIdHint'),
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: idCtrl,
              decoration:
                  InputDecoration(labelText: _t('settings.deviceIdLabel')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, idCtrl.text.trim()),
            child: Text(_t('settings.querySnapshot')),
          ),
        ],
      ),
    );
    if (sourceId == null || sourceId.isEmpty || !mounted) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      // [pop-restore] 仅恢复路径：先正常 PoP；服务端明确返回 PoP 异钥 409 时
      // 由 SyncApi.listCipherForRestore 重试一次旧协议并读取快照。其他失败不降级。
      final api = widget.restoreSyncApi ?? SyncApi(ApiConfig.dev());
      final list = await api.listCipherForRestore(appUserId: sourceId);
      if (list.isEmpty) {
        setState(() => _message = _t('settings.msgNoSnapshot'));
        return;
      }
      final snap = Map<String, dynamic>.from(
        list.firstWhere(
          (e) => (e as Map)['dataType'] == 'full',
          orElse: () => list.first,
        ) as Map,
      );
      final at =
          '${snap['clientUpdatedAt'] ?? snap['updatedAt'] ?? _t('settings.unknownTime')}';
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(_t('settings.confirmRestore')),
          content: Text(
            _tf('settings.restoreConfirmBody', args: {'t': at}),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(_t('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(_t('settings.restoreAction')),
            ),
          ],
        ),
      );
      if (ok != true) return;
      final n = await _backup.restoreFromCloud(
        passphrase: pass,
        cipher: snap['cipher'] as String,
        nonce: snap['nonce'] as String,
        mac: (snap['mac'] as String?) ?? '',
        salt: snap['kdfSalt'] as String?,
        sourceAppUserId: sourceId,
      );
      setState(() => _message = _tf('settings.msgRestored', args: {'n': '$n'}));
    } catch (e) {
      setState(() => _message =
          _tf('settings.msgRestoreFailed', args: {'e': ibdErrorMessage(e)}));
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      final path = await _backup.exportToFile();
      await Share.shareXFiles([XFile(path)], text: _t('settings.shareText'));
      setState(() => _message = _tf('settings.msgExported', args: {'p': path}));
    } catch (e) {
      setState(() => _message =
          _tf('settings.msgExportFailed', args: {'e': ibdErrorMessage(e)}));
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    final bytes = result?.files.singleOrNull?.bytes;
    if (bytes == null) return;
    setState(() => _busy = true);
    try {
      await _backup.importFromJsonString(utf8.decode(bytes));
      setState(() => _message = _t('settings.msgImportDone'));
    } catch (e) {
      setState(() => _message =
          _tf('settings.msgImportFailed', args: {'e': ibdErrorMessage(e)}));
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _toggleSystemPush(bool v) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    final ok = v ? await _push.enable() : await _push.disable();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) {
        _message = _push.lastError ?? _t('settings.operationFailed');
      } else if (_push.lastError != null) {
        _message = _push.lastError;
      } else {
        _message = v ? _t('settings.msgPushOn') : _t('settings.msgPushOff');
      }
    });
  }

  Future<void> _unregisterPushToken() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t('settings.revokePushTitle')),
        content: Text(_t('settings.revokePushBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_t('settings.revokeAction')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final done = await _push.disable();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!done) {
        _message = _push.lastError ?? _t('settings.msgRevokeFailed');
      } else if (_push.lastError != null) {
        _message = _push.lastError;
      } else {
        _message = _t('settings.msgTokenRevoked');
      }
    });
  }

  Future<void> _testSystemPush() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final msg = await _push.testRemotePing();
      setState(() => _message = msg);
    } catch (e) {
      setState(() => _message =
          _tf('settings.msgTestFailed', args: {'e': ibdErrorMessage(e)}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _wipeCloud() async {
    final identity = context.read<LocalIdentity>();
    final pass = await _backup.loadPassphrase();
    if (pass == null) {
      setState(() => _message = _t('settings.msgNeedPassphraseProof'));
      return;
    }
    setState(() => _busy = true);
    try {
      final session = await SyncApi(ApiConfig.dev()).syncSession(identity.uuid);
      await SyncApi(ApiConfig.dev()).wipe(
        token: session['accessToken'] as String,
        appUserId: identity.uuid,
      );
      await identity.setSyncOptIn(false);
      setState(() => _message = _t('settings.msgCloudCopyDeleted'));
    } catch (e) {
      setState(() => _message =
          _tf('settings.msgDeleteFailed', args: {'e': ibdErrorMessage(e)}));
    } finally {
      setState(() => _busy = false);
    }
  }

  /// P1-6：事件回调里的文案查表。
  ///
  /// build 内已有一份基于 watch 的局部 t()，回调拿不到它；这里统一走顶层
  /// settingsText()，语义与局部 t() 一致（无 AppLocale 时回落中文）。
  String _t(String key) => settingsText(context, key);

  /// 带插值的查表：把文案里的 {name} 换成实参。
  String _tf(String key, {Map<String, String> args = const {}}) {
    var text = settingsText(context, key);
    args.forEach((k, v) {
      text = text.replaceAll('{$k}', v);
    });
    return text;
  }

  @override
  Widget build(BuildContext context) {
    final identity = context.watch<LocalIdentity>();
    // R14-17：可空查找——既有测试可能不提供 AppLocale / AccessibilityPrefs。
    final locale = context.watch<AppLocale?>();
    final simple = context.watch<AccessibilityPrefs?>()?.simpleMode ?? false;
    String t(String key) => locale?.t(key) ?? AppLocale.zh(key);
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: Text(widget.embedded ? t('meTitle') : t('privacyBackup')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          if (widget.embedded)
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0D9488), Color(0xFF14B8A6)],
                ),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Row(
                children: [
                  const CircleAvatar(
                    radius: 28,
                    backgroundColor: Colors.white24,
                    child: Icon(Icons.person_rounded,
                        color: Colors.white, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t('settings.localIdentity'),
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 13),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          identity.uuid.substring(0, 8),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                        Text(
                          identity.syncOptIn
                              ? t('settings.backupOn')
                              : t('settings.backupLocalOnly'),
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          // R14-17 简洁模式：解析工具是低频能力，整组隐藏（含组内间距）。
          if (!simple) ...[
            Card(
              child: ListTile(
                leading: const Icon(Icons.psychology_alt_rounded),
                title: Text(t('settings.aiParseGroup')),
                subtitle: Text(
                  t('settings.aiParseDesc'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FutureBuilder<int>(
                      future: _skillCountF,
                      builder: (c, snap) => Text(
                        'Skill ${snap.data ?? 0}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    IconButton(
                      tooltip: t('settings.clearCacheTooltip'),
                      icon: const Icon(Icons.delete_sweep_outlined, size: 20),
                      onPressed: _clearSkillCache,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            // V13-15：解析失败/未解析出指标的入口，人工补齐后移出待核对。
            Card(
              child: ListTile(
                leading: const Icon(Icons.fact_check_outlined),
                title: Text(t('settings.parseQueueTitle')),
                subtitle: FutureBuilder<int>(
                  future: _reviewPendingF,
                  builder: (c, snap) => Text(
                    t('settings.parseQueueDesc')
                        .replaceAll('{n}', '${snap.data ?? 0}'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const ParseReviewPage(),
                    ),
                  );
                  if (!mounted) return;
                  setState(() {
                    _reviewPendingF =
                        ParseReviewQueueRepository().countPending();
                  });
                },
              ),
            ),
            const SizedBox(height: 8),
            // V13-16：已处理 PDF 清单——删原件不删痕迹，可查「处理过没有」。
            Card(
              child: ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: Text(t('settings.processedPdfTitle')),
                subtitle: FutureBuilder<int>(
                  future: _processedCountF,
                  builder: (c, snap) => Text(
                    t('settings.processedPdfDesc')
                        .replaceAll('{n}', '${snap.data ?? 0}'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const ProcessedPdfPage(),
                    ),
                  );
                  if (!mounted) return;
                  setState(() {
                    _processedCountF = ProcessedPdfRepository().count();
                  });
                },
              ),
            ),
            const SizedBox(height: 8),
            // V13-41：数据体检——11 项完整性自检（三态 + 修复入口，只读不改数据）。
            Card(
              child: ListTile(
                leading: const Icon(Icons.health_and_safety_outlined),
                title: Text(t('settings.dataCheckupTitle')),
                subtitle: Text(
                  t('settings.dataCheckupDesc'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const DataCheckPage()),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Card(
            child: ListTile(
              leading: const Icon(Icons.notifications_active_rounded),
              title: Text(t('settings.injectionGroup')),
              subtitle: Text(
                t('settings.injectionGroupDesc')
                    .replaceAll('{a}', formatInjectionLeads(_injLeads)),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.tune),
              onTap: _editInjectionLeads,
            ),
          ),
          // T6 用药提醒 + R14-10：按每条在用药物的给药频次生成（默认关；通用文案不含药名）
          Card(
            child: SwitchListTile(
              secondary: const Icon(Icons.medication_liquid_outlined),
              title: Text(t('settings.medicationGroup')),
              subtitle: Text(
                t('settings.medicationGroupDesc')
                    .replaceAll('{h}', '$_medHour'),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              value: _medReminders,
              onChanged: _toggleMedicationReminders,
            ),
          ),
          ListTile(
            dense: true,
            title: Text(t('settings.medicationTime')),
            trailing: Text('$_medHour:00'),
            onTap: _pickMedicationHour,
          ),
          // T6：复查/自定义提醒（一次性；不给医疗建议）
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.event_repeat_outlined),
                  title: Text(t('settings.followupGroup')),
                  subtitle: Text(t('settings.followupGroupDesc')),
                  trailing: TextButton(
                    onPressed: _addFollowup,
                    child: Text(t('add')),
                  ),
                  onTap: _openFollowups,
                ),
                if (_followups.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text(
                      t('settings.followupEmpty'),
                      style: TextStyle(
                          fontSize: 12, color: context.ibd.textSecondary),
                    ),
                  ),
                for (final e in _followups)
                  ListTile(
                    dense: true,
                    title: Text(
                      '${e['date']} '
                      '${ReminderPrefs.normalizeHour(e['hour'] is num ? (e['hour'] as num).toInt() : null)}:00',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, size: 20),
                      onPressed: () => _removeFollowup('${e['id']}'),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // R14-17 简洁模式：诊断分组属排查工具，隐藏。
          if (!simple) ...[
            IbdSectionHeader(
              t('settings.diagnosticsGroup'),
              padding: const EdgeInsets.only(top: 4, bottom: 10),
            ),
            Consumer<DiagnosticsPrefs>(
              builder: (context, diag, _) => SwitchListTile(
                title: Text(t('settings.anonymousDiagnostics')),
                subtitle: Text(
                  t('settings.diagnosticsDesc'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                value: diag.enabled,
                onChanged: (v) => diag.setEnabled(v),
              ),
            ),
          ],
          IbdSectionHeader(
            t('language'),
            padding: const EdgeInsets.only(top: 4, bottom: 10),
          ),
          Consumer<AppLocale>(
            // R14-17：三选一，groupValue 用 code（'zh' / 'en' / 'system'），
            // 不再取 Locale.languageCode（跟随系统时 locale 为 null）。
            builder: (context, loc, _) => RadioGroup<String>(
              groupValue: loc.code,
              onChanged: (v) => loc.setLocale(AppLocale.normalize(v ?? 'zh')),
              child: Column(
                children: [
                  RadioListTile<String>(
                    title: Text(t('languageZh')),
                    value: 'zh',
                  ),
                  RadioListTile<String>(
                    title: Text(t('languageEn')),
                    value: 'en',
                  ),
                  RadioListTile<String>(
                    // 跟随系统：MaterialApp.locale 传 null，由平台区域决定。
                    title: Text(t('languageSystem')),
                    value: AppLocale.kSystem,
                  ),
                ],
              ),
            ),
          ),
          IbdSectionHeader(
            t('accessibility'),
            padding: const EdgeInsets.only(top: 4, bottom: 6),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              t('simpleModeDesc'),
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Consumer<AccessibilityPrefs>(
            builder: (context, a11y, _) => Column(
              children: [
                SwitchListTile(
                  title: Text(t('largeFont')),
                  subtitle: Text(
                    t('largeFontDesc'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: a11y.largeFont,
                  onChanged: (v) => a11y.setLargeFont(v),
                ),
                SwitchListTile(
                  // R14-17：开关旁写明影响范围，避免被当成纯视觉精简。
                  title: Text(t('simpleMode')),
                  subtitle: Text(
                    t('simpleModeNote'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: a11y.simpleMode,
                  onChanged: (v) => a11y.setSimpleMode(v),
                ),
              ],
            ),
          ),
          // R14-17 简洁模式：远程推送是可选能力，整组隐藏。
          if (!simple) ...[
            IbdSectionHeader(
              t('settings.pushGroup'),
              padding: const EdgeInsets.only(top: 4, bottom: 10),
            ),
            const SizedBox(height: 4),
            Text(
              t('settings.pushGroupDesc'),
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              title: Text(t('settings.enablePush')),
              subtitle: Text(
                _push.optIn
                    ? t('settings.pushOnStatus')
                        .replaceAll('{t}', _push.registeredTokenPrefix ?? '—')
                    : t('settings.pushOffStatus'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              value: _push.optIn,
              onChanged: _busy || _push.busy ? null : _toggleSystemPush,
            ),
            // P1-6：英文文案比中文长，两个 TextButton 横排会溢出 350 宽
            // （RenderFlex overflow），改用 Wrap 允许换行。
            Wrap(
              spacing: 4,
              children: [
                TextButton(
                  onPressed: _busy || _push.busy || !_push.optIn
                      ? null
                      : _unregisterPushToken,
                  child: Text(
                    t('settings.revokeToken'),
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
                TextButton(
                  onPressed: _busy || _push.busy || !_push.optIn
                      ? null
                      : _testSystemPush,
                  child: Text(t('settings.testPush')),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          // R14-17 简洁模式：本机标识 / SQLCipher 探针属排查信息，隐藏。
          if (!simple) ...[
            IbdSectionHeader(
              t('settings.appIdentity'),
              padding: const EdgeInsets.only(top: 4, bottom: 10),
            ),
            SelectableText(identity.uuid),
            const SizedBox(height: 12),
            if (_dbProbe != null)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.lock),
                  title: Text(t('settings.sqlCipherTitle')),
                  subtitle: Text(
                    _dbProbe!['error'] != null
                        ? '${_dbProbe!['error']}'
                        : t('settings.sqlCipherSummary')
                            .replaceAll('{p}', '${_dbProbe!['cipherProvider']}')
                            .replaceAll(
                                '{k}',
                                _dbProbe!['hasKey'] == true
                                    ? t('settings.sqlCipherKeyGenerated')
                                    : t('settings.sqlCipherKeyMissing'))
                            .replaceAll('{s}', '${_dbProbe!['sizeBytes']}'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.refresh),
                    onPressed: _loadDbProbe,
                  ),
                ),
              ),
          ],
          const SizedBox(height: 16),
          // U6：区块标题统一走 IbdSectionHeader；标题沿用「密文备份 / 恢复」，
          // 因为下方说明明确写了「不是实时多端同步」，叫「云同步」会误导用户。
          IbdSectionHeader(
            t('settings.backupGroup'),
            padding: const EdgeInsets.only(top: 4, bottom: 10),
          ),
          const SizedBox(height: 4),
          Text(
            t('settings.backupGroupDesc'),
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            title: Text(t('settings.enableEncryptedBackup')),
            subtitle: Text(
              t('settings.encryptedBackupDesc'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            value: identity.syncOptIn,
            onChanged: (v) async {
              if (v) {
                await _setPassphraseAndSync();
              } else {
                await identity.setSyncOptIn(false);
                setState(() {});
              }
            },
          ),
          _PhoneLinkCard(
            onOpen: () async {
              await Navigator.of(context).push<bool>(
                MaterialPageRoute(builder: (_) => const LoginPage()),
              );
              if (mounted) setState(() {});
            },
          ),
          FilledButton(
            onPressed: _busy ? null : _pushCipher,
            child: Text(
              _busy ? t('settings.processing') : t('settings.uploadSnapshot'),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.tonal(
            onPressed: _busy ? null : _restoreFromCloud,
            child: Text(t('settings.restoreFromCloud')),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _busy ? null : _export,
            child: Text(t('settings.exportPlainJson')),
          ),
          const SizedBox(height: 4),
          Text(
            t('settings.exportPlainHint'),
            style: TextStyle(
              color: Theme.of(context).colorScheme.error,
              fontSize: 12,
              height: 1.5,
            ),
          ),
          OutlinedButton(
            onPressed: _busy ? null : _import,
            child: Text(t('settings.importJson')),
          ),
          TextButton(
            onPressed: _busy ? null : _wipeCloud,
            child: Text(
              t('settings.deleteCloudCopy'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_message!),
            ),
        ],
      ),
    );
  }
}

/// 可选「关联手机号」：非登录墙；强调本地存储与可注销。
class _PhoneLinkCard extends StatelessWidget {
  const _PhoneLinkCard({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthSession>();
    final linked = auth.isLoggedIn;
    final phone = auth.tokens?.phone;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: ListTile(
        leading: Icon(
          linked ? Icons.phone_iphone_rounded : Icons.phone_android_outlined,
        ),
        title: Text(linked
            ? settingsText(context, 'settings.phoneLinked')
            : settingsText(context, 'settings.linkPhone')),
        subtitle: Text(
          linked
              ? settingsTextF(context, 'settings.phoneLinkedDesc', {
                  'p': phone != null && phone.isNotEmpty
                      ? maskPhone(phone)
                      : settingsText(context, 'settings.phoneLinkedFallback'),
                })
              : settingsText(context, 'settings.linkPhoneDesc'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: linked
            ? TextButton(
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(
                          settingsText(context, 'settings.revokeLinkTitle')),
                      content: Text(
                        settingsText(context, 'settings.revokeLinkBody'),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: Text(settingsText(context, 'cancel')),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(settingsText(
                              context, 'settings.revokeLinkAction')),
                        ),
                      ],
                    ),
                  );
                  if (ok != true || !context.mounted) return;
                  await context.read<AuthSession>().logout();
                },
                child: Text(settingsText(context, 'settings.revokeAction'),
                    style: TextStyle(color: scheme.error)),
              )
            : const Icon(Icons.chevron_right_rounded),
        onTap: linked ? null : onOpen,
      ),
    );
  }

  static String maskPhone(String phone) {
    if (phone.length < 7) return phone;
    return '${phone.substring(0, 3)}****${phone.substring(phone.length - 4)}';
  }
}

/// P1-6：设置页文案查表（State 与 _PhoneLinkCard 共用）。
///
/// 没有 AppLocale（既有测试 / 预览 / 纯函数场景）时回落中文，
/// 与 build 内基于 watch 的局部 t() 同语义。
String settingsText(BuildContext context, String key) =>
    context.read<AppLocale?>()?.t(key) ?? AppLocale.zh(key);

/// 带插值的查表：把文案里的 {name} 换成实参。
String settingsTextF(
  BuildContext context,
  String key,
  Map<String, String> args,
) {
  var text = settingsText(context, key);
  args.forEach((k, v) {
    text = text.replaceAll('{$k}', v);
  });
  return text;
}
