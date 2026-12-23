import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_config.dart';
import '../../core/api/ibd_api_client.dart';
import '../../core/api/sync_api.dart';
import '../../core/auth/auth_session.dart';
import '../../core/db/local_db.dart';
import '../../core/db/repositories.dart';
import '../../core/identity/local_identity.dart';
import '../../core/lab/lab_date.dart';
import '../../core/lab/lab_dictionary.dart';
import '../../core/lab/lab_noise_filter.dart';
import '../../core/lab/lab_panels.dart';
import '../../core/lab/lab_parse_mapper.dart';
import '../../core/lab/lab_record_key.dart';
import '../../core/lab/lab_ref_source.dart';
import '../../core/lab/lab_value.dart';
import '../../core/lab/parse_skill_stats.dart';
import '../../core/parse/parse_review.dart';
import '../../core/parse/processed_pdf.dart';
import '../../core/parse/report_capture.dart';
import '../../core/skill/local_skill_store.dart';
import '../../core/skill/skill_matcher.dart';
import '../../core/storage/direct_upload_service.dart';
import '../../core/storage/parse_source_purge.dart';
import '../../core/ui/cards.dart';
import '../../core/ui/state_views.dart';

/// 解析填充：返回规范化的检验项列表（不直接落库）。
typedef LabParseFiller = Future<List<Map<String, dynamic>>> Function({
  required String filename,
  required Uint8List bytes,
  String? hospitalHint,
  String? reportType,
  void Function(String stage)? onProgress,
});

/// 统一「录入检验」：套餐手填 + 报告解析填充，同表单确认后写入本机。
/// 解析服务于录入，不是独立终点。
class LabEntryPage extends StatefulWidget {
  const LabEntryPage({
    super.key,
    this.labRepo,
    this.parseFiller,
    this.emphasizeParse = false,
    this.seedParsedItems,
    this.seedParsedEngine,

    /// 测试：seed 解析结果对应的文件名，用于验证 V13-24 日期提取接线。
    this.seedFileName,
    this.reviewRepo,
    this.processedRepo,

    /// R14-18：拍照入口（测试注入假相机）。
    this.camera,
  });

  final LabRepository? labRepo;

  /// 测试可注入；默认走云端 parse-session。
  final LabParseFiller? parseFiller;

  /// 从「报告解析」入口进入时，突出解析区。
  final bool emphasizeParse;

  /// 测试：预置解析结果，跳过选文件/上传。
  final List<Map<String, dynamic>>? seedParsedItems;

  /// T2：seed 解析结果对应的引擎（skill|ai），测试注入用
  final String? seedParsedEngine;

  /// V13-24：seed 解析结果的文件名（日期提取第 4 层用），测试注入用。
  final String? seedFileName;

  /// V13-15：解析失败/未解析出指标时的待核对队列（测试可注入）。
  final ParseReviewQueueRepository? reviewRepo;

  /// V13-16：已处理 PDF 清单（测试可注入）。
  final ProcessedPdfRepository? processedRepo;

  /// R14-18：相机拍照（默认系统相机，测试注入假实现）。
  final ReportImagePicker? camera;

  @override
  State<LabEntryPage> createState() => _LabEntryPageState();
}

class _CustomRow {
  _CustomRow();
  String name = '';
  String value = '';
  String unit = '';
}

class _ParsedItem {
  _ParsedItem({
    required this.nameNorm,
    this.nameRaw,
    required this.valueText,
    required this.unit,
    this.refMin,
    this.refMax,
    this.confidence,
    this.aliasesHit,
    this.sourcePdf,
  }) : ctrl = TextEditingController(text: valueText) {
    originalText = valueText;
  }

  final String nameNorm;
  final String? nameRaw;
  String valueText;
  final String unit;
  final double? refMin;
  final double? refMax;
  final TextEditingController ctrl;

  /// V13-11：解析引擎给出的置信度（未给则 null，界面显示「未记录」）。
  final double? confidence;

  /// V13-11：报告文本中实际命中的别名（引擎未给则 null）。
  final String? aliasesHit;

  /// V13-11：来源 PDF 文件名（本地 txt 通道无 PDF 时为 null）。
  final String? sourcePdf;

  /// 解析时给出的原文，用于判定保存时是否被人工改动（准确率口径）。
  late String originalText;

  /// true：与套餐项同名，值已写入套餐输入框，不在下方重复展示。
  bool matchedPanel = false;

  void dispose() => ctrl.dispose();

  /// V13-10：只对纯数值判定；带运算符（`>1800`）或定性（`阴性`）返回 null。
  String? flagOfText(String text) {
    final v = LabValue.parse(text);
    if (!v.canCompare) return null;
    return labNumericFlag(v.value, refMin: refMin, refMax: refMax);
  }
}

class _LabEntryPageState extends State<LabEntryPage> {
  late final LabRepository _repo = widget.labRepo ?? LabRepository();

  /// V13-15：解析失败/未解析出指标时写入待核对队列。
  late final ParseReviewQueueRepository _reviewRepo =
      widget.reviewRepo ?? ParseReviewQueueRepository();
  // V13-16：解析成功/失败都记「这份 PDF 处理过」，删原件后仍可查。
  late final ProcessedPdfRepository _processedRepo =
      widget.processedRepo ?? ProcessedPdfRepository();
  final _dateCtrl = TextEditingController(text: _today());

  /// V13-24：日期来源（PRD §2.1.1 四层优先级）。默认手工录入，
  /// 解析后按命中层级改写；用户手动改过日期则回落 manual。
  String _dateSource = LabDateSource.manual.code;

  /// 自动填过的日期（用于判断用户是否又手改了）。
  String _autoDateIso = '';

