import 'package:flutter/material.dart';

import 'theme.dart';

/// T7：非诊断/非治疗声明（约束 §6：合规文案明确"非诊断、非治疗建议"）。
///
/// 置于 `copy_policy.dart` 中 `kInterpretationPages` 清单所列页面底部常驻可见
/// （唯一事实源，当前 6 页：活动度详情、用药回顾、预警、AI/规则、食物/排便、就诊摘要）。
const kNonMedicalDisclaimer = '本页内容为自我管理记录与统计观察，非诊断、非治疗建议；'
    '用药、复查与治疗决策请遵医嘱';

/// 产品边界（V13-01，逐字回指 PRD §1.5 三边界）。
/// 三边界＝只记录、只提醒、只描述趋势；不写诊断结论、不写治疗建议、
/// 不自动改写医嘱。`kInterpretationPages` 清单内的必挂页面统一经 DisclaimerFooter
/// 展示，避免各页各写一套。
const kBoundaryRef = '产品边界（PRD §1.5）：只记录、只提醒、只描述趋势；'
    '不写诊断结论、不写治疗建议、不自动改写医嘱';

class DisclaimerFooter extends StatelessWidget {
  const DisclaimerFooter({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
      child: Column(
        children: [
          Text(
            kNonMedicalDisclaimer,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: context.ibd.textSecondary),
          ),
          const SizedBox(height: 6),
          Text(
            kBoundaryRef,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.4,
              color: context.ibd.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
