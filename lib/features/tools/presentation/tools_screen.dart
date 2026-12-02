import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_opacity.dart';
import '../../../app/theme/app_radius.dart';
import '../../../app/theme/app_sizes.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_scaffold.dart';
import '../../../shared/widgets/app_section_intro.dart';
import '../../../shared/widgets/app_utility_group.dart';

class ToolsScreen extends ConsumerWidget {
  const ToolsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppScaffold(
      title: '도구',
      body: ListView(
        key: const PageStorageKey('tools-scroll'),
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          const AppSectionIntro(title: '조회·분석'),
          const SizedBox(height: AppSpacing.sm),
          AppUtilityGroup(
            children: [
              _ToolsTile(
                icon: Icons.search_rounded,
                color: AppColors.primary,
                title: '거래 검색',
                onTap: () => context.push('/search'),
              ),
              _ToolsTile(
                icon: Icons.calendar_month_rounded,
                color: AppColors.primary,
                title: '달력',
                onTap: () => context.push('/calendar'),
              ),
              _ToolsTile(
                icon: Icons.bar_chart_rounded,
                color: AppColors.primary,
                title: '통계',
                onTap: () => context.push('/statistics'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          const AppSectionIntro(title: '계좌·예산'),
          const SizedBox(height: AppSpacing.sm),
          AppUtilityGroup(
            children: [
              _ToolsTile(
                icon: Icons.account_balance_wallet_outlined,
                color: AppColors.primary,
                title: '계좌 관리',
                onTap: () => context.push('/accounts'),
              ),
              _ToolsTile(
                icon: Icons.savings_outlined,
                color: AppColors.primary,
                title: '예산 관리',
                onTap: () => context.push('/budgets'),
              ),
              _ToolsTile(
                icon: Icons.event_repeat_rounded,
                color: AppColors.primary,
                title: '정기 거래',
                subtitle: '구독·월세 등 반복 지출 제안',
                onTap: () => context.push('/recurring-expenses'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          const AppSectionIntro(title: '알림·영수증'),
          const SizedBox(height: AppSpacing.sm),
          AppUtilityGroup(
            children: [
              _ToolsTile(
                icon: Icons.notifications_active_outlined,
                color: AppColors.income,
                title: '결제 알림 내역',
                onTap: () => context.push('/notification-history'),
              ),
              _ToolsTile(
                icon: Icons.document_scanner_outlined,
                color: AppColors.primary,
                title: '영수증 촬영',
                onTap: () => context.push('/ocr-capture'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── 개별 타일 ────────────────────────────────────────────────────────────────

class _ToolsTile extends StatelessWidget {
  const _ToolsTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.onTap,
    this.subtitle,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      leading: Container(
        width: AppSizes.avatarMD,
        height: AppSizes.avatarMD,
        decoration: BoxDecoration(
          color: color.withValues(alpha: AppOpacity.focused),
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: Icon(icon, color: color, size: AppSizes.iconMD),
      ),
      title: Text(
        title,
        style: theme.textTheme.bodyLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          : null,
      trailing: Icon(
        Icons.chevron_right_rounded,
        color: theme.colorScheme.outlineVariant,
      ),
      onTap: onTap,
    );
  }
}
