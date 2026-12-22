import 'package:flutter/material.dart';

import '../../core/records/nutrition_facts.dart';
import '../../core/records/record_entities.dart';
import '../../core/records/record_repositories.dart';
import '../../core/ui/record_actions.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';

/// V13-33：营养状态记录页（PRD §2.9）。
///
/// 只记体重、身高、特殊饮食起止与备注。BMI 由身高体重派生，界面上只读展示，
/// 没有任何输入框；缺身高就留空，不估算。
/// 营养相关检验不在这里录入（白蛋白、前白蛋白、铁蛋白等只在「检验」里）。
class NutritionPage extends StatefulWidget {
  const NutritionPage({super.key, this.repo});

  final NutritionRepository? repo;

  @override
  State<NutritionPage> createState() => _NutritionPageState();
}

class _NutritionPageState extends State<NutritionPage> {
  late final NutritionRepository _repo = widget.repo ?? NutritionRepository();

  List<Map<String, dynamic>> _rows = const [];
  bool _loading = true;
  String? _note;
  final _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await _repo.listAll();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _note = '读取营养记录失败：${ibdErrorMessage(e)}';
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _visible => [
        for (final r in _rows)
          if (recordMatchesQuery(r, _query)) r
      ];

  void _clearQuery() {
    _search.clear();
    setState(() => _query = '');
  }

  Future<void> _add() async {
    final draft = await showDialog<NutritionDraft>(
      context: context,
      builder: (_) => const _NutritionDialog(),
    );
    if (draft == null) return;
    if (!mounted) return;
    await runRecordMutation(
      context,
      action: () => _repo.insert(
        date: draft.date,
        weightKg: draft.weightKg,
        heightCm: draft.heightCm,
        specialDiet: draft.specialDiet,
        dietStart: draft.dietStart,
        dietEnd: draft.dietEnd,
        note: draft.note,
      ),
      successMessage: () => '已记录 ${draft.date} 的体重与身高，BMI 已按身高体重算好',
      onChanged: _load,
    );
  }

  /// P1-4：编辑既有营养记录，复用新增弹窗（[initial] 回填）。
  ///
  /// BMI 是派生列：改体重/身高后必须一起重算，所以走 `update()` 而不是直接改。
  Future<void> _edit(Map<String, dynamic> row) async {
    final id = '${row['id']}';
    final draft = await showDialog<NutritionDraft>(
      context: context,
      builder: (_) => _NutritionDialog(initial: row),
    );
    if (draft == null) return;
    if (!mounted) return;
    await runRecordMutation(
      context,
      action: () => _repo.update(
        id: id,
        date: draft.date,
        weightKg: draft.weightKg,
        heightCm: draft.heightCm,
        specialDiet: draft.specialDiet,
        dietStart: draft.dietStart,
        dietEnd: draft.dietEnd,
        note: draft.note,
      ),
      successMessage: () => '已更新这条营养记录',
      onChanged: _load,
    );
  }

  /// P2-B：删除走统一确认 + 5 秒撤销。
  Future<void> _delete(Map<String, dynamic> row) => deleteRecordWithUndo(
        context,
        label: '营养记录',
        detail: nutritionFactLine(row),
        delete: () => _repo.deleteById('${row['id']}'),
        restore: _repo.restoreRow,
        onChanged: _load,
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(title: const Text('营养状态')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  kNutritionBmiNote,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: context.ibd.textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  kNutritionDerivedNote,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: context.ibd.textSecondary,
                  ),
                ),
                if (_note != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _note!,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: context.ibd.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                RecordSearchField(
                  controller: _search,
                  hintText: '搜索日期、体重、饮食或备注',
                  onChanged: (v) => setState(() => _query = v),
                ),
              ],
            ),
          ),
          Expanded(child: _body(context)),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _add,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('记录一次体重'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_rows.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.monitor_weight_outlined,
                size: 40,
                color: context.ibd.textSecondary,
              ),
              const SizedBox(height: 12),
              Text(
                '暂无营养记录。\n记下体重和身高，BMI 会自动算出来；没有量的项就留空。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: context.ibd.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }
    final rows = _visible;
    // P2-C 硬约束 7：有数据但搜不到 ≠ 没数据。
    if (rows.isEmpty) {
      return RecordNoMatchView(query: _query, onClear: _clearQuery);
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      itemCount: rows.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) => _NutritionCard(
        row: rows[i],
        onEdit: () => _edit(rows[i]),
        onDelete: () => _delete(rows[i]),
      ),
    );
  }
}

class _NutritionCard extends StatelessWidget {
  const _NutritionCard({
    required this.row,
    required this.onEdit,
    required this.onDelete,
  });