  /// V13-24：本次解析四层都没取到日期（供待核对队列记录缺失项）。
  bool _dateMissing = false;
  final _hospitalCtrl = TextEditingController();
  final _reportTypeCtrl = TextEditingController(text: 'IBD 核心');

  final Set<String> _selectedPanels = {};

  /// V13-07：字典可选指标（26 项）勾选集合，按 code 存。
  final Set<String> _selectedOptionalMetrics = {};
  final Map<String, String> _panelValues = {};
  final Map<String, TextEditingController> _panelCtrls = {};
  final List<_ParsedItem> _parsedItems = [];

  /// V13-09：报告原文给出的参考范围（按规范名索引，PDF 优先于映射表）。
  final Map<String, PdfRefRange> _pdfRefs = {};
  final List<_CustomRow> _customRows = <_CustomRow>[];

  String? _fileName;
  Uint8List? _bytes;
  String _stage = 'idle';
  bool _parseUsed = false;

  /// T2：解析引擎（skill|ai）；保存时决定 source 三值中的 skill/ai 档
  String? _parseEngine;
  String? _parseSkillNote;

  /// V13-11：当前 医院×报告类型×引擎 的累计解析准确率文案。
  /// 无样本时必须显示「暂无」，不能显示 0%（会把「还没测过」误读成很差）。
  String _accuracyLabel = '暂无';

  /// V13-26：本次解析被过滤掉的非检验数值（病案号/样本号/页码等），用于解析日志。
  LabNoiseReport _noiseReport = LabNoiseReport.empty;
  bool _busy = false;
  String? _error;
  String? _ok;

  /// R14-18：本次附件来源（'相机拍摄' / '文件选择'），给用户看清照片是拍的还是选的。
  String? _captureSource;

  late final ReportImagePicker _camera = widget.camera ?? CameraReportPicker();

  static String _today() {
    final n = DateTime.now();
    return '${n.year.toString().padLeft(4, '0')}-'
        '${n.month.toString().padLeft(2, '0')}-'
        '${n.day.toString().padLeft(2, '0')}';
  }

  /// P0-4：把 [DateTime] 转成库内口径的 `YYYY-MM-DD`（与 [normalizeLabDate] 输出一致）。
  static String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// 录入面板行 = 套餐模板项 ∪ 已勾选字典可选指标（V13-07 同源读字典）。
  List<LabItemSpec> get _specs {
    final seen = <String>{};
    final out = <LabItemSpec>[];
    final all = [
      ...mergeLabItems(_selectedPanels),
      ...labItemSpecsForMetrics(
        kOptionalLabMetrics.where(
          (m) => _selectedOptionalMetrics.contains(m.code),
        ),
      ),
    ];
    for (final s in all) {
      if (!seen.add(s.nameNorm)) continue;
      // V13-09：报告原文区间优先，映射表值仅作兜底。
      final pdf = _pdfRefs[s.nameNorm];
      out.add(pdf == null ? s : s.withPdfRange(pdf));
    }
    return out;
  }

  Set<String> get _panelNames => _specs.map((e) => e.nameNorm).toSet();

