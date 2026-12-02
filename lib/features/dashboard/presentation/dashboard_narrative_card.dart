import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/glass_card.dart';
import '../application/dashboard_narrative.dart';

class DashboardNarrativeCard extends StatelessWidget {
  const DashboardNarrativeCard({
    super.key,
    required this.snapshot,
    this.overview,
  });

  final DashboardNarrativeSnapshot snapshot;
  final Widget? overview;

  @override
  Widget build(BuildContext context) {
    final weather = buildDashboardWeatherSummary(snapshot);
    final narrative = buildDashboardNarrative(snapshot);
    final theme = Theme.of(context);

    final details = ExpansionTile(
      key: const PageStorageKey('dashboard-spending-expansion'),
      title: const Text('소비 흐름'),
      subtitle: Text(weather.headline),
      childrenPadding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.md,
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      expandedAlignment: Alignment.centerLeft,
      children: [
        Text(weather.evidence, style: theme.textTheme.bodySmall),
        const SizedBox(height: AppSpacing.sm),
        Text(narrative.headline, style: theme.textTheme.titleSmall),
        Text(narrative.evidence, style: theme.textTheme.bodySmall),
      ],
    );
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (overview case final summary?) ...[
            summary,
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Divider(height: 1),
            ),
          ],
          details,
        ],
      ),
    );
  }
}