  final Map<String, dynamic> row;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final note = '${row['note'] ?? ''}'.trim();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.ibd.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.ibd.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  nutritionFactLine(row),
                  style: const TextStyle(fontSize: 13.5, height: 1.55),
                ),
              ),
              RecordActionsMenu(onEdit: onEdit, onDelete: onDelete),
            ],
          ),
          if (note.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '备注：$note',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: context.ibd.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class NutritionDraft {
  const NutritionDraft({
    required this.date,
    this.weightKg,
    this.heightCm,
    this.specialDiet,
    this.dietStart,
    this.dietEnd,
    this.note,
  });

  final String date;
  final double? weightKg;
  final double? heightCm;
  final String? specialDiet;
  final String? dietStart;
  final String? dietEnd;
  final String? note;
}

class _NutritionDialog extends StatefulWidget {
  const _NutritionDialog({this.initial});

  /// 编辑时传入被编辑行；null 表示新增。
  final Map<String, dynamic>? initial;

  @override
  State<_NutritionDialog> createState() => _NutritionDialogState();
}

class _NutritionDialogState extends State<_NutritionDialog> {
  late final _date = TextEditingController(
    text: widget.initial == null
        ? _today()
        : recordRowText(widget.initial!, 'record_date'),
  );
  late final _weight = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'weight_kg'),
  );
  late final _height = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'height_cm'),
  );
  late final _diet = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'special_diet'),
  );
  late final _dietStart = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'diet_start'),
  );
  late final _dietEnd = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'diet_end'),
  );
  late final _note = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'note'),
  );
  String? _error;

  bool get _editing => widget.initial != null;

  static String _today() {
    final now = DateTime.now();
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '${now.year}-$m-$d';
  }

  @override
  void initState() {
    super.initState();
    _weight.addListener(_recompute);
    _height.addListener(_recompute);
  }

  @override
  void dispose() {
    _weight.removeListener(_recompute);
    _height.removeListener(_recompute);
    _date.dispose();
    _weight.dispose();
    _height.dispose();
    _diet.dispose();
    _dietStart.dispose();
    _dietEnd.dispose();
    _note.dispose();
    super.dispose();
  }

  double? get _weightKg => double.tryParse(_weight.text.trim());

  double? get _heightCm => double.tryParse(_height.text.trim());

  void _recompute() => setState(() {});

  Future<void> _pickDate(TextEditingController ctrl, String help) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(1970),
      lastDate: DateTime(now.year + 1, 12, 31),
      helpText: help,
    );
    if (picked == null) return;
    final m = picked.month.toString().padLeft(2, '0');
    final d = picked.day.toString().padLeft(2, '0');
    setState(() => ctrl.text = '${picked.year}-$m-$d');
  }

  void _submit() {
    final weight = _weightKg;
    final height = _heightCm;
    final issue = nutritionDraftIssue(
      date: _date.text,
      weightKg: weight,
      heightCm: height,
      dietStart: _dietStart.text,
      dietEnd: _dietEnd.text,
    );
    if (issue != null) {
      setState(() => _error = issue);
      return;
    }
    Navigator.of(context).pop(
      NutritionDraft(
        date: _date.text.trim(),
        weightKg: weight,
        heightCm: height,
        specialDiet: _diet.text,
        dietStart: _dietStart.text,
        dietEnd: _dietEnd.text,
        note: _note.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bmi = bmiFrom(weightKg: _weightKg, heightCm: _heightCm);
    return AlertDialog(
      title: Text(
        recordEditorTitle(
          addTitle: '记录体重与身高',
          editing: _editing,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _date,
              decoration: InputDecoration(
                labelText: '日期（yyyy-MM-dd）',
                suffixIcon: IconButton(
                  tooltip: '选择日期',
                  onPressed: () => _pickDate(_date, '选择记录日期'),
                  icon: const Icon(Icons.calendar_today_outlined, size: 18),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _weight,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: '体重（kg，可空）',
                helperText: '没量就留空，不会当成 0',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _height,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: '身高（cm，可空）',
                helperText: '缺身高时 BMI 留空，不做估算',
              ),
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: context.ibd.brandInk.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'BMI：${bmiDisplay(bmi)}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: context.ibd.brandInk,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '自动按身高体重算出，不能手改。',
                    style: TextStyle(
                      fontSize: 11,
                      color: context.ibd.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _diet,
              decoration: const InputDecoration(
                labelText: '特殊饮食（可选）',
                hintText: '例如：低渣饮食、无麸质饮食',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _dietStart,
              decoration: InputDecoration(
                labelText: '饮食开始（yyyy-MM-dd，可选）',
                suffixIcon: IconButton(
                  tooltip: '选择开始日期',
                  onPressed: () => _pickDate(_dietStart, '选择饮食开始日期'),
                  icon: const Icon(Icons.calendar_today_outlined, size: 18),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _dietEnd,
              decoration: InputDecoration(
                labelText: '饮食结束（yyyy-MM-dd，可选）',
                helperText: '还在进行就留空',
                suffixIcon: IconButton(
                  tooltip: '选择结束日期',
                  onPressed: () => _pickDate(_dietEnd, '选择饮食结束日期'),
                  icon: const Icon(Icons.calendar_today_outlined, size: 18),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              maxLines: 2,
              decoration: const InputDecoration(labelText: '备注（可选）'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存营养记录')),
      ],
    );
  }
}
