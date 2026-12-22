import 'package:flutter/material.dart';

import '../../../core/ui/cards.dart';
import '../../../core/ui/theme.dart';

/// P1-2：打卡 9 个数据分区的**共用控件**。
///
/// 打卡页与补录页渲染同一套控件：视觉（[IbdCard] / [IbdChoiceChip] /
/// [IbdScoreChip]）与分区标题文案逐字一致，避免两份 UI 各自漂移。
/// 这里**不含任何仓储调用**——纯 `(当前值, 回调)` 的展示控件。

/// Bristol 粪便量表 7 型（文案与打卡页逐字一致）。
const List<(int, String)> kCheckinBristolOptions = [
  (1, '分离的硬球，像坚果，很难排出'),
  (2, '香肠状但表面凹凸、有硬块'),
  (3, '香肠状，表面有裂纹'),
  (4, '香肠状或蛇状，光滑柔软（较理想）'),
  (5, '软团状，边缘清楚，容易排出'),
  (6, '糊状或水样，边缘糊化'),
  (7, '完全水样，无固体'),
];

const List<String> kCheckinJointSiteOptions = ['膝', '踝', '手', '肘', '背', '其他'];

const List<String> kCheckinStressSources = ['工作', '家庭', '疾病', '其他'];

/// 选项强调色（与打卡页 `IbdChoiceChip(color: ...)` 的用法一致）。
enum CheckinTone { brand, success, warning, danger }

Color checkinToneColor(BuildContext context, CheckinTone tone) {
  switch (tone) {
    case CheckinTone.success:
      return context.ibd.success;
    case CheckinTone.warning:
      return context.ibd.warning;
    case CheckinTone.danger:
      return context.ibd.danger;
    case CheckinTone.brand:
      return context.ibd.brandInk;
  }
}

class CheckinChoice {
  const CheckinChoice(this.value, this.label, [this.tone = CheckinTone.brand]);

  final String value;
  final String label;
  final CheckinTone tone;
}

/// 便血档位（与打卡页一致）。
const List<CheckinChoice> kCheckinBloodChoices = [
  CheckinChoice('none', '无', CheckinTone.success),
  CheckinChoice('trace', '擦拭有', CheckinTone.warning),
  CheckinChoice('obvious', '明显', CheckinTone.danger),
];

/// 整体感受（与打卡页一致）。
const List<CheckinChoice> kCheckinFeelingChoices = [
  CheckinChoice('worse', '比昨天差', CheckinTone.danger),
  CheckinChoice('same', '差不多', CheckinTone.warning),
  CheckinChoice('better', '比昨天好', CheckinTone.success),
];

/// 分区卡片：标题 + 右侧状态 + 内容。
class CheckinSectionCard extends StatelessWidget {
  const CheckinSectionCard({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
  });

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return IbdCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: context.ibd.textPrimary,
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// 开关行（与打卡页 `_SwitchRow` 同款）。
class CheckinSwitchRow extends StatelessWidget {
  const CheckinSwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    // 卡片是 DecoratedBox，ListTile 需要自己的 Material 才能画水波纹
    return Material(
      type: MaterialType.transparency,
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: hint == null
            ? null
            : Text(hint!, style: const TextStyle(fontSize: 12)),
        value: value,
        activeThumbColor: context.ibd.brandInk,
        onChanged: onChanged,
      ),
    );
  }
}

/// 数字输入（体重 / 体温 / 自定义关注项）。
class CheckinNumberField extends StatelessWidget {
  const CheckinNumberField({
    super.key,
    required this.label,
    required this.controller,
    required this.onChanged,
    this.hintText,
    this.helperText,
    this.numeric = true,
  });

  final String label;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String? hintText;
  final String? helperText;
  final bool numeric;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.multiline,
      decoration: InputDecoration(
        labelText: label,
        hintText: hintText,
        helperText: helperText,
        border: const OutlineInputBorder(),
      ),
      onChanged: onChanged,
    );
  }
}

