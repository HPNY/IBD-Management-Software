import 'package:flutter/material.dart';

import '../../core/checkin/quick_template.dart';
import '../../core/db/repositories.dart';
import '../../core/engagement/streak.dart' show isoDayOf;
import '../../core/ui/cards.dart';
import '../../core/ui/theme.dart';
import 'symptom_page.dart';

/// G1 MVP-1：极简打卡页（5 个核心字段）。
///
/// 设计目标：一屏内完成，默认值可直接保存；若昨天有记录则带入昨日模板
/// 并明确提示「已带入昨日记录」，保存前可改。其余细项折叠为「详细记录」入口。
/// 只写 5 个核心列（upsertPatch），不会清掉详细记录里已填的睡眠、体重等。
class QuickCheckinPage extends StatefulWidget {
  const QuickCheckinPage({super.key, this.repo});

  /// 测试可注入仓库；生产默认本机 LocalDb。
  final SymptomRepository? repo;

  @override
  State<QuickCheckinPage> createState() => _QuickCheckinPageState();
}

class _QuickCheckinPageState extends State<QuickCheckinPage> {
  late final SymptomRepository _repo = widget.repo ?? SymptomRepository();
  final DateTime _now = DateTime.now();
  late final String _today = isoDayOf(_now);
  late final String _yesterday =
      isoDayOf(DateTime(_now.year, _now.month, _now.day - 1));

  bool _loading = true;
  bool _saving = false;
  bool _existing = false;
  bool _fromYesterday = false;
  String? _loadError;
  String? _saveError;

  double _pain = 0;
  int _bowel = 0;
  int _diarrhea = 0;
  int _stool = 4;
  String _feeling = 'same';

  static const _feelings = <(String, String)>[
    ('better', '比昨天好'),
    ('same', '和昨天差不多'),
    ('worse', '比昨天差'),
  ];

  static const _stoolLabels = <int, String>{
    1: '1 硬球',
    2: '2 硬块',
    3: '3 裂纹',
    4: '4 光滑柔软',
    5: '5 软团',
    6: '6 糊状',
    7: '7 水样',
  };

