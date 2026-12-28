import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api/api_config.dart';
import '../../core/api/ibd_api_client.dart';
import '../../core/api/sync_api.dart';
import '../../core/auth/auth_session.dart';
import '../../core/db/repositories.dart';
import '../../core/identity/local_identity.dart';
import '../../core/exam/activity_score.dart';
import '../../core/exam/exam_parse.dart';
import '../../core/exam/exam_parse_apply.dart';
import '../../core/exam/exam_sync.dart';
import '../../core/exam/exam_type.dart';
import '../../core/lab/lab_record_key.dart';
import '../../core/lab/lab_value.dart';
import '../../core/records/encounter_facts.dart';
import '../../core/records/record_repositories.dart';
import '../../core/ui/disclaimer.dart';
import '../../core/ui/record_actions.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';

/// D3：检查影像 / 手术本地录入
class ExamPage extends StatefulWidget {
  const ExamPage({super.key, this.repo, this.surgeryRepo});

  /// 测试可注入仓库；生产默认走本机 LocalDb。
  final ExamRepository? repo;

  /// R14-05：手术仓储同样可注入，便于 widget 测试。
  final SurgeryRepository? surgeryRepo;

  @override
  State<ExamPage> createState() => _ExamPageState();
}

class _ExamPageState extends State<ExamPage> {
  late final _exams = widget.repo ?? ExamRepository();
  late final _surgeries = widget.surgeryRepo ?? SurgeryRepository();
  List<Map<String, dynamic>> _examList = [];
  List<Map<String, dynamic>> _surgList = [];
  bool _syncingExams = false;
  bool _parsingExam = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final e = await _exams.listAll();
    final s = await _surgeries.listAll();
    if (!mounted) return;
    setState(() {
      _examList = e;
      _surgList = s;
    });
  }

  Future<void> _addExam() async {
    final date = TextEditingController(
        text: DateTime.now().toIso8601String().substring(0, 10));
    // V13-14：类型只允许六值（PRD §2.1.4）；报告原名称仍可写在「所见」里。
    var examType = ExamType.colonoscopy;
    final part = TextEditingController();
    final findings = TextEditingController();
    // R14-04：诊断结论 / 与前次对比（PRD §2.1.4 :314）。列早已有，此前无录入入口；
    // 这里补上入口，留空存 NULL，不写空串。
    final diagnosis = TextEditingController();
    final comparison = TextEditingController();
    // V13-18：报告索引（对象键/相对路径）。只存索引，原件按「用完即删」策略删除。
    final reportPath = TextEditingController();
    final scoreValue = TextEditingController();
    final scoreRaw = TextEditingController();
    // V13-12：评分类型枚举 + 数值 + 原文三拆。'' = 不填评分。
    var scoreTypeCode = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final selected = scoreTypeCode.isEmpty
              ? null
              : examScoreTypeFromCode(scoreTypeCode);
          final preview = ActivityScore.fromInput(
            scoreRaw.text,
            type: selected,
          );
          return AlertDialog(
            title: const Text('新增检查'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: date,
                      decoration: const InputDecoration(labelText: '日期')),
                  DropdownButtonFormField<ExamType>(
                    initialValue: examType,
                    decoration: const InputDecoration(
                      labelText: '类型',
                      helperText: '六值枚举，只做统计与筛选；报告原名称请写在「所见」',
                    ),
                    items: [
                      for (final t in kExamTypes)
                        DropdownMenuItem(value: t, child: Text(t.label)),
                    ],
                    onChanged: (v) =>
                        setDialogState(() => examType = v ?? ExamType.other),
                  ),
                  TextField(
                      controller: part,
                      decoration: const InputDecoration(labelText: '部位')),
                  TextField(
                      controller: findings,
                      decoration: const InputDecoration(labelText: '所见')),
                  TextField(
                    controller: diagnosis,
                    decoration: const InputDecoration(
                      labelText: '诊断结论（可选）',
                      helperText: '报告上的结论原样抄录；不代填、不改写',
                    ),
                  ),
                  TextField(
                    controller: comparison,
                    decoration: const InputDecoration(
                      labelText: '与前次对比（可选）',
                      helperText: '如「较上次好转 / 新见溃疡」，按报告原文',
                    ),
                  ),
                  TextField(
                    controller: reportPath,
                    decoration: const InputDecoration(
                      labelText: '报告索引（可选）',
                      helperText: '存云端对象键或本地相对路径；原件可删，索引保留',
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: scoreTypeCode,
                    decoration: const InputDecoration(
                      labelText: '评分类型',
                      helperText: 'SES-CD 总分 0–56；其他评分只记原文',
                    ),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('不填评分')),
                      for (final t in ExamScoreType.values)
                        DropdownMenuItem(value: t.code, child: Text(t.label)),
                    ],
                    onChanged: (v) =>
                        setDialogState(() => scoreTypeCode = v ?? ''),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: scoreValue,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: '评分值（可选）',
                      helperText: 'SES-CD 填 0–56 的总分',
                    ),
                    onChanged: (_) => setDialogState(() {}),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: scoreRaw,
                    decoration: const InputDecoration(
                      labelText: '评分原文（可选）',
                      helperText: '报告原文原样保留，如 SES-CD 12 / 阴性',
                    ),
                    onChanged: (_) => setDialogState(() {}),
                  ),
                  if (scoreTypeCode.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        preview == null
                            ? '尚未填写评分值或原文'
                            : '记录为：${preview.display}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: preview?.outOfRange == true
                              ? context.ibd.warning
                              : context.ibd.textSecondary,
                        ),
                      ),
                    ),
                    if (preview?.outOfRange == true)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '超出 SES-CD 0–56 量程：仍按原文保存，并标「超出量程」',
                          style: TextStyle(
                            fontSize: 12,
                            color: context.ibd.warning,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('取消')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('保存')),
            ],
          );
        },
      ),
    );
    if (ok != true) return;
    final selectedType =
        scoreTypeCode.isEmpty ? null : examScoreTypeFromCode(scoreTypeCode);
    final raw = scoreRaw.text.trim();
    final valueText = scoreValue.text.trim();
    final numeric = double.tryParse(valueText);
    // 原文优先：用户没写原文时，用「类型 + 值」拼一条可回溯的原文。
    final effectiveRaw = raw.isNotEmpty
        ? raw
        : (valueText.isEmpty || selectedType == null
            ? null
            : '${selectedType.code} $valueText');
    final score = ActivityScore.fromInput(
      effectiveRaw,
      type: selectedType,
    );
    // V13-17：记录级去重（检查＝日期+六值类型）。命中已有记录时不新增行、
    // 不覆盖旧行，只提示用户。
    final saved = await _exams.insertWithDedupe(
      date: date.text.trim(),
      type: examType.label,
      typeCode: examType.code,
      bodyPart: part.text.trim(),
      findings: findings.text.trim(),
      diagnosis: diagnosis.text.trim(),
      comparison: comparison.text.trim(),
      // 兼容旧版本读取：旧 score 列写「类型 + 值/原文」。
      score: effectiveRaw,
      scoreType: selectedType?.code,
      scoreValue: numeric ?? score?.value,
      scoreRaw: effectiveRaw,
      reportPath: reportPath.text,
    );
    if (saved.duplicate) {
      await _showDuplicateDialog(examDuplicateMessage(saved));
      return;
    }
    await _load();
  }

  /// V13-27：检查报告文本解析（PRD §2.1.5）。
  ///
  /// 边界先说清楚：App 只解析**文本型**报告（`.txt` / `.md`）。PDF 里的
  /// 图片型报告需要 OCR，本机没有这项能力，不静默猜；请先导出文字版，
  /// 或手工录入并把原件留作报告索引（V13-18 的 report_path）。
  ///
  /// 一次解析可能得到多条记录：同一报告单多项目合并 1 条（备注列项目），
  /// 不同日期/部位分条。缺日期或缺关键结论的记录进待核对队列，不静默写入。
  Future<void> _parseExamReport() async {
    if (_parsingExam) return;
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['txt', 'md', 'csv', 'text'],
      withData: true,
    );
    final file =
        picked == null || picked.files.isEmpty ? null : picked.files.first;
    if (file == null) return;

    String? content;
    try {
      final bytes = file.bytes;
      content = bytes != null
          ? utf8.decode(bytes, allowMalformed: true)
          : (file.path == null ? null : await File(file.path!).readAsString());
    } catch (e) {
      if (mounted) _snack('读取文件失败：${ibdErrorMessage(e)}');
      return;
    }
    if (content == null || content.trim().isEmpty) {
      if (mounted) {
        _snack('这份文件没有可解析的文字内容。图片型 PDF 需要 OCR，App 暂不支持，'
            '请先导出文字版，或手工录入并把原件留作报告索引。');
      }
      return;
    }

    setState(() => _parsingExam = true);
    // 判定 → 入队 / 写入 / 记账都在 exam_parse_apply.dart，页面只读结果拼提示。
    final report = await applyExamParseResults(
      fileName: file.name,
      content: content,
      results: splitExamReports(content, fileName: file.name),
    );
    await _load();
    if (!mounted) return;
    setState(() => _parsingExam = false);
    _snack(report.message);
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 6)),
    );
  }

  /// V13-18：把尚未推送的检查记录推到服务端。
  ///
  /// 断网时不丢数据：本机行先落库（server_id 为空），联网后再点一次即可；
  /// 服务端按 (patientId, clientRecordKey) 幂等，重复推送不会新增第二条。
  Future<void> _syncExams() async {
    if (_syncingExams) return;
    setState(() => _syncingExams = true);
    String message;
    try {
      final identity = context.read<LocalIdentity>();
      final config = ApiConfig.dev();
      final sessionJson = await SyncApi(config).parseSession(identity.uuid);
      final token = sessionJson['accessToken'] as String;
      final session = AuthSession.parseSession(token, identity.uuid);
      final api = IbdApiClient(config, session);
      try {
        final report = await ExamSyncService(
          gateway: IbdApiExamGateway(api),
          repo: _exams,
        ).pushPending();
        message = report.ok
            ? '同步完成：${report.summary}'
            : '同步未全部完成：${report.summary}。失败记录会保留在本机，联网后可再试。';
      } finally {
        api.dispose();
      }
    } catch (e) {
      message = '同步失败（数据仍在本机）：${ibdErrorMessage(e)}';
    }
    if (!mounted) return;
    setState(() => _syncingExams = false);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 5)),
    );
  }

  /// 报告索引：复制到剪贴板（原件可能已按「用完即删」删除，索引仍可用）。
  Future<void> _copyReportPath(String path) async {
    await Clipboard.setData(ClipboardData(text: path));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已复制报告索引。原件可能已按「用完即删」删除，索引仍可凭此找回。'),
      ),
    );
  }

  /// V13-17：同一日期同一类型已存在时提示，不新增行、不覆盖旧行。
  Future<void> _showDuplicateDialog(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('这次检查已经录过了'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Future<void> _addSurgery() => _surgeryDialog();

  /// R14-05：编辑已有手术记录（术中所见 / 吻合方式等都可改）。
  Future<void> _editSurgery(Map<String, dynamic> row) =>
      _surgeryDialog(existing: row);

  /// 新增 / 编辑共用同一个弹窗；[existing] 为空表示新增。
  Future<void> _surgeryDialog({Map<String, dynamic>? existing}) async {
    String text(Object? v) => (v ?? '').toString();
    final date = TextEditingController(
        text: existing == null
            ? DateTime.now().toIso8601String().substring(0, 10)
            : text(existing['date']));
    final type = TextEditingController(
        text: existing == null ? '切除' : text(existing['type']));
    final part = TextEditingController(
        text: existing == null ? '小肠' : text(existing['body_part']));
    final procedure = TextEditingController(text: text(existing?['procedure']));
    final findings = TextEditingController(text: text(existing?['findings']));
    final anastomosis =
        TextEditingController(text: text(existing?['anastomosis']));
    final surgeon = TextEditingController(text: text(existing?['surgeon']));
    final length = TextEditingController(
        text: existing?['resected_length_cm'] == null
            ? ''
            : text(existing!['resected_length_cm']));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? '新增手术' : '编辑手术'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: date,
                  decoration: const InputDecoration(labelText: '日期')),
              TextField(
                  controller: type,
                  decoration: const InputDecoration(labelText: '类型')),
              TextField(
                  controller: part,
                  decoration: const InputDecoration(labelText: '部位')),
              TextField(
                  controller: procedure,
                  decoration: const InputDecoration(labelText: '术式')),
              // R14-05：术中所见 / 吻合方式此前有列无入口，这里补齐。
              TextField(
                controller: findings,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: '术中所见（可选）',
                  helperText: '按手术记录原文抄录；示意图暂不支持',
                ),
              ),
              TextField(
                controller: anastomosis,
                decoration: const InputDecoration(
                  labelText: '吻合方式（可选）',
                  helperText: '如 KONO-S / 端端 / 侧侧，按原文',
                ),
              ),
              TextField(
                  controller: surgeon,
                  decoration: const InputDecoration(labelText: '主刀')),
              TextField(
                  controller: length,
                  decoration: const InputDecoration(labelText: '切除长度 cm（可选）')),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存')),
        ],
      ),
    );
    if (ok != true) return;
    final n = double.tryParse(length.text.trim());
    final id = existing?['id'] as String?;
    if (id == null) {
      await _surgeries.insert(
        date: date.text.trim(),
        type: type.text.trim(),
        bodyPart: part.text.trim(),
        procedure: procedure.text.trim(),
        findings: findings.text.trim(),
        anastomosis: anastomosis.text.trim(),
        surgeon: surgeon.text.trim(),
        resectedLengthCm: n,
      );
    } else {
      await _surgeries.update(
        id: id,
        date: date.text.trim(),
        type: type.text.trim(),
        bodyPart: part.text.trim(),
        procedure: procedure.text.trim(),
        findings: findings.text.trim(),
        anastomosis: anastomosis.text.trim(),
        surgeon: surgeon.text.trim(),
        resectedLengthCm: n,
      );
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final counts = countByExamType(_examList);
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(title: const Text('检查与手术')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _addExam,
                  icon: const Icon(Icons.monitor_heart_rounded),
                  label: const Text('检查'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _addSurgery,
                  icon: const Icon(Icons.local_hospital_rounded),
                  label: const Text('手术'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // V13-27：文本型检查报告解析（合并/分条、日期五层、失败入队）。
          OutlinedButton.icon(
            onPressed: _parsingExam ? null : _parseExamReport,
            icon: _parsingExam
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.upload_file_rounded, size: 18),
            label: Text(_parsingExam ? '解析中' : '解析检查报告（文本）'),
          ),
          const SizedBox(height: 6),
          Text(
            '文本型报告（.txt/.md）在本机解析：日期按 检查日期 > 报告日期 > 报告时间 > 样本号/超声号 > 文件名 取；'
            '同一份报告多个项目合并 1 条、备注列项目；图片型 PDF 需 OCR，暂不支持。',
            style: TextStyle(fontSize: 12, color: context.ibd.textSecondary),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              const Text('检查',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              const Spacer(),
              TextButton.icon(
                onPressed: _syncingExams ? null : _syncExams,
                icon: _syncingExams
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_upload_outlined, size: 18),
                label: Text(_syncingExams ? '同步中' : '同步到云端'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_examList.isNotEmpty) ...[
            Text(
              '六值分组：${kExamTypes.map((t) => '${t.label} ${counts[t] ?? 0}').join(' · ')}',
              style: TextStyle(
                fontSize: 12.5,
                color: context.ibd.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (_examList.isEmpty)
            IbdEmptyInline(
              icon: Icons.monitor_heart_rounded,
              message: '还没有检查记录。拍下的报告可以在这里录入，之后趋势页会自动画出来。',
              actionLabel: '添加检查',
              onAction: _addExam,
            ),
          ..._examList.map((e) => Card(
                child: ListTile(
                  leading: const Icon(Icons.monitor_heart_rounded),
                  title: Text(
                    [examTypeDisplayOfRow(e), '${e['body_part'] ?? ''}'.trim()]
                        .where((s) => s.isNotEmpty)
                        .join(' '),
                  ),
                  // V13-12：评分显示分段（SES-CD 0–56 文献分段）或「分段缺失」。
                  // V13-18：报告索引可点开复制（原件可能已删，索引保留）。
                  subtitle: Text(
                    [
                      '${e['date']}',
                      if ((e['findings'] ?? '').toString().isNotEmpty)
                        '${e['findings']}',
                      // R14-04：诊断结论与对比按原样展示，不加工。
                      if ((e['diagnosis'] ?? '').toString().isNotEmpty)
                        '结论：${e['diagnosis']}',
                      if ((e['comparison'] ?? '').toString().isNotEmpty)
                        '对比：${e['comparison']}',
                      if (ActivityScore.ofRow(e) case final s?) s.display,
                      if ((e['report_path'] ?? '').toString().isNotEmpty)
                        '报告索引：${e['report_path']}',
                      // V13-27：多项目合并时备注列出全部项目名。
                      if ((e['note'] ?? '').toString().isNotEmpty)
                        '备注：${e['note']}',
                      if ((e['server_id'] ?? '').toString().isNotEmpty) '已同步云端',
                    ].join('\n'),
                  ),
                  isThreeLine: true,
                  trailing: (e['report_path'] ?? '').toString().isEmpty
                      ? null
                      : IconButton(
                          tooltip: '复制报告索引',
                          icon: const Icon(Icons.copy_all_outlined, size: 20),
                          onPressed: () =>
                              _copyReportPath('${e['report_path']}'),
                        ),
                ),
              )),
          const SizedBox(height: 16),
          const Text('手术',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 8),
          if (_surgList.isEmpty)
            IbdEmptyInline(
              icon: Icons.local_hospital_rounded,
              message: '还没有手术记录。有过手术史的话记一笔，就诊摘要会自动带上。',
              actionLabel: '添加手术',
              onAction: _addSurgery,
            ),
          ..._surgList.map((s) => Card(
                child: ListTile(
                  leading: const Icon(Icons.local_hospital_rounded),
                  title: Text('${s['type'] ?? ''} · ${s['body_part'] ?? ''}'),
                  subtitle: Text(
                    [
                      '${s['date']}',
                      '${s['procedure'] ?? ''} · ${s['surgeon'] ?? ''}',
                      if ((s['findings'] ?? '').toString().isNotEmpty)
                        '术中所见：${s['findings']}',
                      if ((s['anastomosis'] ?? '').toString().isNotEmpty)
                        '吻合方式：${s['anastomosis']}',
                      if (s['resected_length_cm'] != null)
                        '切除 ${s['resected_length_cm']} cm',
                    ].join('\n'),
                  ),
                  isThreeLine: true,
                  trailing: IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: '编辑手术记录',
                    onPressed: () => _editSurgery(s),
                  ),
                ),
              )),
        ],
      ),
    );
  }
}

/// D4：排便细表
class BathroomPage extends StatefulWidget {
  const BathroomPage({super.key, this.repo});

  /// 测试可注入仓库；生产默认走本机 LocalDb。
  final BathroomRepository? repo;

  @override
  State<BathroomPage> createState() => _BathroomPageState();
}

class _BathroomPageState extends State<BathroomPage> {
  late final BathroomRepository _repo = widget.repo ?? BathroomRepository();
  List<Map<String, dynamic>> _rows = [];
  int _stoolType = 4;
  bool _urgency = false;
  bool _blood = false;
  bool _mucus = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await _repo.listAll();
    if (!mounted) return;
    setState(() => _rows = rows);
  }

  Future<void> _add() async {
    final n = DateTime.now();
    final date =
        '${n.year.toString().padLeft(4, '0')}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
    final time =
        '${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')}';
    await _repo.insert(
      date: date,
      time: time,
      stoolType: _stoolType,
      urgency: _urgency,
      blood: _blood,
      mucus: _mucus,
      notes: '排便细表手记',
    );
    await _load();
  }

  /// P2-B：删除一条排便细表记录，走统一「二次确认 + 5 秒撤销」。
  ///
  /// 排便细表不进时间轴投影（时间轴只投影 `symptom_diaries` 的 `diary:` 事件），
  /// 所以仓储的 `deleteById` 不需要清投影。
  Future<void> _delete(Map<String, dynamic> r) => deleteRecordWithUndo(
        context,
        label: '排便记录',
        detail: '${r['date']} ${r['time'] ?? ''}'.trim(),
        delete: () => _repo.deleteById('${r['id']}'),
        restore: _repo.restoreRow,
        onChanged: _load,
      );

  static String _bloodText(Object? flag) {
    switch (flag) {
      case 1:
        return '擦拭有血';
      case 2:
        return '明显便血';
      case 0:
        return '';
      default:
        return '';
    }
  }

  static String _sourceBadge(Object? source) {
    return '${source ?? 'manual'}' == 'checkin' ? '打卡同步' : '细表手记';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(title: const Text('排便记录')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.ibd.surface,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Bristol $_stoolType 型',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                Slider(
                  value: _stoolType.toDouble(),
                  min: 1,
                  max: 7,
                  divisions: 6,
                  onChanged: (v) => setState(() => _stoolType = v.round()),
                ),
                Material(
                  type: MaterialType.transparency,
                  child: Column(
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('紧迫感'),
                        value: _urgency,
                        onChanged: (v) => setState(() => _urgency = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('便血'),
                        value: _blood,
                        onChanged: (v) => setState(() => _blood = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('黏液'),
                        value: _mucus,
                        onChanged: (v) => setState(() => _mucus = v),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _add,
                    child: const Text('记一笔'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Text('历史',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 4),
          Text(
            '打卡只记在打卡页，不会自动写入这里；本页只收你手动补记的明细。',
            style: TextStyle(fontSize: 12, color: context.ibd.textSecondary),
          ),
          const SizedBox(height: 8),
          if (_rows.isEmpty)
            const IbdEmptyInline(
              icon: Icons.history_rounded,
              message: '还没有历史记录。需要更细的排便明细时，可在上方手动记一笔。',
            ),
          ..._rows.map((r) {
            final fromCheckin = '${r['source'] ?? 'manual'}' == 'checkin';
            final bloodText = _bloodText(r['blood']);
            final details = StringBuffer('Bristol ${r['stool_type'] ?? '—'}');
            if (r['daily_count'] != null) {
              details.write(' · 当日累计 ${r['daily_count']} 次');
            }
            if (r['diarrhea_count'] != null) {
              details.write(' · 腹泻 ${r['diarrhea_count']} 次');
            }
            if (r['urgency'] == 1) details.write(' · 紧迫');
            if (bloodText.isNotEmpty) details.write(' · $bloodText');
            if (r['mucus'] == 1) details.write(' · 黏液');
            return Card(
              child: ListTile(
                dense: true,
                title: Row(
                  children: [
                    Expanded(
                      child: Text('${r['date']} ${r['time'] ?? ''}'),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: fromCheckin
                            ? const Color(0xFFCCFBF1)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _sourceBadge(r['source']),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: fromCheckin
                              ? context.ibd.brandInk
                              : context.ibd.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                subtitle: Text(details.toString()),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                  tooltip: '删除这条排便记录',
                  color: context.ibd.danger,
                  onPressed: () => _delete(r),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

/// R14-12：摘要构建器（测试 / 复用可注入）；默认读本机仓储与本机身份。
typedef VisitSummaryLoader = Future<String> Function();

/// R14-12：分享回调；默认走系统分享面板。
typedef VisitSummaryShare = Future<void> Function(String text);

/// R14-12：复制回调；默认写系统剪贴板。
typedef VisitSummaryCopy = Future<void> Function(String text);

/// D6 部分：本地就诊摘要。
///
/// R14-12：补【患者基本信息】与【近期检查】两段，并支持分享 / 复制文本；
/// 只搬运本机事实，不写诊断结论与治疗建议，页脚常驻非诊断声明。
class VisitSummaryPage extends StatefulWidget {
  /// [loader] 摘要构建器；[share] / [copy] 分享与复制回调，均可在测试注入。
  const VisitSummaryPage({
    super.key,
    this.loader,
    this.share,
    this.copy,
  });

  /// 摘要构建器；默认读本机仓储与本机身份（见 `_loadDefault`）。
  final VisitSummaryLoader? loader;

  /// 分享回调；默认 `Share.share`。
  final VisitSummaryShare? share;

  /// 复制回调；默认写系统剪贴板。
  final VisitSummaryCopy? copy;

  @override
  State<VisitSummaryPage> createState() => _VisitSummaryPageState();
}

class _VisitSummaryPageState extends State<VisitSummaryPage> {
  String _summary = '';
  bool _busy = true;
  String? _error;

  /// 复制成功后的可见反馈文案（R14-12）。
  static const String kCopiedNotice = '已复制摘要文本';

  @override
  void initState() {
    super.initState();
    _build();
  }

  /// 构建入口：置忙 → 注入的 loader 或本机默认实现 → 落文本。
  ///
  /// 读库异常转成 [_error] 提示，不静默吞掉，也不让整页崩溃。
  Future<void> _build() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final loader = widget.loader;
      if (loader != null) {
        final text = await loader();
        if (!mounted) return;
        _summary = text;
      } else {
        await _loadDefault();
      }
    } catch (e) {
      if (!mounted) return;
      _error = '生成失败：${ibdErrorMessage(e)}';
    }
    if (!mounted) return;
    setState(() => _busy = false);
  }

  /// 取本机身份；未注入 Provider 时返回 null（摘要里写「未填写」）。
  LocalIdentity? _localIdentity() {
    try {
      final identity = context.read<LocalIdentity>();
      return identity.isLoaded ? identity : null;
    } catch (_) {
      return null;
    }
  }

  /// 默认实现：读本机仓储与本机身份，拼摘要文本（只搬运事实）。
  Future<void> _loadDefault() async {
    // R14-12：本机身份在首个 await 之前读取，避免同步后使用 context。
    final identity = _localIdentity();
    String? localId;
    try {
      localId = identity?.uuid;
    } catch (_) {
      localId = null;
    }

    final meds = await MedicationRepository().listCurrent();
    final labs = await LabRepository().listAll();
    final latest = await LabSeriesRepository().latestCore();
    final inj = await InjectionRepository().listPending(withinDays: 21);
    final symptoms = await SymptomRepository().listAll();

    final labLine = latest.entries
        // V13-10：原文原样展示（`>1800` / `阴性`）。
        .map((e) =>
            '${e.key}=${labValueDisplay(e.value)}${e.value['unit'] ?? ''}')
        .join('  ');
    final medLine = meds
        .map((m) => '${m['drug_name']} ${m['dosage']} ${m['frequency']}')
        .join('\n');
    final lastSym = symptoms.isNotEmpty ? symptoms.first : null;

    // V13-31：摘要可引用最近一次就诊（原文搬运，不生成新判断）。
    List<Map<String, dynamic>> encounters = const [];
    try {
      encounters = await EncounterRepository().listAll();
    } catch (_) {
      // 就诊记录读不到时不影响摘要其余部分。
      encounters = const [];
    }
    final encounterLine = latestEncounterSummaryLine(encounters);

    // R14-12：患者基本信息只读本机已有字段，读不到就写「未填写」。
    Map<String, dynamic>? latestNutrition;
    try {
      final nutrition = await NutritionRepository().listAll();
      if (nutrition.isNotEmpty) latestNutrition = nutrition.first;
    } catch (_) {
      latestNutrition = null;
    }
    // R14-12 §2.4.2「近期影像」段：本机 exams 表即检查 / 影像记录，取最近 5 条。
    List<Map<String, dynamic>> exams = const [];
    try {
      exams = await ExamRepository().listAll();
    } catch (_) {
      exams = const [];
    }

    _summary = composeVisitSummary(
      localId: localId,
      latestNutrition: latestNutrition,
      exams: exams,
      encounterLine: encounterLine,
      medLine: medLine,
      labs: labs,
      labValueLine: labLine,
      injections: inj,
      symptom: lastSym,
    );
  }

  /// 分享：默认走系统分享面板（`Share.share`），测试可注入回调。
  Future<void> _shareSummary() async {
    if (_summary.isEmpty) return;
    final action = widget.share;
    if (action != null) {
      await action(_summary);
      return;
    }
    await Share.share(_summary);
  }

  /// 复制：默认写系统剪贴板，成功后给一次可见反馈（R14-12）。
  Future<void> _copySummary() async {
    if (_summary.isEmpty) return;
    final action = widget.copy;
    if (action != null) {
      await action(_summary);
    } else {
      await Clipboard.setData(ClipboardData(text: _summary));
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text(kCopiedNotice)));
  }

  @override
  Widget build(BuildContext context) {
    final hasText = _summary.isNotEmpty;
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(title: const Text('就诊摘要')),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        child: Column(
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _error!,
                  style: const TextStyle(fontSize: 12, color: Colors.orange),
                ),
              ),
            Expanded(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: context.ibd.surface,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: hasText
                    ? SingleChildScrollView(
                        child: SelectableText(
                          _summary,
                          style: const TextStyle(height: 1.5, fontSize: 14),
                        ),
                      )
                    : Center(
                        child: _error == null
                            ? const CircularProgressIndicator()
                            : const Text(
                                '生成失败，可点「重新生成」重试',
                                style: TextStyle(color: Colors.grey),
                              ),
                      ),
              ),
            ),
            const SizedBox(height: 12),
            // R14-12：分享 / 复制文本；按钮给有限最小宽度，避免无界宽度。
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(64, 44),
                    ),
                    onPressed: hasText ? _shareSummary : null,
                    icon: const Icon(Icons.share_rounded),
                    label: const Text('分享摘要'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(112, 44),
                    ),
                    onPressed: hasText ? _copySummary : null,
                    icon: const Icon(Icons.copy_all_rounded),
                    label: const Text('复制摘要'),
                  ),
                ),
              ],
            ),
            TextButton.icon(
              onPressed: _busy ? null : _build,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('重新生成'),
            ),
            // 页脚常驻非诊断声明（与其余必挂页面同一 DisclaimerFooter 组件，R14-12 保留）。
            const DisclaimerFooter(),
          ],
        ),
      ),
    );
  }
}

