import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_opacity.dart';
import '../../../app/theme/app_radius.dart';
import '../../../app/theme/app_sizes.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../shared/utils/currency_formatter.dart';
import '../../../core/database/app_database.dart';
import '../../../shared/widgets/glass_card.dart';
import '../../../shared/widgets/app_scaffold.dart';
import '../../transactions/application/quick_entry_exit_coordinator.dart';
import '../../transactions/application/quick_entry_form_provider.dart';
import '../../transactions/data/transaction_repository.dart';
import '../application/timeline_provider.dart';

class TimelineScreen extends ConsumerStatefulWidget {
  const TimelineScreen({super.key});

  @override
  ConsumerState<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends ConsumerState<TimelineScreen> {
  @override
  Widget build(BuildContext context) {
    final timelineAsync = ref.watch(timelineTransactionsProvider);
    final selectedType = ref.watch(timelineSelectedTypeProvider);

    return AppScaffold(
      title: '내역',
      actions: [
        IconButton(
          tooltip: '거래 검색',
          onPressed: () => context.push('/timeline/search'),
          icon: const Icon(Icons.search_rounded),
        ),
      ],
      body: timelineAsync.when(
        data: (snapshot) {
          final items = snapshot.items;

          return ListView(
            key: const PageStorageKey('timeline-scroll'),
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            children: [
              _TypeFilterBar(
                selectedType: selectedType,
                onSelected:
                    ref.read(timelineControllerProvider.notifier).selectType,
              ),
              const SizedBox(height: AppSpacing.md),
              _TimelineSummaryCard(
                  snapshot: snapshot, selectedType: selectedType),
              const SizedBox(height: AppSpacing.lg),
              items.isEmpty
                  ? _TimelineEmptyState(selectedType: selectedType)
                  : _TimelineList(
                      items: items,
                      hasMore: snapshot.hasMore,
                      onEdit: (tx) => _editTransaction(context, tx),
                      onDelete: (tx) => _deleteTransaction(context, tx),
                    ),
              if (snapshot.hasMore) ...[
                const SizedBox(height: AppSpacing.md),
                _TimelineLoadMoreButton(
                  loadedCount: items.length,
                  totalCount: snapshot.totalCount,
                  onPressed: () =>
                      ref.read(timelineControllerProvider.notifier).loadMore(),
                ),
              ],
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Text('내역을 불러오지 못했습니다.\n$error'),
          ),
        ),
      ),
    );
  }

  Future<void> _editTransaction(BuildContext context, Transaction tx) async {
    if (!await confirmReplacingQuickEntryDraft(context, ref,
            continueLabel: '거래 열기') ||
        !context.mounted) return;
    ref.read(quickEntryFormProvider.notifier).loadTransaction(tx);
    context.push('/quick-entry');
  }

  Future<void> _deleteTransaction(BuildContext context, Transaction tx) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('거래를 숨길까요?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('숨기기'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !context.mounted) {
      return;
    }

    final repo = ref.read(transactionRepositoryProvider);
    await repo.softDeleteTransaction(tx.localId);

    if (!context.mounted) {
      return;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('거래를 숨겼습니다.'),
          action: SnackBarAction(
            label: '되돌리기',
            onPressed: () => repo.undoDeleteTransaction(tx.localId),
          ),
          duration: const Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }
}

class _TimelineSummaryCard extends StatelessWidget {
  const _TimelineSummaryCard(
      {required this.snapshot, required this.selectedType});

  final TimelineSnapshot snapshot;
  final String? selectedType;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, value) = switch (selectedType) {
      'income' => ('수입 합계', formatCurrency(snapshot.totalIncome)),
      'expense' => ('지출 합계', formatCurrency(snapshot.totalExpense)),
      'transfer' => ('이체', null),
      _ => (
          '수입 − 지출',
          formatCurrency(snapshot.totalIncome - snapshot.totalExpense)
        ),
    };

    return GlassCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(label, style: theme.textTheme.titleSmall),
              if (value != null) Text(value, style: theme.textTheme.titleLarge),
              Text('${snapshot.totalCount}건', style: theme.textTheme.bodySmall),
            ],
          ),
          if (selectedType == null) ...[
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.md,
              children: [
                Text('수입 ${formatCurrency(snapshot.totalIncome)}'),
                Text('지출 ${formatCurrency(snapshot.totalExpense)}'),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TypeFilterBar extends StatelessWidget {
  const _TypeFilterBar({
    required this.selectedType,
    required this.onSelected,
  });

  final String? selectedType;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _FilterChipButton(
            label: '전체',
            selected: selectedType == null,
            onTap: () => onSelected(null),
          ),
          const SizedBox(width: 8),
          _FilterChipButton(
            label: '지출',
            selected: selectedType == 'expense',
            onTap: () => onSelected('expense'),
          ),
          const SizedBox(width: 8),
          _FilterChipButton(
            label: '수입',
            selected: selectedType == 'income',
            onTap: () => onSelected('income'),
          ),
          const SizedBox(width: 8),
          _FilterChipButton(
            label: '이체',
            selected: selectedType == 'transfer' ||
                selectedType == 'transfer_reserved',
            onTap: () => onSelected('transfer'),
          ),
        ],
      ),
    );
  }
}

