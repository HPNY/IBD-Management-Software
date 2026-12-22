/// 预警规则表（PRD §2.11 / V13-36）：10 类规则的唯一口径 + 本机命中。
library;

import 'package:flutter/material.dart';

import '../../core/rules/warning_rules.dart';
import '../../core/ui/state_views.dart';

class WarningRulesPage extends StatefulWidget {
  const WarningRulesPage({super.key, this.loader});

  /// 测试可注入，避免在 widget 测试里打开真实数据库。
  final Future<WarningInputs> Function()? loader;

  @override
  State<WarningRulesPage> createState() => _WarningRulesPageState();
}

class _WarningRulesPageState extends State<WarningRulesPage> {
  List<WarningHit> _hits = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final inputs = widget.loader != null
          ? await widget.loader!()
          : await loadWarningInputs();
      if (!mounted) return;
      setState(() {
        _hits = evaluateWarningRules(inputs);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '读取规则命中失败：${ibdErrorMessage(e)}';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('预警规则表'),
        actions: [
          IconButton(
            tooltip: '重新评估',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                Card(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          warningHitSummary(_hits),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          '规则只提示、不给诊疗意见；命中依据都列在下面，可带去复诊。',
                          style: TextStyle(fontSize: 12),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 8),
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
                ),
                if (_hits.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const _SectionTitle('本机命中'),
                  for (final hit in _hits) _HitCard(hit: hit),
                ],
                const SizedBox(height: 14),
                const _SectionTitle('规则表（10 类）'),
                for (final rule in kWarningRules) _RuleCard(rule: rule),
                const SizedBox(height: 18),
                const Text(
                  '文案禁令：不写「建议 / 应该 / 必须」，不写「恶化 / 上升 / 加重」，不写「确诊 / 缓解」；只描述记录到的事实，并提示可在复诊时提及。',
                  style: TextStyle(fontSize: 12, height: 1.5),
                ),
              ],
            ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
}

class _HitCard extends StatelessWidget {
  const _HitCard({required this.hit});

  final WarningHit hit;

  @override
  Widget build(BuildContext context) {
    final color = switch (hit.level) {
      WarningLevel.alert => const Color(0xFFDC2626),
      WarningLevel.watch => const Color(0xFFD97706),
      WarningLevel.info => const Color(0xFF0F766E),
    };
    final levelLabel = switch (hit.level) {
      WarningLevel.alert => '优先看',
      WarningLevel.watch => '待核对',
      WarningLevel.info => '仅记录',
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    hit.label,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    levelLabel,
                    style: TextStyle(
                      fontSize: 11,
                      color: color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(hit.message),
            if (hit.evidence.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '依据：${hit.evidence}',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RuleCard extends StatelessWidget {
  const _RuleCard({required this.rule});

  final WarningRule rule;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${rule.no}. ${rule.title}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            _row('触发条件', rule.trigger, style),
            _row('数据源', rule.source, style),
            _row('输出', rule.output, style),
            _row('文案禁令', rule.forbidden, style),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value, TextStyle? style) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '$label：',
                style: (style ?? const TextStyle()).copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              TextSpan(text: value, style: style),
            ],
          ),
        ),
      );
}
