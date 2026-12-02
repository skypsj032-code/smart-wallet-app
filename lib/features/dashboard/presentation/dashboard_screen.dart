import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_mood.dart';
import '../../../app/theme/app_opacity.dart';
import '../../../app/theme/app_radius.dart';
import '../../../app/theme/app_sizes.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/providers/database_providers.dart';
import '../../../shared/utils/currency_formatter.dart';
import '../../../shared/widgets/app_scaffold.dart';
import '../../../shared/widgets/glass_card.dart';
import '../../calendar/application/calendar_provider.dart';
import '../../recurring_expenses/application/recurring_transaction_suggestion.dart';
import '../../transactions/application/quick_entry_exit_coordinator.dart';
import '../../transactions/application/quick_entry_form_provider.dart';
import '../../statistics/application/statistics_provider.dart';
import '../../recurring_expenses/application/recurring_expense_service.dart';
import '../application/dashboard_narrative.dart';
import '../application/dashboard_summary_provider.dart';
import '../application/recurring_transaction_suggestion_provider.dart';
import '../application/wealth_hero_motion.dart'
    show totalActiveAccountBalanceProvider;
import 'dashboard_home_links_card.dart';
import 'dashboard_narrative_card.dart';
import 'detected_recurring_spend_section.dart';
import 'recurring_transaction_suggestion_card.dart';
import 'upcoming_recurring_transactions_card.dart';

final dashboardPendingNotificationCountProvider = StreamProvider<int>((ref) {
  return ref.watch(appDatabaseProvider).watchNotificationHistories().map(
        (histories) =>
            histories.where((item) => item.status == 'pending').length,
      );
});

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key, this.showNotificationFeatures = true});

  final bool showNotificationFeatures;

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen>
    with WidgetsBindingObserver {
  Timer? _midnightTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refreshDateAndScheduleTimer();
    });
  }

  void _refreshDateAndScheduleTimer() {
    final now = ref.read(dashboardNowProvider)();
    final date = DateTime(now.year, now.month, now.day);
    if (ref.read(dashboardDateProvider) != date) {
      ref.read(dashboardDateProvider.notifier).state = date;
    }
    _midnightTimer?.cancel();
    final nextMidnight = DateTime(now.year, now.month, now.day + 1);
    _midnightTimer = Timer(
      nextMidnight.difference(now) + const Duration(milliseconds: 50),
      () {
        if (mounted) _refreshDateAndScheduleTimer();
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _refreshDateAndScheduleTimer();
    }
  }

  @override
  void dispose() {
    _midnightTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final summaryAsync = ref.watch(dashboardSummaryProvider);
    final month = ref.watch(dashboardDateProvider).month;
    final totalBalanceAsync = ref.watch(totalActiveAccountBalanceProvider);
    final recurringAsync = ref.watch(activeRecurringExpensesProvider);
    final recurringSuggestionAsync =
        ref.watch(recurringTransactionSuggestionProvider);
    final calendarSummaryAsync = ref.watch(calendarHomeSummaryProvider);
    final calendarPreviewAsync = ref.watch(calendarHomeMonthPreviewProvider);
    final statisticsPreviewAsync = ref.watch(statisticsHomePreviewProvider);
    final AsyncValue<int> pendingNotifications = widget.showNotificationFeatures
        ? ref.watch(dashboardPendingNotificationCountProvider)
        : const AsyncData(0);

    return AppScaffold(
      hideAppBar: true,
      title: '홈',
      body: summaryAsync.when(
        data: (summary) {
          return CustomScrollView(
            key: const PageStorageKey('dashboard-scroll'),
            slivers: [
              SliverLayoutBuilder(
                builder: (context, constraints) => PinnedHeaderSliver(
                  child: _RecordedBalance(
                    amount: totalBalanceAsync.valueOrNull,
                    // Cover transactions as they start to pass behind the balance.
                    backgroundOpacity:
                        (constraints.scrollOffset / AppSpacing.md)
                            .clamp(0.0, 1.0),
                  ),
                ),
              ),
              _SpendingWeather(snapshot: summary.narrative, month: month),
              SliverToBoxAdapter(
                child: DashboardNarrativeCard(
                  key: const PageStorageKey('dashboard-spending-details'),
                  snapshot: summary.narrative,
                  overview: _MonthlySpending(summary: summary),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.md)),
              SliverToBoxAdapter(
                child: _RecentTransactionsSection(
                  transactions: summary.recentTransactions,
                  onOpenTimeline: () => context.go('/timeline'),
                  onEdit: (transaction) async {
                    if (!await confirmReplacingQuickEntryDraft(context, ref,
                            continueLabel: '거래 열기') ||
                        !context.mounted) return;
                    ref
                        .read(quickEntryFormProvider.notifier)
                        .loadTransaction(transaction);
                    context.push('/quick-entry');
                  },
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.md)),
              if (widget.showNotificationFeatures) ...[
                SliverToBoxAdapter(
                  child: _NotificationHistoryEntry(
                    pendingCount: pendingNotifications,
                    onOpen: () => context.push('/notification-history'),
                  ),
                ),
                const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.md)),
              ],
              const SliverToBoxAdapter(child: DetectedRecurringSpendSection()),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.md)),
              SliverToBoxAdapter(
                child: DashboardHomeLinksCard(
                  onOpenCalendar: () => context.push('/calendar'),
                  onOpenStatistics: () => context.push('/statistics'),
                  calendarSummary: calendarSummaryAsync.valueOrNull,
                  calendarMonthPreview: calendarPreviewAsync.valueOrNull,
                  monthIncome: summary.monthIncome,
                  monthExpense: summary.monthExpense,
                  topExpenseCategories:
                      statisticsPreviewAsync.valueOrNull ?? const [],
                  topExpenseCategoryLabel:
                      summary.narrative.topExpenseCategoryLabel,
                ),
              ),
              if (recurringSuggestionAsync.valueOrNull
                  case final suggestion?) ...[
                const SliverToBoxAdapter(
                  child: SizedBox(height: AppSpacing.md),
                ),
                SliverToBoxAdapter(
                  child: RecurringTransactionSuggestionCard(
                    suggestion: suggestion,
                    onCreate: () => _createRecurringSuggestion(
                      ref,
                      suggestion,
                    ),
                    onDismiss: () => _dismissRecurringSuggestion(
                      ref,
                      suggestion,
                    ),
                  ),
                ),
              ],
              if (recurringAsync.valueOrNull?.isNotEmpty == true) ...[
                const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.md)),
                SliverToBoxAdapter(
                  child: UpcomingRecurringTransactionsCard(
                    items: recurringAsync.valueOrNull!,
                  ),
                ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.md)),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Text('요약을 불러오지 못했어요.\n$error'),
          ),
        ),
      ),
    );
  }

  Future<void> _createRecurringSuggestion(
    WidgetRef ref,
    RecurringTransactionSuggestion suggestion,
  ) async {
    await ref
        .read(recurringExpenseServiceProvider)
        .createTransactionFromSuggestion(
          recurringId: suggestion.transaction.localId,
          today: DateTime.now(),
        );
  }

  Future<void> _dismissRecurringSuggestion(
    WidgetRef ref,
    RecurringTransactionSuggestion suggestion,
  ) async {
    await ref.read(recurringExpenseServiceProvider).dismissSuggestion(
          recurringId: suggestion.transaction.localId,
          cycleKey: suggestion.cycleKey,
        );
  }
}

