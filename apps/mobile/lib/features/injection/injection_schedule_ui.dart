import 'package:flutter/material.dart';

import '../../core/injection/injection_schedule.dart';
import '../../core/ui/theme.dart';

/// V13-20：下次注射卡（医嘱/预约优先）。
///
/// 只展示「下次注射」的权威来源与 8 周参考位移提示；
/// 不改写 planned_date，也不自动顺延后续计划。
class NextInjectionCard extends StatelessWidget {
  const NextInjectionCard({
    super.key,
    required this.next,
    this.onPick,
    this.onClear,
  });

  final NextInjection? next;
  final VoidCallback? onPick;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final n = next;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.ibd.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.ibd.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '下次注射（医嘱优先）',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
              if (n != null)
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(n.sourceLabel),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (n == null)
            Text(
              '还没有未完成的注射计划。生成排期后可在这里设置下次预约。',
              style: TextStyle(
                fontSize: 12,
                color: context.ibd.textSecondary,
              ),
            )
          else ...[
            Text(
              n.date,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              n.fromAppointment ? '以医生医嘱/预约为准，产品不改写医嘱。' : '未设预约，暂按 8 周计划日期推算。',
              style: TextStyle(
                fontSize: 12,
                color: context.ibd.textSecondary,
              ),
            ),
            if (n.referenceNote != null) ...[
              const SizedBox(height: 6),
              Text(
                n.referenceNote!,
                style: TextStyle(
                  fontSize: 12,
                  color: context.ibd.warning,
                ),
              ),
            ],
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              FilledButton.icon(
                onPressed: onPick,
                icon: const Icon(Icons.event_available_rounded),
                label: Text(
                  n == null || !n.fromAppointment ? '设置下次预约' : '修改下次预约',
                ),
              ),
              if (n != null && n.fromAppointment) ...[
                const SizedBox(width: 8),
                TextButton(
                  onPressed: onClear,
                  child: const Text('清除预约'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// 完成注射时用户可补录的内容（偏差理由/备注均为选填）。
class InjectionCompletionInput {
  const InjectionCompletionInput({
    required this.actual,
    required this.reason,
    required this.note,
  });

  final DateTime actual;
  final String reason;
  final String note;
}

/// 完成注射对话框：显示计划/预约日期、实际日期与偏差天数。
///
/// 偏差 ≥1 天时提示可补理由，但**不阻断保存**；偏差天数只读，不可手改。
Future<InjectionCompletionInput?> showCompleteInjectionDialog(
  BuildContext context, {
  required String planned,
  required String appointment,
}) {
  var actual = DateTime.now();
  var reason = '';
  final noteCtrl = TextEditingController();

  return showDialog<InjectionCompletionInput>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) {
        final days = deviationDaysBetween(
          plannedDate: planned,
          appointmentDate: appointment,
          actualDate: isoDay(actual),
        );
        final showReason = days != null && days.abs() >= 1;
        return AlertDialog(
          title: const Text('记录这次注射'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '计划 $planned${appointment.isEmpty ? '' : ' · 预约 $appointment'}',
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(child: Text('实际日期 ${isoDay(actual)}')),
                    TextButton(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: actual,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2030),
                          helpText: '选择实际注射日期',
                        );
                        if (picked != null) {
                          setDlg(() => actual = picked);
                        }
                      },
                      child: const Text('改日期'),
                    ),
                  ],
                ),
                Text(
                  '偏差：${deviationLabel(days)}',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: days == null || days == 0
                        ? context.ibd.textSecondary
                        : context.ibd.warning,
                  ),
                ),
                if (showReason) ...[
                  const SizedBox(height: 8),
                  Text(
                    '相差 ${days.abs()} 天：可补一句理由（选填，不影响保存，也不改医嘱）。',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.ibd.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: reason,
                    decoration: const InputDecoration(
                      labelText: '偏差原因（选填）',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('不填'),
                      ),
                      for (final r in kDeviationReasons)
                        DropdownMenuItem(
                          value: r.code,
                          child: Text(r.label),
                        ),
                    ],
                    onChanged: (v) => setDlg(() => reason = v ?? ''),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: '备注（选填）',
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                ctx,
                InjectionCompletionInput(
                  actual: actual,
                  reason: reason,
                  note: noteCtrl.text,
                ),
              ),
              child: const Text('保存'),
            ),
          ],
        );
      },
    ),
  );
}

const String _zero = '0';

String _pad2(int n) {
  final s = n.toString();
  return s.length >= 2 ? s : _zero + s;
}

/// 本地 ISO 日期（yyyy-MM-dd）。
String isoDay(DateTime d) =>
    '${d.year.toString().padLeft(4, _zero)}-${_pad2(d.month)}-${_pad2(d.day)}';