class _FilterChipButton extends StatelessWidget {
  const _FilterChipButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return FilterChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      selectedColor:
          theme.colorScheme.primary.withValues(alpha: AppOpacity.focused),
      side: BorderSide(
        color: selected
            ? theme.colorScheme.primary.withValues(alpha: AppOpacity.dragged)
            : theme.dividerColor,
      ),
      labelStyle: theme.textTheme.bodyMedium?.copyWith(
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        color: selected ? theme.colorScheme.primary : null,
      ),
      onSelected: (_) => onTap(),
    );
  }
}

class _TimelineEmptyState extends StatelessWidget {
  const _TimelineEmptyState({required this.selectedType});

  final String? selectedType;

  @override
  Widget build(BuildContext context) {
    final isFiltered = selectedType != null;
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          children: [
            Icon(
              isFiltered ? Icons.filter_alt_off : Icons.receipt_long_outlined,
              size: 32,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              isFiltered ? '조건에 맞는 거래가 없어요' : '거래 내역이 없어요',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _TimelineList extends StatelessWidget {
  const _TimelineList({
    required this.items,
    required this.hasMore,
    required this.onEdit,
    required this.onDelete,
  });

  final List<Transaction> items;
  final bool hasMore;
  final ValueChanged<Transaction> onEdit;
  final ValueChanged<Transaction> onDelete;

  @override
  Widget build(BuildContext context) {
    // 날짜별 그룹화 (순서 유지)
    final groupedItems = <String, List<Transaction>>{};
    for (final tx in items) {
      final key = _dateKey(tx.occurredAt);
      groupedItems.putIfAbsent(key, () => []).add(tx);
    }
    final dateKeys = groupedItems.keys.toList();

    return Column(
      children: List.generate(dateKeys.length, (groupIndex) {
        final key = dateKeys[groupIndex];
        final transactions = groupedItems[key]!;

        int dayIncome = 0;
        int dayExpense = 0;
        final mayBePartial = hasMore && groupIndex == dateKeys.length - 1;
        // ponytail: Skip the last day’s totals when a hidden page may include it.
        if (!mayBePartial) {
          for (final tx in transactions) {
            if (tx.type == 'income') dayIncome += tx.amount;
            if (tx.type == 'expense') dayExpense += tx.amount;
          }
        }

        return Padding(
          padding: EdgeInsets.only(
              bottom: groupIndex < dateKeys.length - 1 ? AppSpacing.sm : 0),
          child: Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 날짜 헤더 + 일간 소계
                _DayGroupHeader(
                  date: transactions.first.occurredAt,
                  dayIncome: mayBePartial ? null : dayIncome,
                  dayExpense: mayBePartial ? null : dayExpense,
                ),
                const Divider(height: 1),
                // 거래 목록
                ...List.generate(transactions.length, (index) {
                  final tx = transactions[index];
                  return Column(
                    children: [
                      _SwipeableTile(
                        key: ValueKey(tx.localId),
                        transaction: tx,
                        onEdit: () => onEdit(tx),
                        onDelete: () => onDelete(tx),
                      ),
                      if (index != transactions.length - 1)
                        const Divider(height: 1, indent: 54),
                    ],
                  );
                }),
              ],
            ),
          ),
        );
      }),
    );
  }
}

class _TimelineLoadMoreButton extends StatelessWidget {
  const _TimelineLoadMoreButton({
    required this.loadedCount,
    required this.totalCount,
    required this.onPressed,
  });

