import 'package:flutter/material.dart';

import '../../core/checkin/checkin_patch.dart';
import '../../core/checkin/symptom_wellness.dart';
import '../../core/checkin/wellness_backfill.dart';
import '../../core/db/repositories.dart';
import '../../core/ui/theme.dart';
import 'widgets/checkin_sections.dart';

/// P1-2：补录过去某天的 **9 个分区 / 25 个可写字段**。
///
/// 与「今日打卡」的分工：打卡页只写今天、整行保存（`upsert`）；补录页
/// 只写本人动过的列（`upsertPatch`），不清空该日已有的其它记录，也绝不
/// 碰 `bathroom_records`。
///
/// 字段与控件来自共享定义（`core/checkin/checkin_patch.dart` 的
/// `CheckinDraft` + `features/symptom/widgets/checkin_sections.dart`），
/// 与打卡页渲染同一套控件，避免两份 UI 漂移。
class SymptomBackfillPage extends StatefulWidget {
  const SymptomBackfillPage({super.key, this.repo, this.initialDate});

  final SymptomRepository? repo;
  final DateTime? initialDate;

  @override
  State<SymptomBackfillPage> createState() => _SymptomBackfillPageState();
}

class _SymptomBackfillPageState extends State<SymptomBackfillPage> {
  late final SymptomRepository _repo = widget.repo ?? SymptomRepository();
  late DateTime _date = _normalize(widget.initialDate ?? DateTime.now());

  /// 25 个可写字段的草稿；只有进过 `touched` 的列才会写库。
  CheckinDraft _draft = CheckinDraft();

  final _weightCtrl = TextEditingController();
  final _feverCtrl = TextEditingController();
  final _customCtrl = TextEditingController();

