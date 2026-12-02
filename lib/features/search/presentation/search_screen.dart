import 'dart:async';

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_radius.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/providers/database_providers.dart';
import '../../../shared/utils/currency_formatter.dart';
import '../../../shared/widgets/app_scaffold.dart';
import '../../../shared/widgets/glass_card.dart';

class SearchFilter {
  const SearchFilter({
    this.keyword = '',
    this.type,
    this.categoryId,
    this.accountId,
  });

  final String keyword;
  final String? type;
  final String? categoryId;
  final String? accountId;

  SearchFilter copyWith({
    String? keyword,
    Object? type = _sentinel,
    Object? categoryId = _sentinel,
    Object? accountId = _sentinel,
  }) {
    return SearchFilter(
      keyword: keyword ?? this.keyword,
      type: identical(type, _sentinel) ? this.type : type as String?,
      categoryId: identical(categoryId, _sentinel)
          ? this.categoryId
          : categoryId as String?,
      accountId: identical(accountId, _sentinel)
          ? this.accountId
          : accountId as String?,
    );
  }
}

const _sentinel = Object();
final _amountPattern = RegExp(
  r'^[+\-−]?(?:₩\s*)?(\d+|\d{1,3}(?:,\d{3})+)(?:\s*원)?$',
);

final searchFilterProvider =
    StateProvider<SearchFilter>((ref) => const SearchFilter());

final _allTransactionsProvider = StreamProvider<List<Transaction>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.transactions)
        ..where((t) => t.deletedAt.isNull())
        ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)]))
      .watch();
});

final searchResultsProvider = Provider.autoDispose<List<Transaction>>((ref) {
  final all = ref.watch(_allTransactionsProvider).asData?.value ?? [];
  final filter = ref.watch(searchFilterProvider);
  final keyword = filter.keyword.trim().toLowerCase();
  final amountText = _amountPattern.firstMatch(keyword)?.group(1);
  final amount =
      amountText == null ? null : int.tryParse(amountText.replaceAll(',', ''));

  return all.where((tx) {
    if (filter.type != null && tx.type != filter.type) {
      return false;
    }

    if (keyword.isNotEmpty && tx.amount.abs() != amount) {
      final memo = (tx.memo ?? '').toLowerCase();
      final merchant = (tx.merchantName ?? '').toLowerCase();
      if (!memo.contains(keyword) && !merchant.contains(keyword)) {
        return false;
      }
    }

    if (filter.categoryId != null && tx.categoryId != filter.categoryId) {
      return false;
    }

    if (filter.accountId != null) {
      final matches = tx.accountId == filter.accountId ||
          tx.fromAccountId == filter.accountId ||
          tx.toAccountId == filter.accountId;
      if (!matches) {
        return false;
      }
    }

    return true;
  }).toList();
});

String searchSummarySemanticLabel(
  SearchFilter filter,
  int resultsCount, {
  required bool isLoading,
}) {
  final details = <String>[];

  if (filter.keyword.isNotEmpty) {
    details.add('검색어 ${filter.keyword}');
  }
  if (filter.type != null) {
    details.add('거래 유형 ${_typeLabel(filter.type!)}');
  }
  if (filter.categoryId != null) {
    details.add('카테고리 지정');
  }
  if (filter.accountId != null) {
    details.add('계좌 지정');
  }

  final filterDescription = details.isEmpty ? '전체 거래' : details.join(', ');
  final resultDescription = isLoading ? '검색 중' : '검색 결과 $resultsCount건';

  return '$resultDescription. $filterDescription';
}

String searchResultSemanticLabel(Transaction transaction) {
  final details = <String>[
    _typeLabel(transaction.type),
    _formatAmount(transaction.amount),
  ];

  final merchant = transaction.merchantName?.trim();
  if (merchant != null && merchant.isNotEmpty) {
    details.add('상호 $merchant');
  }

  final memo = transaction.memo?.trim();
  if (memo != null && memo.isNotEmpty && memo != merchant) {
    details.add('메모 $memo');
  }

  final date = transaction.occurredAt;
  final minute = date.minute.toString().padLeft(2, '0');
  details
      .add('${date.year}년 ${date.month}월 ${date.day}일 ${date.hour}시 $minute분');
  return details.join(', ');
}

String _formatAmount(int amount) => '${formatAbsoluteAmount(amount)}원';