  @override
  void initState() {
    super.initState();
    if (!widget.emphasizeParse) {
      _selectedPanels.add('ibd_core');
    }
    final seed = widget.seedParsedItems;
    if (seed != null && seed.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _applyParsedItems(seed, engine: widget.seedParsedEngine);
        // V13-24：seed 场景也走同一套日期提取（文件名兜底），
        // 让「解析结果 → 日期 + 来源」的接线可被 widget 测试覆盖。
        final name = widget.seedFileName;
        if (name != null) _applyParsedDate(name);
      });
    }
  }

  void _applyParsedItems(
    List<Map<String, dynamic>> items, {
    String? engine,
  }) {
    if (engine != null) _parseEngine = engine;
    for (final p in _parsedItems) {
      p.dispose();
    }
    _pdfRefs.clear();
    // V13-26：病案号/样本号这类非检验数值在进表单前就滤掉，
    // 命中项写进解析日志（用户能看到「为什么少了这一行」）。
    final filtered = applyLabNoiseFilter(items);
    final usable = filtered.kept;
    _noiseReport = filtered.report;
    _parsedItems
      ..clear()
      ..addAll(
        usable.map((e) {
          final nameNorm = '${e['nameNorm'] ?? ''}';
          // 兼容 num（int/double）：seed 数据与解析层都可能给整型。
          final refMin = _asDouble(e['refMin']);
          final refMax = _asDouble(e['refMax']);
          final refText = e['refText'] as String?;
          final qualitative =
              e['qualitative'] == true && refMin == null && refMax == null;
          // V13-09：报告原文区间登记到来源表，PDF 优先于映射表。
          if (refMin != null || refMax != null || qualitative) {
            _pdfRefs[nameNorm] = PdfRefRange(
              min: refMin,
              max: refMax,
              text: refText,
              qualitative: qualitative,
            );
          }
          return _ParsedItem(
            nameNorm: nameNorm,
            nameRaw: e['nameRaw'] as String?,
            valueText: '${e['valueText'] ?? e['value'] ?? ''}',
            unit: '${e['unit'] ?? ''}',
            refMin: refMin,
            refMax: refMax,
            // V13-11：解析追溯随项带入（引擎未给则为 null）。
            confidence: _asDouble(e['confidence']),
            aliasesHit: e['aliasesHit'] as String?,
            sourcePdf: e['sourcePdf'] as String?,
          );
        }),
      );
    _parseUsed = true;
    _stage = usable.isEmpty ? 'empty' : 'filled';
    _mergeParsedIntoPanels();
    setState(() {
      if (usable.isEmpty) {
        _ok = _noiseReport.isEmpty
            ? '未解析出检验项，可改用套餐手填'
            : '解析到的 ${_noiseReport.count} 行都是病案号等非检验数值，已过滤，可改用套餐手填';
      } else {
        _ok = '已解析 ${usable.length} 项，请核对后保存到本机'
            '${_noiseReport.isEmpty ? '' : ' · ${_noiseReport.summary}'}';
      }
      _error = null;
    });
    // V13-11：解析后刷新该 医院×报告类型×引擎 的累计准确率。
    _loadAccuracy();
  }

  /// V13-11：读取累计准确率文案；任何失败都退回「暂无」，不显示 0%。
  Future<void> _loadAccuracy() async {
    final hospital = _hospitalCtrl.text.trim();
    final reportType = _reportTypeCtrl.text.trim();
    if (hospital.isEmpty || reportType.isEmpty) {
      if (mounted) setState(() => _accuracyLabel = '暂无');
      return;
    }
    try {
      final db = await LocalDb.instance.database;
      final row = await ParseSkillStatsStore.load(
        db,
        hospital: hospital,
        reportType: reportType,
        engine: _parseEngine ?? '',
      );
      if (!mounted) return;
      setState(() => _accuracyLabel = row?.accuracy.label ?? '暂无');
    } catch (_) {
      // 数据库未就绪（测试/首次启动）时保持「暂无」，不阻断录入。
      if (mounted) setState(() => _accuracyLabel = '暂无');
    }
  }

  static double? _asDouble(Object? v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse('$v'.trim());
  }

  TextEditingController _panelCtrl(String nameNorm, String fallback) {
    final existing = _panelCtrls[nameNorm];
    if (existing != null) return existing;
    final c = TextEditingController(text: fallback);
    _panelCtrls[nameNorm] = c;
    return c;
  }

  void _setPanelValue(String nameNorm, String value) {
    _panelValues[nameNorm] = value;
    _panelCtrl(nameNorm, value).text = value;
  }

  @override
  void dispose() {
    _dateCtrl.dispose();
    _hospitalCtrl.dispose();
    _reportTypeCtrl.dispose();
    for (final c in _panelCtrls.values) {
      c.dispose();
    }
    for (final p in _parsedItems) {
      p.dispose();
    }
    super.dispose();
  }

  void _togglePanel(String id) {
    setState(() {
      if (!_selectedPanels.remove(id)) {
        _selectedPanels.add(id);
      }
      // 取消套餐后，原匹配到套餐的解析项回到下方可编辑列表
      final names = _panelNames;
      for (final p in _parsedItems) {
        if (!p.matchedPanel) continue;
        if (!names.contains(p.nameNorm)) {
          p.matchedPanel = false;
        }
      }
      _ok = null;
      _error = null;
    });
  }

  /// V13-07：勾选字典可选指标，行由字典生成，取消即移除。
  void _toggleOptionalMetric(String code) {
    setState(() {
      if (!_selectedOptionalMetrics.remove(code)) {
        _selectedOptionalMetrics.add(code);
      }
      _ok = null;
      _error = null;
    });
  }

  Future<void> _pickFile() async {
    setState(() {
      _error = null;
    });
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'txt', 'png', 'jpg', 'jpeg'],
      withData: true,
    );
    final file = result?.files.singleOrNull;
    if (file == null) return;
    setState(() {
      _fileName = file.name;
      _bytes = file.bytes;
      _captureSource = '文件选择';
      _ok = null;
    });
  }

  /// R14-18：拍照取报告照片。取消不算错误；超限/读不到给出可读原因。
  Future<void> _pickCamera() async {
    setState(() {
      _error = null;
      _ok = null;
    });
    try {
      final capture = await _camera.pickPhoto();
      if (capture == null) return;
      setState(() {
        _fileName = capture.name;
        _bytes = capture.bytes;
        _captureSource = '相机拍摄';
      });
    } catch (e) {
      setState(
          () => _error = e is ReportCaptureException ? e.message : '拍照失败：${ibdErrorMessage(e)}');
    }
  }

  Future<void> _consentAndFill() async {
    final bytes = _bytes;
    final name = _fileName;
    if (bytes == null || name == null) {
      setState(() => _error = '请先拍照或选择报告文件');
      return;
    }

    // T3：文本报告优先走本地 Skill 快速通道——文件不出设备、不上传。
    // 未命中/非 txt/缓存失效 → 保持原云端解析链路不变（安全回退）。
    if (name.toLowerCase().endsWith('.txt')) {
      final hospital = _hospitalCtrl.text.trim();
      final reportType = _reportTypeCtrl.text.trim();
      if (hospital.isNotEmpty && reportType.isNotEmpty) {
        final skill = await LocalSkillStore.load(hospital, reportType);
        if (skill != null) {
          // V13-24：正文是本地可读的，四层日期优先级可以直接跑全文。
          final text = utf8.decode(bytes, allowMalformed: true);
          final hit = matchSkill(text, skill);
          if (hit.isFullHit) {
            _applyParsedItems(hit.items, engine: 'skill');
            final dateNote = _applyParsedDate(name, text: text);
            if (mounted) {
              setState(() {
                _stage = 'filled';
                _ok = '本地 Skill 模板快速命中（${hit.items.length} 项）：文件未上传$dateNote';
                _error = null;
              });
            }
            return;
          }
        }
      }
    }

    // 本地快速通道为异步（SharedPreferences），回到上传确认前守卫 mounted
    if (!mounted) return;

    final identity = context.read<LocalIdentity>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认上传解析？'),
        content: Text(
          '解析是为了帮你填写本次检验录入。\n'
          '文件「$name」将上传到服务器解析，结果回到本页，由你确认后再保存。\n'
          '应用标识：${identity.uuid}\n'
          '短时解析会话约 30 分钟；解析完成后 24 小时内删除云端原件（用完即删）。\n'
          '取消则不会上传。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('同意上传并解析'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      setState(() => _stage = 'cancelled');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _ok = null;
      _stage = 'parse_session';
    });

    try {
      final filler = widget.parseFiller ??
          ({
            required String filename,
            required Uint8List bytes,
            String? hospitalHint,
            String? reportType,
            void Function(String stage)? onProgress,
          }) =>
              _cloudParseFill(
                filename: filename,
                bytes: bytes,
                hospitalHint: hospitalHint,
                reportType: reportType,
                onProgress: onProgress,
              );

      final items = await filler(
        filename: name,
        bytes: bytes,
        hospitalHint: _hospitalCtrl.text.trim().isEmpty
            ? null
            : _hospitalCtrl.text.trim(),
        reportType: _reportTypeCtrl.text.trim().isEmpty
            ? null
            : _reportTypeCtrl.text.trim(),
        onProgress: (p) {
          if (mounted) setState(() => _stage = p);
        },
      );

      if (!mounted) return;
      _applyParsedItems(items);
      // V13-24：云端解析只回结构化项目、不回正文，因此只能走「文件名」这一层；
      // 四层都没命中时日期保持用户当前值，并落待核对队列。
      final dateNote = _applyParsedDate(name);
      if (mounted) {
        setState(() {
          _ok = _ok == null ? dateNote : '$_ok$dateNote';
        });
      }
      // V13-15：解析成功但一项都没解析出 → 进待核对队列（不阻断录入）。
      await _enqueueReview(name, items: items, dateMissing: _dateMissing);
      // V13-16：记「这份 PDF 处理过」；同日期同项目重复上传落 skipped_duplicate。
      await _logProcessedPdf(name, items: items);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
      // V13-15：解析抛错同样入队，保留文件名与原因，便于人工补齐。
      await _enqueueReview(name, error: e);
      // V13-16：失败也要留痕，否则删了原件就再也说不清这份报告处理过没有。
      await _logProcessedPdf(name, items: const [], error: e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// V13-24：按四层优先级把解析出的日期填进日期框，并记录来源。
  ///
  /// 命中即写入并返回一句来源说明（拼到状态文案后）；四层都未命中时只标记
  /// `_dateMissing`，**不覆盖用户已填的日期**，由待核对队列提示补齐。
  String _applyParsedDate(String fileName, {String? text}) {
    final hit = extractLabDate(text: text, fileName: fileName);
    if (hit == null) {
      _dateMissing = true;
      return '（报告里没找到日期：已保留当前填写，可在「解析待核对」里补齐）';
    }
    _dateMissing = false;
    _dateSource = hit.source.code;
    _autoDateIso = hit.iso;
    _dateCtrl.text = hit.iso;
    if (mounted) setState(() {});
    return '（日期取自${hit.source.label}：${hit.iso}）';
  }

  /// P0-4：日期选择器。与 `lab_date.dart` 的 `_validDate`（1990–2100）同区间，
  /// 避免「选择器能选、校验又拒」的自相矛盾。
  /// 选中即视为人工录入，清空 [_autoDateIso]，让保存时的来源判定落到 manual。
  Future<void> _pickDate() async {
    final initial = normalizeLabDate(_dateCtrl.text) ?? _today();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(initial),
      firstDate: DateTime(1990),
      lastDate: DateTime(2100, 12, 31),
      helpText: '选择检验日期',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dateCtrl.text = _isoDate(picked);
      _autoDateIso = '';
      _dateSource = LabDateSource.manual.code;
      _dateMissing = false;
    });
  }

  /// V13-15：判定并按需写入解析待核对队列。
  ///
  /// 入队失败只记录、不阻断本次录入（用户仍可手工填写并保存）。
  Future<void> _enqueueReview(
    String fileName, {
    List<Map<String, dynamic>> items = const [],
    Object? error,
    bool dateMissing = false,
  }) async {
    // V13-24：日期取不到也进队列（缺失项写「日期」），口径与解析失败共用一处。
    final decision = decideParseReviewWithDate(
      items: items,
      error: error,
      dateMissing: dateMissing,
    );
    if (decision == null) return;
    final missing = decision.missingFields;
    final reason = decision.reason;
    try {
      final recognized = items
          .map((e) => '${e['nameNorm'] ?? e['name'] ?? ''}')
          .where((e) => e.isNotEmpty)
          .toList();
      final result = await _reviewRepo.add(
        fileName: fileName,
        recognizedFields: recognized,
        missingFields: missing,
        reason: reason,
      );
      if (!mounted) return;
      setState(() {
        _ok = result.created
            ? '已加入待核对队列：$fileName（缺失 ${missing.join('、')}）'
            : '同一文件再次解析失败，待核对队列已合并计数（第 ${result.entry.failCount} 次）';
      });
    } catch (_) {
      // 队列不可写时静默降级：录入流程本身不受影响。
    }
  }

  /// V13-16：记录「这份 PDF 处理过」（PRD §2.1.6.2）。
  ///
  /// 与 V13-15 的待核对队列互补：队列管「还没弄好」，本清单管「动过没有」。
  /// 解析成功记 `done`，同日期同项目重复上传记 `skipped_duplicate`，
  /// 同名但大小变了记 `updated`，解析抛错记 `failed`——五个状态都由真实链路构造。
  /// 记账失败只静默降级，不影响解析与录入。
  Future<void> _logProcessedPdf(
    String fileName, {
    required List<Map<String, dynamic>> items,
    Object? error,
  }) async {
    try {
      final date = _dateCtrl.text.trim();
      final names = [
        for (final it in items)
          '${it['nameNorm'] ?? it['nameRaw'] ?? it['name'] ?? ''}'.trim(),
      ].where((n) => n.isNotEmpty).toList();
      // 解析失败时没有任何项目名，用文件名占位，避免与「空项目」的真实记录撞键。
      final key = names.isEmpty && error != null
          ? 'lab|${date.trim()}|unparsed:$fileName'
          : buildLabDedupeKey(date, names);
      final summary = jsonEncode([
        for (final it in items)
          {
            'name': '${it['nameNorm'] ?? it['nameRaw'] ?? ''}',
            'value': '${it['valueText'] ?? it['value'] ?? ''}',
          },
      ]);
      final result = await _processedRepo.add(
        fileName: fileName,
        fileSize: _bytes?.lengthInBytes,
        date: date,
        kind: ProcessedPdfKind.lab,
        dedupeKey: key,
        resultSummary: items.isEmpty ? null : summary,
        baseStatus: error == null && items.isNotEmpty
            ? ProcessedPdfStatus.done
            : ProcessedPdfStatus.failed,
        note: error == null ? null : '解析失败：$error',
      );
      if (!mounted || !result.duplicate) return;
      setState(() {
        _ok = '这份报告（同名同大小）此前已处理过，本次按重复跳过记账';
      });
    } catch (_) {
      // 清单不可写时静默降级。
    }
  }

  Future<List<Map<String, dynamic>>> _cloudParseFill({
    required String filename,
    required Uint8List bytes,
    String? hospitalHint,
    String? reportType,
    void Function(String stage)? onProgress,
  }) async {
    final identity = context.read<LocalIdentity>();
    final config = ApiConfig.dev();
    final sessionJson = await SyncApi(config).parseSession(identity.uuid);
    final token = sessionJson['accessToken'] as String;
    final session = AuthSession.parseSession(token, identity.uuid);
    final api = IbdApiClient(config, session);
    // B4 / P0-5：job 标识提升到 try 外 —— 失败/超时路径也要能删原件，
    // 而 enqueue 之前拿不到 jobId，此时云端还没有对象，无需删。
    String? jobId;
    String? objectKey;
    var succeeded = false;
    try {
      final upload = DirectUploadService(api);
      final job = await upload.uploadAndEnqueue(
        filename: filename,
        bytes: bytes,
        hospitalHint: hospitalHint,
        reportType: reportType,
        onProgress: (p) => onProgress?.call(p.stage),
      );
      jobId = job.id;
      objectKey = job.objectKey;
      final done = await upload.waitUntilDone(job.id);
      // T2：记录真实解析引擎（skill|ai），保存时如实标记来源
      _parseEngine = done.engine;
      succeeded = true;
      return normalizeParseLabItems(done.items);
    } finally {
      // B4 / P0-5：成功、失败、超时都要删原件。此前只有成功路径删，
      // 失败时用户看到「解析失败」但 PDF 仍留在服务器上（PHI 残留）。
      // jobId 为 null 说明 enqueue 之前就失败，云端无对象可删。
      final id = jobId;
      final key = objectKey;
      if (id != null && key != null) {
        await purgeAfterParse(
          success: succeeded,
          jobId: id,
          objectKey: key,
          deleteSource: api.deleteParseSource,
        );
      }
      api.dispose();
    }
  }

  void _mergeParsedIntoPanels() {
    final specs = _specs;
    final byName = {for (final s in specs) s.nameNorm: s};
    for (final p in _parsedItems) {
      final spec = byName[p.nameNorm];
      if (spec == null) {
        p.matchedPanel = false;
        continue;
      }
      p.matchedPanel = true;
      final v = p.valueText.isNotEmpty
          ? p.valueText
          : (_panelValues[p.nameNorm] ?? '');
      _setPanelValue(p.nameNorm, v);
    }
  }

  Future<void> _save() async {
    final items = <Map<String, dynamic>>[];
    var usedParse = false;
    // V13-11：准确率样本。分母=解析来源项，分子=保存时原文未改动项。
    var parsedCount = 0;
    var untouchedCount = 0;
    for (final spec in _specs) {
      final raw = _panelCtrl(spec.nameNorm, _panelValues[spec.nameNorm] ?? '')
          .text
          .trim();
      if (raw.isEmpty) continue;
      // V13-10：按值语义解析——`>1800` 只记原文与运算符，`阴性` 记定性，
      // 都不做数值比较，也不因「不是纯数字」而拒绝保存。
      final lv = LabValue.parse(raw);
      _ParsedItem? matched;
      for (final p in _parsedItems) {
        if (p.nameNorm == spec.nameNorm && p.matchedPanel) {
          matched = p;
          break;
        }
      }
      if (matched != null) {
        usedParse = true;
        parsedCount += 1;
        if (raw == matched.originalText) untouchedCount += 1;
      }
      items.add({
        'nameNorm': spec.nameNorm,
        'nameRaw': spec.nameRaw ?? spec.nameNorm,
        'value': lv.canCompare ? lv.value : null,
        'valueText': lv.raw,
        'valueOperator': lv.operator.symbol,
        'valueQualitative': lv.qualitative ? 1 : 0,
        'unit': spec.unit,
        // V13-09：入库参考范围用展示值（PDF 优先），并记录来源。
        'refMin': spec.effectiveRefMin,
        'refMax': spec.effectiveRefMax,
        'refSource': spec.effectiveRefSource.storageValue,
        'refText': spec.pdfRefText ?? spec.displayRef,
        // V13-10：只有纯数值才可能有 high/low。
        'flag': lv.canCompare
            ? labNumericFlag(lv.value,
                refMin: spec.effectiveRefMin, refMax: spec.effectiveRefMax)
            : null,
        // V13-11：保存时是否被人工改动（准确率口径）。
        'corrected': matched != null && raw != matched.originalText,
        if (matched != null) 'confidence': matched.confidence,
        if (matched != null) 'aliasesHit': matched.aliasesHit,
        if (matched != null) 'sourcePdf': matched.sourcePdf,
      });
    }

    for (final p in _parsedItems) {
      if (p.matchedPanel) continue;
      final raw = p.ctrl.text.trim();
      if (raw.isEmpty) continue;
      final lv = LabValue.parse(raw);
      usedParse = true;
      parsedCount += 1;
      if (raw == p.originalText) untouchedCount += 1;
      items.add({
        'nameNorm': p.nameNorm,
        'nameRaw': p.nameRaw ?? p.nameNorm,
        'value': lv.canCompare ? lv.value : null,
        'valueText': lv.raw,
        'valueOperator': lv.operator.symbol,
        'valueQualitative': lv.qualitative ? 1 : 0,
        if (p.unit.isNotEmpty) 'unit': p.unit,
        'refMin': p.refMin,
        'refMax': p.refMax,
        'flag': p.flagOfText(raw),
        // V13-11：解析追溯与改动标记。
        'confidence': p.confidence,
        'aliasesHit': p.aliasesHit,
        'sourcePdf': p.sourcePdf,
        'corrected': raw != p.originalText,
      });
    }

    for (final row in _customRows) {
      final name = row.name.trim();
      final raw = row.value.trim();
      if (name.isEmpty || raw.isEmpty) continue;
      final lv = LabValue.parse(raw);
      items.add({
        'nameNorm': name,
        'nameRaw': name,
        'value': lv.canCompare ? lv.value : null,
        'valueText': lv.raw,
        'valueOperator': lv.operator.symbol,
        'valueQualitative': lv.qualitative ? 1 : 0,
        if (row.unit.trim().isNotEmpty) 'unit': row.unit.trim(),
      });
    }

    // S2-F3：先校验日期、再校验 items。两者同时不合法时若先报「请至少
    // 填写一项检验结果」，用户补完检验项后才会看到日期错误，等于被隐藏。
    // 日期非法时优先给日期文案（行内 _error + SnackBar）；日期合法而空表
    // 仍走原有 items 提示。
    // P0-4：日期入库前归一 + 校验。直接复用 core/lab/lab_date.dart 的
    // normalizeLabDate（内部 _validDate 拒 2024-02-30、年份 1990–2100），
    // 与记录页 lab_records_page.dart 同源，不再维护第二套正则。
    final dateIso = normalizeLabDate(_dateCtrl.text);
    if (dateIso == null) {
      const msg = '检验日期无效：请填 YYYY-MM-DD（如 2024-03-05），或点右侧日历选择';
      setState(() => _error = msg);
      // 同时弹 SnackBar：_error 渲染在保存按钮正下方（本文件末尾），
      // 日期框在列表顶部，两者可能不在同一屏，只设 _error 会像「点了没反应」。
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(msg)),
      );
      return;
    }

    if (items.isEmpty) {
      setState(
        () => _error = '请至少填写一项检验结果（纯数值、>1800 这类运算符值、阴性这类定性原文均可）',
      );
      return;
    }

    // 把 2024/3/5 这类合法变体回写成规范 ISO，让用户看见实际入库值。
    if (_dateCtrl.text.trim() != dateIso) {
      _dateCtrl.text = dateIso;
    }

    setState(() {
      _busy = true;
      _error = null;
      _ok = null;
    });
    try {
      final hospital = _hospitalCtrl.text.trim();
      // V13-17：记录级去重（检验＝日期+项目）。命中已有记录时不新增行、
      // 不覆盖旧行，只提示用户——同一份报告的重复上传不会污染趋势与宽表。
      final saved = await _repo.insertWithDedupe(
        date: dateIso,
        hospital: hospital.isEmpty ? null : hospital,
        source: usedParse && _parseUsed
            ? (_parseEngine == 'skill' ? 'skill' : 'ai')
            : 'manual',
        items: items,
      );
      if (saved.duplicate) {
        _parseSkillNote = null;
        if (!mounted) return;
        setState(() {
          _ok = null;
          _error = null;
        });
        await _showDuplicateDialog(labDuplicateMessage(saved));
        return;
      }
      final id = saved.id;
      // V13-24：日期来源随记录留档；用户手改过日期则记 manual。
      final effectiveSource = dateIso == _autoDateIso
          ? _dateSource
          : LabDateSource.manual.code;
      try {
        await _repo.setDateSource(id, effectiveSource);
      } catch (_) {
        // 来源只是追溯信息，写失败不影响本次录入。
      }
      _parseSkillNote = null;
      if (_parseUsed && hospital.isNotEmpty) {
        final reportType = _reportTypeCtrl.text.trim();
        if (reportType.isNotEmpty) {
          await LocalSkillStore.saveFromConfirmed(
            hospital: hospital,
            reportType: reportType,
            items: items,
          );
          _parseSkillNote = '已缓存本地 Skill';
          // V13-11：写入解析准确率样本（同医院×类型×引擎累加）。
          try {
            final db = await LocalDb.instance.database;
            await ParseSkillStatsStore.record(
              db,
              hospital: hospital,
              reportType: reportType,
              engine: _parseEngine ?? '',
              totalItems: parsedCount,
              untouchedItems: untouchedCount,
            );
          } catch (_) {
            // 统计失败不影响已完成的保存。
          }
          _loadAccuracy();
        }
      }
      if (!mounted) return;
      final okText = '已保存 ${items.length} 项到本机（$id）'
          '${_parseSkillNote == null ? '' : ' · $_parseSkillNote'}';
      setState(() => _ok = okText);
      // U7：行内提示留在列表末尾，但保存按钮已移到屏幕底部吸附栏，
      // 两者不同屏——不补 SnackBar 就会出现「点了保存却像没反应」。
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(okText)));
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
        // 同上：错误也要在屏幕底部可见，不能只写在列表末尾。
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存失败：${ibdErrorMessage(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// V13-17：同日期同项目的检验记录已存在时弹提示（不新增、不覆盖）。
  Future<void> _showDuplicateDialog(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('这份检验已经录过了'),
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

  @override
  Widget build(BuildContext context) {
    final visibleParsed = _parsedItems.where((p) => !p.matchedPanel).toList();
    final filledPanel =
        _panelValues.values.where((v) => v.trim().isNotEmpty).length;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('录入检验')),
      // P2-A：保存按钮移进底部吸附栏（bottomNavigationBar），长表单不必滚到底。
      // 列表底部留 112 逻辑像素，避免最后一段内容被吸附栏遮住。
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 112),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(Icons.merge_type_rounded, color: scheme.primary),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '同一录入：可用套餐手填，也可上传报告解析后核对入库。解析只为填表，保存前由你确认。',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('lab-entry-date-field'),
            controller: _dateCtrl,
            onChanged: (_) {
              // P0-4：用户手改日期后，解析来源失效；
              // 必须用 onChanged 而不是 controller listener——
              // `_applyParsedDate` 里的程序赋值不应触发它。
              if (_autoDateIso.isNotEmpty) {
                setState(() {
                  _autoDateIso = '';
                  _dateSource = LabDateSource.manual.code;
                });
              }
            },
            decoration: InputDecoration(
              labelText: '检验日期 YYYY-MM-DD',
              // V13-24：把日期来源摊开给用户看，避免「不知道这日期哪来的」。
              helperText: '来源：${labDateSourceLabel(_dateSource)}'
                  '（解析优先级：样本号 > 采集日期 > 报告时间 > 文件名）',
              helperMaxLines: 2,
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: '选择日期',
                icon: const Icon(Icons.calendar_month_rounded),
                onPressed: _pickDate,
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _hospitalCtrl,
            decoration: const InputDecoration(
              labelText: '医院（可选，解析 Skill 缓存需要）',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          const _SectionTitle(
            icon: Icons.document_scanner_rounded,
            title: '报告解析填充（可选）',
            subtitle: '服务录入：解析结果进入本表单，不直接替你保存',
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.privacy_tip_outlined, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '默认不上传；仅点「同意上传并解析」后本次文件才离开本机',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _reportTypeCtrl,
                    decoration: const InputDecoration(
                      labelText: '报告类型（用于解析/Skill）',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _pickCamera,
                        icon: const Icon(Icons.photo_camera_outlined),
                        label: const Text('拍照'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _pickFile,
                        icon: const Icon(Icons.attach_file),
                        label: const Text('选择文件'),
                      ),
                    ],
                  ),
                  if (_fileName != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '已选：$_fileName（${_captureSource ?? '文件选择'}，仍不会上传）',
                      ),
                    ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: _busy ? null : _consentAndFill,
                    icon: const Icon(Icons.upload_file_rounded),
                    label: Text(
                      _busy ? '解析中…（$_stage）' : '同意上传解析，结果填入下方',
                    ),
                  ),
                  if (_stage != 'idle' && _stage != 'cancelled')
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('阶段：$_stage'),
                    ),
                  if (_parseUsed && _parsedItems.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '解析 ${_parsedItems.length} 项'
                        '${_parsedItems.any((p) => p.matchedPanel) ? '（已并入同名套餐项）' : ''}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  // V13-11：无样本显示「暂无」，不显示 0%。
                  if (_parseUsed)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '解析准确率：$_accuracyLabel'
                        '（口径：未被人工改动的解析项 ÷ 解析项总数）',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  // V13-26：解析日志——非检验数值过滤的命中计数，避免「行数怎么少了」说不清。
                  if (_parseUsed)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '解析日志：${_noiseReport.summary}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  if (_parseUsed && !_noiseReport.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        _noiseReport.logLines.join('；'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const _SectionTitle(
            icon: Icons.playlist_add_check_rounded,
            title: '检验套餐',
            subtitle: '选大项自动带出小项；解析到同名项会填入这里',
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: kLabPanels.map((panel) {
              final selected = _selectedPanels.contains(panel.id);
              return FilterChip(
                label: Text(panel.title),
                selected: selected,
                onSelected: (_) => _togglePanel(panel.id),
                avatar: selected ? const Icon(Icons.check, size: 16) : null,
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          const _SectionTitle(
            icon: Icons.menu_book_outlined,
            title: '字典可选指标',
            subtitle: 'PRD §2.1.7 可选 26 项，与趋势、宽表同源读字典',
          ),
          const SizedBox(height: 8),
          Text(
            '已选 ${_selectedOptionalMetrics.length} / ${kOptionalLabMetrics.length} 项',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: kOptionalLabMetrics.map((m) {
              final selected = _selectedOptionalMetrics.contains(m.code);
              return FilterChip(
                label: Text(m.name),
                selected: selected,
                onSelected: (_) => _toggleOptionalMetric(m.code),
                avatar: selected ? const Icon(Icons.check, size: 16) : null,
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          if (_specs.isEmpty)
            Text(
              '未选套餐或字典指标时，仅保存解析项与自定义项',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else ...[
            Text(
              '填写项 · $filledPanel / ${_specs.length} 已填',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            ..._specs.map((spec) {
              final controller = _panelCtrl(
                spec.nameNorm,
                _panelValues[spec.nameNorm] ?? '',
              );
              return _ValueRow(
                title: spec.nameNorm,
                subtitle: [
                  if ((spec.nameRaw ?? '').isNotEmpty) spec.nameRaw!,
                  spec.unit,
                  if (spec.displayRef.isNotEmpty)
                    '参考 ${spec.displayRef}（${spec.refSourceLabel}）'
                  else if (spec.effectiveRefSource == RefSource.pdf)
                    '报告未提供参考范围',
                ].join(' · '),
                unit: spec.unit,
                controller: controller,
                refMin: spec.effectiveRefMin,
                refMax: spec.effectiveRefMax,
                refSourceLabel: spec.refSourceLabel,
                refFromPdf: spec.effectiveRefSource == RefSource.pdf,
                onChanged: (v) => setState(() {
                  _panelValues[spec.nameNorm] = v;
                  _ok = null;
                }),
              );
            }),
          ],
          if (visibleParsed.isNotEmpty) ...[
            const SizedBox(height: 16),
            const _SectionTitle(
              icon: Icons.fact_check_outlined,
              title: '解析待确认项',
              subtitle: '未在当前套餐中，确认数值后一并保存',
            ),
            const SizedBox(height: 8),
            ...visibleParsed.map(
              (p) => _ValueRow(
                title: p.nameNorm,
                subtitle: [
                  if ((p.nameRaw ?? '').isNotEmpty) p.nameRaw!,
                  if (p.unit.isNotEmpty) p.unit,
                  if (p.refMin != null || p.refMax != null)
                    '参考 ${p.refMin != null && p.refMax != null ? '${p.refMin}–${p.refMax}' : p.refMax != null ? '<${p.refMax}' : '>${p.refMin}'}',
                  // V13-11：置信度/命中别名/来源文件，引擎未给则不显示（不编 0）。
                  if (p.confidence != null)
                    '置信度 ${p.confidence!.toStringAsFixed(2)}',
                  if ((p.aliasesHit ?? '').isNotEmpty) '别名 ${p.aliasesHit}',
                  if ((p.sourcePdf ?? '').isNotEmpty) '来源 ${p.sourcePdf}',
                  '来源：报告解析',
                ].join(' · '),
                unit: p.unit,
                controller: p.ctrl,
                refMin: p.refMin,
                refMax: p.refMax,
                onChanged: (v) => setState(() {
                  p.valueText = v;
                  _ok = null;
                }),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text('其他项目（可选）', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          ..._customRows.asMap().entries.map((e) {
            final i = e.key;
            final row = e.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      initialValue: row.name,
                      decoration: const InputDecoration(
                        labelText: '项目名',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => row.name = v,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      initialValue: row.value,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: '数值',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => row.value = v,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      initialValue: row.unit,
                      decoration: const InputDecoration(
                        labelText: '单位',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => row.unit = v,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _customRows.removeAt(i)),
                  ),
                ],
              ),
            );
          }),
          TextButton.icon(
            onPressed: () => setState(() => _customRows.add(_CustomRow())),
            icon: const Icon(Icons.add),
            label: const Text('添加自定义一项'),
          ),
          if (_ok != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _ok!,
                style: TextStyle(color: scheme.primary),
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: TextStyle(color: scheme.error),
              ),
            ),
        ],
      ),
      // P2-A：吸附栏。hint 承担「存哪了」的信任信息，所以不是装饰。
      bottomNavigationBar: IbdStickyAction(
        label: _busy ? '保存中…' : '保存本次检验到本机',
        onPressed: _busy ? null : _save,
        icon: Icons.save_outlined,
        hint: '只写本机数据库，保存后可在「时间轴」核对。',
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ValueRow extends StatelessWidget {
  const _ValueRow({
    required this.title,
    required this.subtitle,
    required this.unit,
    required this.controller,
    required this.refMin,
    required this.refMax,
    required this.onChanged,
    this.refSourceLabel,
    this.refFromPdf = false,
  });

  final String title;
  final String subtitle;
  final String unit;
  final TextEditingController controller;
  final double? refMin;
  final double? refMax;
  final ValueChanged<String> onChanged;

  /// V13-09：参考范围来源标记（报告原文 / 来自映射表）。
  final String? refSourceLabel;
  final bool refFromPdf;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final value = controller.text;
    // V13-10：按值语义判定——带运算符（>1800）或定性（阴性）不出「偏高/偏低」。
    final lv = LabValue.parse(value);
    final parsed = lv.canCompare ? lv.value : null;
    String? flagText;
    Color? flagColor;
    if (parsed != null) {
      if (refMax != null && parsed > refMax!) {
        flagText = '偏高 ↑';
        flagColor = scheme.error;
      } else if (refMin != null && parsed < refMin!) {
        flagText = '偏低 ↓';
        flagColor = Colors.orange.shade800;
      }
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                  if (flagText != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        flagText,
                        style: TextStyle(
                          color: flagColor,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  if (!lv.canCompare && lv.raw.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '原文记录 · 不做数值比较',
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  if (refSourceLabel != null &&
                      (refMin != null || refMax != null))
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            refFromPdf
                                ? Icons.description_outlined
                                : Icons.table_chart_outlined,
                            size: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            '参考范围：$refSourceLabel',
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 120,
              child: TextFormField(
                key: ValueKey('lab-$title'),
                controller: controller,
                // V13-10：允许输入 `>1800`、`阴性` 等原文，故用文本键盘。
                keyboardType: TextInputType.text,
                textAlign: TextAlign.right,
                decoration: InputDecoration(
                  labelText: '结果',
                  isDense: true,
                  suffixText: unit.isEmpty ? null : unit,
                  border: const OutlineInputBorder(),
                ),
                onChanged: onChanged,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