  bool? _existing;
  bool _loading = true;
  bool _saving = false;
  String? _issue;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _weightCtrl.dispose();
    _feverCtrl.dispose();
    _customCtrl.dispose();
    super.dispose();
  }

  static DateTime _normalize(DateTime d) => DateTime(d.year, d.month, d.day);

  static String _iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _load() async {
    final row = await _repo.getByDate(_iso(_date));
    if (!mounted) return;
    setState(() {
      _existing = row != null;
      // 预填不算本人改动：fromRow 不标 touched，保存时不会重写已有列。
      _draft = CheckinDraft.fromRow(row);
      _weightCtrl.text = _draft.weightKg == null ? '' : _trim(_draft.weightKg!);
      _feverCtrl.text = _draft.feverC == null ? '' : _trim(_draft.feverC!);
      _customCtrl.text = _draft.customItemsJson ?? '';
      _issue = null;
      _loading = false;
    });
  }

  static String _trim(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  Future<void> _pickDate() async {
    final today = _normalize(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(today) ? today : _date,
      firstDate: kBackfillEarliest,
      lastDate: today,
      helpText: '选择要补录的日期（不能选未来）',
    );
    if (picked == null) return;
    setState(() {
      _date = _normalize(picked);
      _loading = true;
    });
    await _load();
  }

  /// 文本框语义：清空 = 这一列不动（保持原值），而不是写 NULL。
  void _onText(
    String column,
    TextEditingController ctrl,
    Object? Function(String) parse,
  ) {
    setState(() {
      final t = ctrl.text.trim();
      if (t.isEmpty) {
        _draft.touched.remove(column);
      } else {
        _draft.touch(column, parse(t));
      }
      _issue = null;
    });
  }

  /// 校验用的四字段视图（沿用既有文案与量程，不另写规则）。
  WellnessBackfillDraft get _wellnessCheck => WellnessBackfillDraft(
        date: _iso(_date),
        weightKg: _draft.weightKg,
        feverC: _draft.feverC,
        flareFlag: _draft.flareFlag,
        nocturnalSymptom: _draft.nocturnalSymptom,
        weightTouched: _draft.touched.contains('weight_kg'),
        feverTouched: _draft.touched.contains('fever_c'),
        flareTouched: _draft.touched.contains('flare_flag'),
        nocturnalTouched: _draft.touched.contains('nocturnal_symptom'),
      );

  Future<void> _save() async {
    final check = _wellnessCheck;
    final issue = check.issue;
    if (issue != null) {
      setState(() => _issue = issue);
      return;
    }
    if (!_draft.customItemsValid) {
      setState(() =>
          _issue = '自定义关注项不是合法的 JSON 数组（形如 [{"label":"…","value":"…"}]）');
      return;
    }
    setState(() {
      _issue = null;
      _saving = true;
    });
    await _repo.upsertPatch(date: _iso(_date), patch: _draft.toPatch());
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(wellnessBackfillSavedLabel(check))),
    );
    Navigator.of(context).pop(true);
  }

  Set<String> get _jointSites => (_draft.jointPainSite ?? '')
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toSet();

  void _toggleJointSite(String site, bool on) {
    setState(() {
      final sites = _jointSites;
      if (on) {
        sites.add(site);
      } else {
        sites.remove(site);
      }
      final csv = sites.join(',');
      _draft.touch('joint_pain_site', csv.isEmpty ? null : csv);
      _issue = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final link = flareLinkageNote(
      feverC: _draft.feverC,
      flareFlag: _draft.flareFlag,
    );
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(title: const Text('补录过去某天')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                _dateCard(context),
                const SizedBox(height: 14),
                ..._sections(context),
                if (link != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF1F0),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.ibd.danger),
                    ),
                    child: Text(link, style: TextStyle(color: context.ibd.danger)),
                  ),
                ],
                if (_issue != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    _issue!,
                    style: TextStyle(color: context.ibd.danger, fontSize: 13),
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? '保存中…' : '保存补录'),
                ),

              ],
            ),
    );
  }

  Widget _dateCard(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '补录日期：${_iso(_date)}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                ),
                TextButton(
                  onPressed: _pickDate,
                  child: const Text('选择日期'),
                ),
              ],
            ),
            // P1-2：补录范围从 4 项扩到 9 分区 25 字段，
            // 原来那句「只会更新四项」已不成立，文案在本页内就地改写。
            Text(
              (_existing ?? false)
                  ? '这一天已有打卡记录。补录只会更新你填写或勾选的项，'
                      '不会清空这一天其它已填内容。'
                  : '这一天还没有打卡记录。补录只会新建一条日记，'
                      '只写你填写或勾选的项，其余留空，不会被当成「正常」。',
              style: TextStyle(fontSize: 12, color: context.ibd.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _sections(BuildContext context) {
    final pain = (_draft.painLevel ?? 0).toDouble();
    final bloating = _draft.bloating;
    final fatigue = _draft.fatigue;
    return [
      CheckinSectionCard(
        title: '腹痛',
        trailing: Text(
          '${pain.round()} / 10',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 16,
            color: checkinPainColor(context, pain),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CheckinSliderTile(
              label: '腹痛程度',
              value: pain,
              valueLabel: '${pain.round()}',
              divisions: 10,
              hint: checkinPainHint(pain),
              onChanged: (v) =>
                  setState(() => _draft.touch('pain_level', v.round())),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final t in const ['0 不痛', '5 中等', '10 最痛'])
                  Text(t, style: TextStyle(fontSize: 11, color: context.ibd.textSecondary)),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      CheckinSectionCard(
        title: '排便次数',
        trailing: Text('${_draft.bowelCount ?? 0} 次'),
        child: CheckinSliderTile(
          label: '今天一共排便几次？',
          value: (_draft.bowelCount ?? 0).toDouble(),
          valueLabel: '${_draft.bowelCount ?? 0} 次',
          max: 20,
          divisions: 20,
          hint: '含成形便与稀便。',
          onChanged: (v) =>
              setState(() => _draft.touch('bowel_count', v.round())),
        ),
      ),
      const SizedBox(height: 14),
      CheckinSectionCard(
        title: '腹泻次数',
        trailing: Text('${_draft.diarrheaCount ?? 0} 次'),
        child: CheckinSliderTile(
          label: '其中稀便/水样便有几次？',
          value: (_draft.diarrheaCount ?? 0).toDouble(),
          valueLabel: '${_draft.diarrheaCount ?? 0} 次',
          max: 15,
          divisions: 15,
          onChanged: (v) =>
              setState(() => _draft.touch('diarrhea_count', v.round())),
        ),
      ),
      const SizedBox(height: 14),
      CheckinSectionCard(
        title: 'Bristol 粪便量表',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '选最像当天大便外观的一项。4 型为较理想状态。',
              style: TextStyle(fontSize: 12, color: context.ibd.textSecondary),
            ),
            const SizedBox(height: 10),
            CheckinBristolPicker(
              value: _draft.stoolType,
              onChanged: (v) => setState(() => _draft.touch('stool_type', v)),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      CheckinSectionCard(
        title: '排便细项',
        trailing: Text('仅记录在本页',
            style: TextStyle(fontSize: 11, color: context.ibd.textSecondary)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('便血',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
            const SizedBox(height: 8),
            CheckinChoiceRow(
              choices: kCheckinBloodChoices,
              value: _draft.bloodyStool,
              onChanged: (v) => setState(() => _draft.touch('bloody_stool', v)),
            ),
            const SizedBox(height: 10),
            CheckinSwitchRow(
              label: '紧迫感',
              hint: '突然想排便、很难忍住',
              value: _draft.urgency ?? false,
              onChanged: (v) => setState(() => _draft.touch('urgency', v)),
            ),
            CheckinSwitchRow(
              label: '黏液',
              hint: '大便带黏液或鼻涕状分泌物',
              value: _draft.mucus ?? false,
              onChanged: (v) => setState(() => _draft.touch('mucus', v)),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      CheckinSectionCard(
        title: '其他症状',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CheckinSwitchRow(
              label: '腹胀明显',
              hint: '肚子胀气、发紧或鼓胀',
              value: (bloating ?? 0) > 0,
              onChanged: (v) => setState(
                  () => _draft.touch('bloating', v ? (bloating ?? 5) : 0)),
            ),
            if ((bloating ?? 0) > 0)
              CheckinSliderTile(
                label: '腹胀程度',
                value: (bloating ?? 5).toDouble(),
                valueLabel: '腹胀 ${bloating ?? 5} / 10',
                divisions: 10,
                onChanged: (v) =>
                    setState(() => _draft.touch('bloating', v.round())),
              ),
            CheckinSwitchRow(
              label: '恶心',
              hint: '想吐或胃里翻腾',
              value: _draft.nausea ?? false,
              onChanged: (v) => setState(() => _draft.touch('nausea', v)),
            ),
            CheckinSwitchRow(
              label: '疲劳感明显',
              hint: '比平时更没劲、容易累',
              value: (fatigue ?? 0) > 0,
              onChanged: (v) => setState(
                  () => _draft.touch('fatigue', v ? (fatigue ?? 5) : 0)),
            ),
            if ((fatigue ?? 0) > 0)
              CheckinSliderTile(
                label: '疲劳程度',
                value: (fatigue ?? 5).toDouble(),
                valueLabel: '疲劳 ${fatigue ?? 5} / 10',
                divisions: 10,
                onChanged: (v) =>
                    setState(() => _draft.touch('fatigue', v.round())),
              ),
            CheckinSwitchRow(
              label: '口腔溃疡',
              hint: '口腔出现溃疡或破皮',
              value: _draft.oralUlcer ?? false,
              onChanged: (v) => setState(() => _draft.touch('oral_ulcer', v)),
            ),
            CheckinSwitchRow(
              label: '关节痛',
              hint: '关节酸痛或肿胀',
              value: _draft.jointPain ?? false,
              onChanged: (v) => setState(() => _draft.touch('joint_pain', v)),
            ),
            if (_draft.jointPain ?? false) ...[
              const SizedBox(height: 8),
              const Text('部位（可多选）',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in kCheckinJointSiteOptions)
                    FilterChip(
                      label: Text(s),
                      selected: _jointSites.contains(s),
                      onSelected: (on) => _toggleJointSite(s, on),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            CheckinNumberField(
              label: '自定义关注项（JSON，可空）',
              controller: _customCtrl,
              numeric: false,
              hintText: '[{"label":"…","value":"…"}]',
              helperText: '留空表示不填；不是合法 JSON 数组时会被拦下。',
              onChanged: (v) => _onText('custom_items', _customCtrl, (t) => t),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      CheckinSectionCard(
        title: '体重与体温',
        trailing: Text('可选',
            style: TextStyle(fontSize: 11, color: context.ibd.textSecondary)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CheckinNumberField(
              label: '体重（kg，可空）',
              controller: _weightCtrl,
              hintText: '如 62.5',
              helperText: '没量过就留空，不会当成 0',
              onChanged: (v) =>
                  _onText('weight_kg', _weightCtrl, wellnessNumberFromText),
            ),
            const SizedBox(height: 12),
            CheckinNumberField(
              label: '体温（℃，可空）',
              controller: _feverCtrl,
              hintText: '如 37.2',
              helperText: '量程 35–42℃；>38℃ 会计入发作预警',
              onChanged: (v) =>
                  _onText('fever_c', _feverCtrl, wellnessNumberFromText),
            ),
            const SizedBox(height: 12),
            _TriState(
              title: '夜间症状',
              value: _draft.nocturnalSymptom == null
                  ? 0
                  : (_draft.nocturnalSymptom! ? 2 : 1),
              onChanged: (v) => setState(() =>
                  _draft.touch('nocturnal_symptom', v == 0 ? null : v == 2)),
            ),
            const SizedBox(height: 12),
            _TriState(
              title: '今日急性加重',
              value: _draft.flareFlag == null ? 0 : (_draft.flareFlag! ? 2 : 1),
              onChanged: (v) => setState(
                  () => _draft.touch('flare_flag', v == 0 ? null : v == 2)),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      CheckinSectionCard(
        title: '睡眠与压力',
        trailing: Text('可选',
            style: TextStyle(fontSize: 11, color: context.ibd.textSecondary)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CheckinSliderTile(
              label: '睡眠时长',
              value: _draft.sleepHours ?? 8,
              valueLabel: '${(_draft.sleepHours ?? 8).toStringAsFixed(1)} 小时',
              max: 12,
              divisions: 24,
              onChanged: (v) => setState(() {
                final rounded = (v * 2).round() / 2;
                _draft.touch('sleep_hours', rounded);
              }),
            ),
            const SizedBox(height: 8),
            const Text('睡眠质量',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
            const SizedBox(height: 8),
            CheckinScoreChips(
              value: _draft.sleepQuality,
              onChanged: (q) => setState(() => _draft.touch('sleep_quality', q)),
            ),
            CheckinSwitchRow(
              label: '入睡困难',
              hint: '躺下后较难睡着',
              value: _draft.sleepInsomnia ?? false,
              onChanged: (v) =>
                  setState(() => _draft.touch('sleep_insomnia', v)),
            ),
            CheckinStepperTile(
              label: '夜间醒来',
              value: _draft.nightWakes ?? 0,
              onChanged: (v) => setState(() => _draft.touch('night_wakes', v)),
            ),
            const SizedBox(height: 8),
            CheckinSliderTile(
              label: '压力水平',
              value: (_draft.stressLevel ?? 5).toDouble(),
              valueLabel: '压力水平 ${_draft.stressLevel ?? 5} / 10',
              min: 1,
              max: 10,
              divisions: 9,
              onChanged: (v) =>
                  setState(() => _draft.touch('stress_level', v.round())),
            ),
            const SizedBox(height: 8),
            const Text('压力来源',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
            const SizedBox(height: 8),
            CheckinChoiceRow(
              choices: const [
                CheckinChoice('工作', '工作'),
                CheckinChoice('家庭', '家庭'),
                CheckinChoice('疾病', '疾病'),
                CheckinChoice('其他', '其他'),
              ],
              value: _draft.stressSource,
              onChanged: (v) => setState(() => _draft.touch(
                  'stress_source', _draft.stressSource == v ? null : v)),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      CheckinSectionCard(
        title: '整体感受',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('和昨天比，今天整体怎么样？选一个最接近的。',
                style: TextStyle(fontSize: 12, color: context.ibd.textSecondary)),
            const SizedBox(height: 10),
            CheckinChoiceRow(
              choices: kCheckinFeelingChoices,
              value: _draft.overallFeeling,
              onChanged: (v) => setState(() => _draft.touch('overall_feeling', v)),
            ),
          ],
        ),
      ),
    ];
  }
}

class _TriState extends StatelessWidget {
  const _TriState(
      {required this.title, required this.value, required this.onChanged});

  final String title;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 0, label: Text('未记录')),
            ButtonSegment(value: 1, label: Text('无')),
            ButtonSegment(value: 2, label: Text('有')),
          ],
          selected: {value},
          onSelectionChanged: (s) => onChanged(s.first),
        ),
      ],
    );
  }
}
