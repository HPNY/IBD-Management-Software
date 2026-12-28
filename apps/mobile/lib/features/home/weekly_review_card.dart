import 'package:flutter/material.dart';

import '../../core/engagement/weekly_review.dart';
import '../../core/ui/cards.dart';
import '../../core/ui/theme.dart';

/// G1 MVP-3：每周回顾卡（只展示事实，空态明确，不做评分式评判）。
class WeeklyReviewCard extends StatelessWidget {
  const WeeklyReviewCard({super.key, required this.review, this.onBackfill});

  final WeeklyReview review;

  /// 漏记时可点「去补录」进入补录页；为空则不显示该入口。
  final VoidCallback? onBackfill;

  @override
  Widget build(BuildContext context) {
    final secondary = context.ibd.textSecondary;
    final primary = context.ibd.textPrimary;
    return Padding(
      key: const ValueKey('g1_weekly_review'),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
      child: IbdCard(
        radius: 20,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.insights_rounded,
                    size: 18, color: context.ibd.brandInk),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('本周回顾',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: primary)),
                ),
                Text('周一至周日 · 仅本机',
                    style: TextStyle(fontSize: 11, color: secondary)),
              ],
            ),
            const SizedBox(height: 8),
            Text(review.headline,
                key: const ValueKey('g1_weekly_headline'),
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w700, color: primary)),
            if (!review.hasData) ...[
              const SizedBox(height: 4),
              Text('本周暂无记录。记下今天，这里会按事实展示本周的记录。',
                  style:
                      TextStyle(fontSize: 13, height: 1.4, color: secondary)),
            ] else if (review.facts.isEmpty) ...[
              const SizedBox(height: 4),
              Text('本周的记录里还没有腹痛、排便等核心数据。',
                  style:
                      TextStyle(fontSize: 13, height: 1.4, color: secondary)),
            ] else ...[
              const SizedBox(height: 8),
              for (final f in review.facts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${f.label}：${f.value}',
                          style: TextStyle(
                              fontSize: 13.5, height: 1.35, color: primary)),
                      if (f.comparison != null)
                        Padding(
                          padding: const EdgeInsets.only(left: 12, top: 1),
                          child: Text(f.comparison!,
                              style: TextStyle(fontSize: 12, color: secondary)),
                        ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 6),
            Divider(height: 1, color: context.ibd.divider),
            const SizedBox(height: 10),
            Text('下次注射 · ${review.nextInjectionLabel ?? '暂无计划'}',
                key: const ValueKey('g1_weekly_next_injection'),
                style: TextStyle(fontSize: 13.5, color: primary)),
            const SizedBox(height: 4),
            Text('下次复查 · ${review.nextRecheckLabel ?? '暂无安排'}',
                key: const ValueKey('g1_weekly_next_recheck'),
                style: TextStyle(fontSize: 13.5, color: primary)),
            if (review.missedHint != null) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(review.missedHint!,
                        key: const ValueKey('g1_weekly_missed_hint'),
                        style: TextStyle(
                            fontSize: 12.5, height: 1.35, color: secondary)),
                  ),
                  if (onBackfill != null)
                    TextButton(
                      key: const ValueKey('g1_weekly_backfill'),
                      onPressed: onBackfill,
                      child: const Text('去补录'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