/// R14-12（PRD §2.4.2 就诊摘要生成）：摘要文本组装，纯函数，页面与单测共用。
///
/// 只搬运本机事实，不生成新判断：
/// - 【患者基本信息】取本机身份编号与最近一条营养记录，本机没有的字段写「未填写」；
/// - 【近期检查】取 `exams` 最近 5 条（日期 · 类型 · 部位 · 结论）；
/// - 页脚保留非诊断声明，不写诊断结论、不给治疗建议。
String composeVisitSummary({
  String? localId,
  Map<String, dynamic>? latestNutrition,
  List<Map<String, dynamic>> exams = const [],
  String? encounterLine,
  String medLine = '',
  List<Map<String, dynamic>> labs = const [],
  String labValueLine = '',
  List<Map<String, dynamic>> injections = const [],
  Map<String, dynamic>? symptom,
  DateTime? now,
}) {
  final today = (now ?? DateTime.now()).toIso8601String().substring(0, 10);
  final sb = StringBuffer();
  sb.writeln('【就诊摘要 · IBDers 本地生成】');
  sb.writeln('日期：$today');
  sb.writeln();
  // R14-12：患者基本信息段。
  sb.writeln('【患者基本信息】');
  for (final line in patientInfoLines(
    localId: localId,
    latestNutrition: latestNutrition,
  )) {
    sb.writeln(line);
  }
  sb.writeln();
  // V13-31：引用最近一次就诊（原文搬运，不生成新判断）。
  sb.writeln('【最近就诊】');
  sb.writeln(encounterLine ?? '（未记录就诊）');
  sb.writeln();
  sb.writeln('【当前用药】');
  sb.writeln(medLine.isEmpty ? '（未记录）' : medLine);
  sb.writeln();
  sb.writeln('【最近检验（${labs.isNotEmpty ? labs.first['date'] : '无'}）】');
  sb.writeln(labValueLine.isEmpty ? '（未录入核心指标）' : labValueLine);
  sb.writeln();
  // R14-12 §「近期影像」：本机 exams 表即检查 / 影像记录。
  sb.writeln('【近期检查】');
  for (final line in recentExamLines(exams)) {
    sb.writeln(line);
  }
  sb.writeln();
  sb.writeln('【近期注射】');
  if (injections.isEmpty) {
    sb.writeln('（21 天内无待注射）');
  } else {
    for (final r in injections.take(3)) {
      sb.writeln('${r['drug']} ${r['planned_date']} ${r['dose']}');
    }
  }
  sb.writeln();
  sb.writeln('【症状】');
  if (symptom == null) {
    sb.writeln('（今日未打卡）');
  } else {
    final bloodLabel = switch ('${symptom['bloody_stool'] ?? 'none'}') {
      'obvious' => '明显',
      'trace' => '擦拭有',
      _ => '无',
    };
    final urgency = symptom['urgency'] == 1 ? '紧迫' : '无紧迫';
    final mucus = symptom['mucus'] == 1 ? '有黏液' : '无黏液';
    final bowel = symptom['bowel_count'] ?? symptom['diarrhea_count'];
    sb.writeln(
      '腹痛 ${symptom['pain_level']}/10 · 排便 $bowel 次 · 腹泻 ${symptom['diarrhea_count']} 次 · '
      'Bristol ${symptom['stool_type']} · 便血 $bloodLabel · $urgency · $mucus',
    );
  }
  sb.writeln();
  sb.writeln('【关注】');
  sb.writeln('- 数据均来自本机，只记录事实、不生成诊断结论');
  sb.writeln('- $kNonMedicalDisclaimer');
  return sb.toString();
}