String _typeLabel(String type) => switch (type) {
      'expense' => '지출',
      'income' => '수입',
      'transfer' => '이체',
      _ => '기타 거래',
    };

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, this.autofocus = false});

  final bool autofocus;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _keywordController = TextEditingController();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _keywordController.text = ref.read(searchFilterProvider).keyword;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _keywordController.dispose();
    super.dispose();
  }

  void _onKeywordChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      ref
          .read(searchFilterProvider.notifier)
          .update((state) => state.copyWith(keyword: value.trim()));
    });
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(searchFilterProvider);
    final results = ref.watch(searchResultsProvider);
    final allTransactions = ref.watch(_allTransactionsProvider);
    final isLoading = allTransactions.isLoading;
    final hasActiveFilter = _hasActiveFilter(filter);

    return AppScaffold(
      title: '거래 검색',
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: _SearchControlCard(
              controller: _keywordController,
              autofocus: widget.autofocus,
              filter: filter,
              hasActiveFilter: hasActiveFilter,
              isLoading: isLoading,
              resultsCount: results.length,
              summaryText: _buildFilterSummary(filter),
              onKeywordChanged: _onKeywordChanged,
              onClearKeyword: () {
                _debounce?.cancel();
                _keywordController.clear();
                ref
                    .read(searchFilterProvider.notifier)
                    .update((state) => state.copyWith(keyword: ''));
              },
              onReset: _resetFilters,
              onSelectType: (type) => ref
                  .read(searchFilterProvider.notifier)
                  .update((state) => state.copyWith(type: type)),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xs)),
          switch ((isLoading, results.isEmpty)) {
            (true, _) => const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              ),
            (false, true) => SliverFillRemaining(
                hasScrollBody: false,
                child: _EmptySearchState(
                  hasActiveFilter: hasActiveFilter,
                  onReset: hasActiveFilter ? _resetFilters : null,
                ),
              ),
            (false, false) => SliverPadding(
                padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                sliver: SliverList.separated(
                  itemCount: results.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: AppSpacing.xs),
                  itemBuilder: (context, index) =>
                      _SearchResultTile(transaction: results[index]),
                ),
              ),
          },
        ],
      ),
    );
  }

  void _resetFilters() {
    _debounce?.cancel();
    _keywordController.clear();
    ref.read(searchFilterProvider.notifier).state = const SearchFilter();
  }

  bool _hasActiveFilter(SearchFilter filter) {
    return filter.keyword.isNotEmpty ||
        filter.type != null ||
        filter.categoryId != null ||
        filter.accountId != null;
  }

  String _buildFilterSummary(SearchFilter filter) {
    final parts = <String>[];

    if (filter.keyword.isNotEmpty) {
      parts.add('"${filter.keyword}"');
    }
    if (filter.type != null) {
      parts.add(_typeLabel(filter.type!));
    }
    if (filter.categoryId != null) {
      parts.add('카테고리 지정');
    }
    if (filter.accountId != null) {
      parts.add('계좌 지정');
    }

    if (parts.isEmpty) {
      return '전체';
    }

    return parts.join(' · ');
  }
}

class _SearchControlCard extends StatelessWidget {
  const _SearchControlCard({
    required this.controller,
    required this.autofocus,
    required this.filter,
    required this.hasActiveFilter,
    required this.isLoading,
    required this.resultsCount,
    required this.summaryText,
    required this.onKeywordChanged,
    required this.onClearKeyword,
    required this.onReset,
    required this.onSelectType,
  });

  final TextEditingController controller;
  final bool autofocus;
  final SearchFilter filter;
  final bool hasActiveFilter;
  final bool isLoading;
  final int resultsCount;
  final String summaryText;
  final ValueChanged<String> onKeywordChanged;
  final VoidCallback onClearKeyword;
  final VoidCallback onReset;
  final ValueChanged<String?> onSelectType;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final resultLabel =
        isLoading ? '검색 조건을 적용하는 중' : '검색 결과 ${resultsCount.toString()}건';