class _NotificationHistoryEntry extends StatelessWidget {
  const _NotificationHistoryEntry({
    required this.pendingCount,
    required this.onOpen,
  });

  final AsyncValue<int> pendingCount;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final description = pendingCount.when(
      data: (count) => '확인 대기 $count건',
      loading: () => '알림 내역을 불러오는 중이에요',
      error: (_, __) => '알림 내역을 열어 확인해 주세요',
    );

    return Semantics(
      key: const Key('dashboard-open-notification-history'),
      button: true,
      label: '알림 수신 이력. $description.',
      onTap: onOpen,
      excludeSemantics: true,
      child: GlassCard(
        blur: 16,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onOpen,
            borderRadius: BorderRadius.circular(AppRadius.xxl),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  Icon(Icons.notifications_outlined,
                      color: theme.colorScheme.primary),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '알림 수신 이력',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          description,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RecordedBalance extends StatelessWidget {
  const _RecordedBalance({
    required this.amount,
    required this.backgroundOpacity,
  });

  final int? amount;
  final double backgroundOpacity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mood = theme.extension<AppMood>()!;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            mood.frameTopColor.withValues(alpha: backgroundOpacity),
            Color.lerp(mood.frameTopColor, theme.colorScheme.surface, 0.15)!
                .withValues(alpha: backgroundOpacity),
          ],
        ),
        borderRadius: const BorderRadius.vertical(
          bottom: Radius.circular(AppRadius.lg),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
          AppSpacing.sm,
        ),
        child: Column(
          children: [
            Text(
              '기록 기준 계좌 잔액',
              style: theme.textTheme.labelLarge?.copyWith(
                color: mood.heroMutedForeground,
              ),
            ),
            const SizedBox(height: AppSpacing.xxs),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                amount == null ? '—' : formatCurrency(amount!),
                maxLines: 1,
                style: theme.textTheme.headlineLarge?.copyWith(
                  color: mood.heroForeground,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.8,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpendingWeather extends StatelessWidget {
  const _SpendingWeather({required this.snapshot, required this.month});

  final DashboardNarrativeSnapshot snapshot;
  final int month;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final mood = theme.extension<AppMood>()!;
    final weather = buildDashboardWeatherSummary(snapshot);
    final isClear = weather.kind == DashboardWeatherKind.budgetInRange;
    final isRainy = weather.kind == DashboardWeatherKind.budgetReached ||
        weather.kind == DashboardWeatherKind.budgetExceeded;

    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Column(
          children: [
            Text(
              '$month월 소비 날씨',
              style: theme.textTheme.titleSmall?.copyWith(
                  color: mood.heroMutedForeground, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppSpacing.xs),
            ExcludeSemantics(
              child: SizedBox(
                height: 54,
                width: 78,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned(
                      right: 5,
                      top: 0,
                      child: Icon(
                        isRainy ? Icons.cloud_rounded : Icons.wb_sunny_rounded,
                        size: 42,
                        color: isRainy
                            ? const Color(0xFF9EBBD4)
                            : const Color(0xFFFFDB82),
                      ),
                    ),
                    if (!isClear)
                      Positioned(
                        left: 2,
                        bottom: 0,
                        child: Icon(
                          isRainy ? Icons.cloudy_snowing : Icons.cloud_rounded,
                          size: 54,
                          color: dark ? const Color(0xFFD6EBFA) : Colors.white,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthlySpending extends StatelessWidget {
  const _MonthlySpending({required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final budgetText = summary.remainingBudget < 0
        ? '예산 초과 ${formatCurrency(-summary.remainingBudget)}'
        : '남은 예산 ${formatCurrency(summary.remainingBudget)}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _MonthlyAmount(
                  label: '이번 달 지출',
                  amount: summary.monthExpense,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: _MonthlyAmount(
                  label: '이번 달 수입',
                  amount: summary.monthIncome,
                ),
              ),
            ],
          ),
          if (summary.totalBudget > 0) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              budgetText,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: summary.remainingBudget < 0
                        ? colors.error
                        : colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MonthlyAmount extends StatelessWidget {
  const _MonthlyAmount({required this.label, required this.amount});

  final String label;
  final int amount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            )),
        const SizedBox(height: AppSpacing.xxs),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            formatCurrency(amount),
            maxLines: 1,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _RecentTransactionsSection extends StatelessWidget {
  const _RecentTransactionsSection(
      {required this.transactions,
      required this.onOpenTimeline,
      required this.onEdit});

  final List<Transaction> transactions;
  final VoidCallback onOpenTimeline;
  final ValueChanged<Transaction> onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onCard = theme.colorScheme.onSurface;

    return GlassCard(
      blur: 16,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                  child: Text(
                '최근 거래',
                style: theme.textTheme.titleLarge
                    ?.copyWith(color: onCard, fontWeight: FontWeight.w700),
              )),
              TextButton(onPressed: onOpenTimeline, child: const Text('전체 보기')),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (transactions.isEmpty)
            const _EmptyRecentTransactions()
          else
            Column(
              children: [
                for (var index = 0; index < transactions.length; index++) ...[
                  _RecentTransactionTile(
                      transaction: transactions[index],
                      onTap: () => onEdit(transactions[index])),
                  if (index != transactions.length - 1)
                    Divider(
                      height: 18,
                      color: onCard.withValues(alpha: AppOpacity.focused),
                    ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

class _RecentTransactionTile extends StatelessWidget {
  const _RecentTransactionTile(
      {required this.transaction, required this.onTap});

  final Transaction transaction;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isExpense = transaction.type == 'expense';
    final isIncome = transaction.type == 'income';
    final accent = isExpense
        ? AppColors.expense
        : isIncome
            ? AppColors.income
            : AppColors.primary;
    final icon = isExpense
        ? Icons.arrow_downward_rounded
        : isIncome
            ? Icons.arrow_upward_rounded
            : Icons.swap_horiz_rounded;
    final title = transaction.merchantName?.trim().isNotEmpty == true
        ? transaction.merchantName!
        : transaction.memo?.trim().isNotEmpty == true
            ? transaction.memo!
            : _typeLabel(transaction.type);
    final memo = transaction.memo?.trim();
    final subtitle =
        memo != null && memo.isNotEmpty && memo != title ? memo : null;

    final theme = Theme.of(context);
    final onCard = theme.colorScheme.onSurface;
    final isDark = theme.brightness == Brightness.dark;

    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 0,
        vertical: AppSpacing.xs,
      ),
      leading: Container(
        width: AppSizes.avatarMD,
        height: AppSizes.avatarMD,
        decoration: BoxDecoration(
          color: isExpense || isIncome
              ? AppColors.transactionTint(isIncome: isIncome, isDark: isDark)
              : AppColors.primary.withValues(alpha: AppOpacity.hovered),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Icon(icon, color: accent, size: AppSizes.iconMD),
      ),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleMedium?.copyWith(
          color: onCard,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 128),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              formatCurrency(transaction.amount),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: onCard,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${transaction.occurredAt.month.toString().padLeft(2, '0')}.${transaction.occurredAt.day.toString().padLeft(2, '0')}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyRecentTransactions extends StatelessWidget {
  const _EmptyRecentTransactions();

  @override
  Widget build(BuildContext context) {
    return const AppEmptyState(
      icon: Icons.auto_stories_outlined,
      title: '아직 거래가 없어요',
    );
  }
}

String _typeLabel(String type) {
  switch (type) {
    case 'income':
      return '수입';
    case 'expense':
      return '지출';
    case 'transfer':
      return '이체';
    default:
      return type;
  }
}