  static const _stoolHints = <int, String>{
    1: '分离的硬球，像坚果，很难排出',
    2: '香肠状但表面凹凸、有硬块',
    3: '香肠状，表面有裂纹',
    4: '香肠状或蛇状，光滑柔软（较理想）',
    5: '软团状，边缘清楚，容易排出',
    6: '糊状或水样，边缘糊化',
    7: '完全水样，无固体',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  static int _intOf(Object? v, int fallback) {
    if (v is num) return v.round();
    if (v is String) return int.tryParse(v) ?? fallback;
    return fallback;
  }

  void _applyExisting(Map<String, dynamic> row) {
    _pain =
        ((row['pain_level'] as num?)?.toDouble() ?? 0).clamp(0, 10).toDouble();
    _bowel = _intOf(row['bowel_count'], 0).clamp(0, 20);
    _diarrhea = _intOf(row['diarrhea_count'], 0).clamp(0, 20);
    _stool = _intOf(row['stool_type'], 4).clamp(1, 7);
    final f = '${row['overall_feeling'] ?? ''}';
    _feeling = _feelings.any((e) => e.$1 == f) ? f : 'same';
  }

  Future<void> _load() async {
    try {
      final existing = await _repo.getByDate(_today);
      var fromYesterday = false;
      if (existing != null) {
        _applyExisting(existing);
      } else {
        final y = await _repo.getByDate(_yesterday);
        if (y != null) {
          final yFeeling = '${y['overall_feeling'] ?? ''}';
          final m = prefilledFromYesterday(y, overallFeeling: 'same');
          _pain = ((m['painLevel'] as num?)?.toDouble() ?? 0)
              .clamp(0, 10)
              .toDouble();
          _bowel = _intOf(m['bowelCount'], 0).clamp(0, 20);
          _diarrhea = _intOf(m['diarrheaCount'], 0).clamp(0, 20);
          _stool = _intOf(m['stoolType'], 4).clamp(1, 7);
          _feeling = yFeeling.isNotEmpty ? yFeeling : 'same';
          fromYesterday = true;
        }
      }
      if (!mounted) return;
      setState(() {
        _existing = existing != null;
        _fromYesterday = fromYesterday;
        _loadError = null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = '本机记录读取失败，请稍后重试';
      });
    }
  }

  Future<void> _save() async {
    if (_saving || _loading || _loadError != null) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await _repo.upsertPatch(date: _today, patch: <String, Object?>{
        'pain_level': _pain.round(),
        'bowel_count': _bowel,
        'diarrhea_count': _diarrhea,
        'stool_type': _stool,
        'overall_feeling': _feeling,
      });
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = '保存失败，已填写的内容仍保留，请重试';
      });
    }
  }

  Future<void> _openDetail() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => SymptomPage(symptomRepo: widget.repo)),
    );
    if (!mounted) return;
    if (saved == true) {
      setState(() {
        _existing = true;
        _fromYesterday = false;
      });
    }
    await _load();
  }

  Widget _card(String title, String? trailing, Widget child) {
    return IbdCard(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: context.ibd.textPrimary)),
              ),
              if (trailing != null)
                Text(trailing,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.ibd.textPrimary)),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }

  Widget _stepper({
    required String label,
    required int value,
    required VoidCallback onMinus,
    required VoidCallback onPlus,
    required Key minusKey,
    required Key plusKey,
  }) {
    return Row(
      children: [
        Expanded(
            child: Text(label,
                style:
                    TextStyle(fontSize: 14, color: context.ibd.textSecondary))),
        IconButton(
          key: minusKey,
          tooltip: '减少$label',
          onPressed: onMinus,
          icon: const Icon(Icons.remove_circle_outline),
        ),
        Text('$value 次',
            style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: context.ibd.textPrimary)),
        IconButton(
          key: plusKey,
          tooltip: '增加$label',
          onPressed: onPlus,
          icon: const Icon(Icons.add_circle_outline),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(
        title: const Text('极简打卡'),
        automaticallyImplyLeading: true,
      ),
      bottomNavigationBar: _loading || _loadError != null
          ? null
          : IbdStickyAction(
              label: _saving ? '正在保存…' : (_existing ? '更新今日记录' : '保存今日记录'),
              icon: Icons.check_circle_outline,
              hint: '只保存在本机 · 其余细项可稍后补充',
              onPressed: _saving ? null : _save,
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_loadError!,
                            style: TextStyle(color: context.ibd.textPrimary)),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: () {
                            setState(() {
                              _loading = true;
                              _loadError = null;
                            });
                            _load();
                          },
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.only(top: 8, bottom: 24),
                  children: [
                    if (_fromYesterday)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: Text('已带入昨日（$_yesterday）的记录，可直接保存或调整。',
                            key: const ValueKey('quick_from_yesterday'),
                            style: TextStyle(
                                fontSize: 13,
                                color: context.ibd.textSecondary)),
                      )
                    else if (_existing)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: Text('已读取今天的记录，可调整后保存。',
                            style: TextStyle(
                                fontSize: 13,
                                color: context.ibd.textSecondary)),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: Text('已填好常用默认值，不改也可以直接保存。',
                            style: TextStyle(
                                fontSize: 13,
                                color: context.ibd.textSecondary)),
                      ),
                    _card(
                      '腹痛',
                      '${_pain.round()} / 10',
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Slider(
                            key: const ValueKey('quick_pain_slider'),
                            value: _pain,
                            min: 0,
                            max: 10,
                            divisions: 10,
                            label: '${_pain.round()}',
                            semanticFormatterCallback: (v) => '${v.round()} 分',
                            onChanged: (v) => setState(() => _pain = v),
                          ),
                          Text('0 不痛  ·  10 最痛',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: context.ibd.textSecondary)),
                        ],
                      ),
                    ),
                    _card(
                      '排便与腹泻',
                      null,
                      Column(
                        children: [
                          _stepper(
                            label: '排便次数（含成形便与稀便）',
                            value: _bowel,
                            onMinus: () => setState(() {
                              if (_bowel > 0) _bowel--;
                            }),
                            onPlus: () => setState(() {
                              if (_bowel < 20) _bowel++;
                            }),
                            minusKey: const ValueKey('quick_bowel_minus'),
                            plusKey: const ValueKey('quick_bowel_plus'),
                          ),
                          const SizedBox(height: 2),
                          _stepper(
                            label: '腹泻次数（水样或糊状便）',
                            value: _diarrhea,
                            onMinus: () => setState(() {
                              if (_diarrhea > 0) _diarrhea--;
                            }),
                            onPlus: () => setState(() {
                              if (_diarrhea < 20) _diarrhea++;
                            }),
                            minusKey: const ValueKey('quick_diarrhea_minus'),
                            plusKey: const ValueKey('quick_diarrhea_plus'),
                          ),
                        ],
                      ),
                    ),
                    _card(
                      'Bristol 粪便类型',
                      '$_stool 型',
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (var t = 1; t <= 7; t++)
                                ChoiceChip(
                                  key: ValueKey('quick_bristol_$t'),
                                  label: Text(_stoolLabels[t]!),
                                  selected: _stool == t,
                                  onSelected: (_) => setState(() => _stool = t),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(_stoolHints[_stool] ?? '',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: context.ibd.textSecondary)),
                        ],
                      ),
                    ),
                    _card(
                      '整体感受',
                      null,
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final f in _feelings)
                            ChoiceChip(
                              key: ValueKey('quick_feeling_${f.$1}'),
                              label: Text(f.$2),
                              selected: _feeling == f.$1,
                              onSelected: (_) =>
                                  setState(() => _feeling = f.$1),
                            ),
                        ],
                      ),
                    ),
                    if (_saveError != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                        child: Text(_saveError!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                      child: IbdCard(
                        radius: 16,
                        padding: const EdgeInsets.all(4),
                        child: ExpansionTile(
                          key: const ValueKey('quick_more_section'),
                          initiallyExpanded: false,
                          leading: const Icon(Icons.expand_more),
                          title: Text('其余项目（可跳过）',
                              style: TextStyle(
                                  fontSize: 14,
                                  color: context.ibd.textPrimary)),
                          childrenPadding:
                              const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text('便血、腹胀、睡眠、体重等细项，可进入详细记录填写。',
                                  style: TextStyle(
                                      fontSize: 13,
                                      color: context.ibd.textSecondary)),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                key: const ValueKey('quick_detail_button'),
                                onPressed: _openDetail,
                                icon: const Icon(Icons.edit_note_rounded),
                                label: const Text('打开详细记录'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}