  final int loadedCount;
  final int totalCount;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Semantics(
      button: true,
      label: 'Load more timeline items',
      value: '$loadedCount of $totalCount items loaded',
      hint: 'Double tap to load more transactions',
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            children: [
              Text(
                '$loadedCount / $totalCount',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton(
                key: const Key('timeline-load-more-button'),
                onPressed: onPressed,
                child: const Text('더 보기'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayGroupHeader extends StatelessWidget {
  const _DayGroupHeader({
    required this.date,
    required this.dayIncome,
    required this.dayExpense,
  });

  final DateTime date;
  final int? dayIncome;
  final int? dayExpense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final income = dayIncome;
    final expense = dayExpense;
    return Semantics(
      header: true,
      label: income == null || expense == null
          ? '더 보기에서 이 날짜의 합계를 확인할 수 있어요.'
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 10,
        ),
        child: Row(
          children: [
            Text(
              _sectionDateLabel(date),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            if (income != null && income > 0) ...[
              Text(
                '+${formatCurrency(income)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.income,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (expense != null && expense > 0) ...[
              if (income != null && income > 0) const SizedBox(width: 8),
              Text(
                '-${formatCurrency(expense)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.expense,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── 스와이프 래퍼 ─────────────────────────────────────────────────────────

class _SwipeableTile extends StatelessWidget {
  const _SwipeableTile({
    super.key,
    required this.transaction,
    required this.onEdit,
    required this.onDelete,
  });

  final Transaction transaction;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      hint: '탭하여 수정',
      child: Dismissible(
        key: ValueKey('dismissible_${transaction.localId}'),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: AppSpacing.lg),
          color: theme.colorScheme.errorContainer,
          child: Icon(
            Icons.delete_outline_rounded,
            color: theme.colorScheme.onErrorContainer,
          ),
        ),
        confirmDismiss: (direction) async {
          HapticFeedback.mediumImpact();
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('거래 숨기기'),
              content: const Text('이 거래를 목록에서 숨길까요?\n설정에서 복원할 수 있습니다.'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('취소'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.error,
                  ),
                  child: const Text('숨기기'),
                ),
              ],
            ),
          );
          return confirmed ?? false;
        },
        onDismissed: (_) {
          HapticFeedback.lightImpact();
          onDelete();
        },
        child: _TimelineTile(
          transaction: transaction,
          onEdit: onEdit,
          onDelete: onDelete,
        ),
      ),
    );
  }
}

class _TimelineTile extends StatelessWidget {
  const _TimelineTile({
    required this.transaction,
    required this.onEdit,
    required this.onDelete,
  });

  final Transaction transaction;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isTransfer = transaction.type == 'transfer' ||
        transaction.type == 'transfer_reserved';
    final accentColor = isTransfer
        ? AppColors.primary
        : transaction.type == 'expense'
            ? AppColors.expense
            : AppColors.income;
    final icon = isTransfer
        ? Icons.swap_horiz_rounded
        : transaction.type == 'expense'
            ? Icons.arrow_downward_rounded
            : Icons.arrow_upward_rounded;

    final iconBg = isTransfer
        ? AppColors.primary.withValues(alpha: AppOpacity.hovered)
        : AppColors.transactionTint(
            isIncome: transaction.type == 'income',
            isDark: isDark,
          );

    final subtitle = _secondaryLabel(transaction);
    return ListTile(
      onTap: onEdit,
      contentPadding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      leading: Container(
        width: AppSizes.avatarMD,
        height: AppSizes.avatarMD,
        decoration: BoxDecoration(
          color: iconBg,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Icon(icon, size: AppSizes.iconSM, color: accentColor),
      ),
      title: Text(
        _primaryLabel(transaction),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              style: Theme.of(context).textTheme.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      trailing: SizedBox(
        width: 120,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _formatAmount(transaction.type, transaction.amount),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: accentColor,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _timeLabel(transaction.occurredAt),
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: '거래 옵션',
              onSelected: (value) {
                if (value == 'edit') {
                  onEdit();
                } else if (value == 'delete') {
                  onDelete();
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem<String>(
                  value: 'edit',
                  child: Text('수정'),
                ),
                PopupMenuItem<String>(
                  value: 'delete',
                  child: Text('숨기기'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _typeLabel(String type) {
  switch (type) {
    case 'expense':
      return '지출';
    case 'income':
      return '수입';
    case 'transfer':
    case 'transfer_reserved':
      return '이체';
    default:
      return type;
  }
}

String _primaryLabel(Transaction tx) {
  if (tx.merchantName?.trim().isNotEmpty ?? false) {
    return tx.merchantName!;
  }
  if (tx.memo?.trim().isNotEmpty ?? false) {
    return tx.memo!;
  }
  return _typeLabel(tx.type);
}

String? _secondaryLabel(Transaction tx) {
  final type = _typeLabel(tx.type);
  final title = _primaryLabel(tx).trim();
  final memo = tx.memo?.trim() ?? '';
  if (memo.isNotEmpty && memo != title) return '$type · $memo';
  return title == type ? null : type;
}

String _formatAmount(String type, int amount) {
  final formatted = formatCurrency(amount);
  switch (type) {
    case 'expense':
      return '-$formatted';
    case 'income':
      return '+$formatted';
    default:
      return formatted;
  }
}

String _timeLabel(DateTime dateTime) {
  final hour = dateTime.hour.toString().padLeft(2, '0');
  final minute = dateTime.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

String _dateKey(DateTime dateTime) {
  final month = dateTime.month.toString().padLeft(2, '0');
  final day = dateTime.day.toString().padLeft(2, '0');
  return '${dateTime.year}-$month-$day';
}

String _sectionDateLabel(DateTime dateTime) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final target = DateTime(dateTime.year, dateTime.month, dateTime.day);
  final difference = today.difference(target).inDays;

  if (difference == 0) {
    return '오늘';
  }
  if (difference == 1) {
    return '어제';
  }

  final month = dateTime.month.toString().padLeft(2, '0');
  final day = dateTime.day.toString().padLeft(2, '0');
  return '${dateTime.year}년 $month월 $day일';
}