    return GlassCard(
      blur: 16,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: controller,
            autofocus: autofocus,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              labelText: '상호·메모·금액 검색',
              hintText: '예: 3,200원',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: filter.keyword.isNotEmpty
                  ? IconButton(
                      onPressed: onClearKeyword,
                      tooltip: '검색어 지우기',
                      icon: const Icon(Icons.close_rounded),
                    )
                  : null,
              filled: true,
              fillColor: scheme.surfaceContainer,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 16,
              ),
            ),
            onChanged: onKeywordChanged,
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _TypeChip(
                        label: '전체',
                        selected: filter.type == null,
                        onTap: () => onSelectType(null),
                      ),
                      const SizedBox(width: 8),
                      _TypeChip(
                        label: '지출',
                        selected: filter.type == 'expense',
                        onTap: () => onSelectType('expense'),
                      ),
                      const SizedBox(width: 8),
                      _TypeChip(
                        label: '수입',
                        selected: filter.type == 'income',
                        onTap: () => onSelectType('income'),
                      ),
                      const SizedBox(width: 8),
                      _TypeChip(
                        label: '이체',
                        selected: filter.type == 'transfer',
                        onTap: () => onSelectType('transfer'),
                      ),
                    ],
                  ),
                ),
              ),
              if (hasActiveFilter) ...[
                const SizedBox(width: AppSpacing.sm),
                TextButton(
                  onPressed: onReset,
                  child: const Text('초기화'),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Semantics(
            container: true,
            excludeSemantics: true,
            label: searchSummarySemanticLabel(
              filter,
              resultsCount,
              isLoading: isLoading,
            ),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: scheme.outlineVariant,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          summaryText,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          resultLabel,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      Icons.receipt_long_rounded,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TypeChip extends StatelessWidget {
  const _TypeChip({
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
    final scheme = theme.colorScheme;

    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      side: BorderSide.none,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      labelStyle: theme.textTheme.labelLarge?.copyWith(
        color: selected ? scheme.onPrimary : scheme.onSurface,
        fontWeight: FontWeight.w700,
      ),
      backgroundColor: scheme.surfaceContainerHigh,
      selectedColor: scheme.primary,
    );
  }
}

class _SearchResultTile extends StatelessWidget {
  const _SearchResultTile({required this.transaction});

  final Transaction transaction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final title = _title(transaction);
    final subtitle = _subtitle(transaction, title);
    final iconColor = _iconColor(transaction.type);
    final trailingTop = _amountText(transaction);
    final trailingBottom = _formatDateTime(transaction.occurredAt);

    return Semantics(
      container: true,
      excludeSemantics: true,
      label: searchResultSemanticLabel(transaction),
      child: GlassCard(
        blur: 12,
        borderRadius: BorderRadius.circular(AppRadius.xxl),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 14,
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(AppRadius.xl),
              ),
              child: Icon(
                _icon(transaction.type),
                color: iconColor,
                size: 20,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  trailingTop,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  trailingBottom,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _title(Transaction transaction) {
    final merchant = transaction.merchantName?.trim();
    final memo = transaction.memo?.trim();

    if (merchant != null && merchant.isNotEmpty) {
      return merchant;
    }
    if (memo != null && memo.isNotEmpty) {
      return memo;
    }
    return _typeLabel(transaction.type);
  }

  String _subtitle(Transaction transaction, String title) {
    final memo = transaction.memo?.trim();
    final type = _typeLabel(transaction.type);
    final parts = [
      if (memo != null && memo.isNotEmpty && memo != title) memo,
      if (type != title) type,
    ];
    return parts.join(' · ');
  }

  String _amountText(Transaction transaction) {
    final prefix = switch (transaction.type) {
      'expense' => '-',
      'income' => '+',
      _ => '',
    };
    return '$prefix${_formatAmount(transaction.amount)}';
  }

  Color _iconColor(String type) {
    switch (type) {
      case 'expense':
        return AppColors.expense;
      case 'income':
        return AppColors.income;
      default:
        return const Color(0xFF6B7280);
    }
  }

  IconData _icon(String type) {
    switch (type) {
      case 'expense':
        return Icons.arrow_upward_rounded;
      case 'income':
        return Icons.arrow_downward_rounded;
      default:
        return Icons.swap_horiz_rounded;
    }
  }

  String _formatDate(DateTime dateTime) {
    final month = dateTime.month.toString().padLeft(2, '0');
    final day = dateTime.day.toString().padLeft(2, '0');
    return '$month.$day';
  }

  String _formatDateTime(DateTime dateTime) {
    final hour = dateTime.hour.toString().padLeft(2, '0');
    final minute = dateTime.minute.toString().padLeft(2, '0');
    return '${_formatDate(dateTime)} · $hour:$minute';
  }
}

class _EmptySearchState extends StatelessWidget {
  const _EmptySearchState({
    required this.hasActiveFilter,
    this.onReset,
  });

  final bool hasActiveFilter;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = hasActiveFilter ? '조건에 맞는 거래가 없어요' : '아직 거래가 없어요';

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(26),
              ),
              child: Icon(
                Icons.search_off_rounded,
                size: 34,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            if (onReset != null) ...[
              const SizedBox(height: AppSpacing.md),
              TextButton.icon(
                onPressed: onReset,
                icon: const Icon(Icons.restart_alt_rounded),
                label: const Text('필터 초기화'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