/// 滑杆行：左侧标题、右侧当前值，下方滑杆。
class CheckinSliderTile extends StatelessWidget {
  const CheckinSliderTile({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.valueLabel,
    this.min = 0,
    this.max = 10,
    this.divisions,
    this.hint,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final String valueLabel;
  final double min;
  final double max;
  final int? divisions;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
            Text(
              valueLabel,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 18,
                color: context.ibd.brandInk,
              ),
            ),
          ],
        ),
        if (hint != null) ...[
          const SizedBox(height: 4),
          Text(hint!, style: TextStyle(fontSize: 12, color: context.ibd.textSecondary)),
        ],
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: context.ibd.brandInk,
            thumbColor: context.ibd.brandInk,
            inactiveTrackColor: context.ibd.divider,
            trackHeight: 6,
          ),
          child: Semantics(
            container: false,
            label: label,
            child: Slider(
              value: value,
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}

/// 单选行（便血 / 整体感受）。
class CheckinChoiceRow extends StatelessWidget {
  const CheckinChoiceRow({
    super.key,
    required this.choices,
    required this.value,
    required this.onChanged,
  });

  final List<CheckinChoice> choices;
  final String? value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < choices.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          IbdChoiceChip(
            expanded: true,
            label: choices[i].label,
            selected: value == choices[i].value,
            color: checkinToneColor(context, choices[i].tone),
            onTap: () => onChanged(choices[i].value),
          ),
        ],
      ],
    );
  }
}

/// 加减计数器（夜间醒来次数）。
class CheckinStepperTile extends StatelessWidget {
  const CheckinStepperTile({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 10,
    this.unit = '次',
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;
  final int min;
  final int max;
  final String unit;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text('$value $unit', style: TextStyle(fontSize: 12, color: context.ibd.textSecondary)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: '减少$label',
            onPressed: value > min ? () => onChanged(value - 1) : null,
            icon: const Icon(Icons.remove_rounded),
          ),
          IconButton(
            tooltip: '增加$label',
            onPressed: value < max ? () => onChanged(value + 1) : null,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
    );
  }
}

/// 1–5 分刻度（睡眠质量）。
class CheckinScoreChips extends StatelessWidget {
  const CheckinScoreChips({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 1,
    this.max = 5,
  });

  final int? value;
  final ValueChanged<int> onChanged;
  final int min;
  final int max;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var q = min; q <= max; q++)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IbdScoreChip(
              score: q,
              selected: value == q,
              onTap: () => onChanged(q),
            ),
          ),
      ],
    );
  }
}

/// Bristol 7 型选择器（与打卡页同款：整行卡片，4 型标「理想」）。
class CheckinBristolPicker extends StatelessWidget {
  const CheckinBristolPicker({super.key, required this.value, required this.onChanged});

  final int? value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (type, label) in kCheckinBristolOptions)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _BristolRow(
              type: type,
              label: label,
              selected: type == value,
              onTap: () => onChanged(type),
            ),
          ),
      ],
    );
  }
}

class _BristolRow extends StatelessWidget {
  const _BristolRow({
    required this.type,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final int type;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ideal = type == 4;
    return Semantics(
      button: true,
      selected: selected,
      label: '$type 型，$label${ideal ? '，理想型' : ''}',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: selected
                ? context.ibd.brandInk
                : (ideal ? context.ibd.brandSoft : context.ibd.surface),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? context.ibd.brandInk : context.ibd.divider,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Text(
                '$type',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: selected ? context.ibd.onBrand : context.ibd.textPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.3,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? context.ibd.onBrand : context.ibd.textPrimary,
                  ),
                ),
              ),
              if (ideal && !selected)
                Text(
                  '理想',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: context.ibd.brandInk,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 腹痛程度提示文案（与打卡页 `_painHint` 逐字一致）。
String checkinPainHint(double v) {
  if (v <= 1) return '几乎没有腹痛';
  if (v <= 3) return '轻微，可正常活动';
  if (v <= 6) return '中等，有点难受但能忍';
  if (v <= 8) return '较重，影响活动或食欲';
  return '剧烈，请尽快联系医生评估';
}

Color checkinPainColor(BuildContext context, double v) {
  if (v <= 3) return context.ibd.success;
  if (v <= 6) return context.ibd.warning;
  return context.ibd.danger;
}
