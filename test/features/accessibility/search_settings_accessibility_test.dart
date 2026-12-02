import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_wallet_app/app/theme/app_theme.dart';
import 'package:smart_wallet_app/core/database/app_database.dart';
import 'package:smart_wallet_app/core/database/providers/database_providers.dart';
import 'package:smart_wallet_app/features/search/presentation/search_screen.dart';

import '../../test_support/sqlite_test_setup.dart';

void main() {
  setUpAll(configureSqliteForTests);

  test('search summary semantics label includes active filter and result count',
      () {
    final label = searchSummarySemanticLabel(
      const SearchFilter(keyword: 'coffee', type: 'expense'),
      3,
      isLoading: false,
    );

    expect(label, '검색 결과 3건. 검색어 coffee, 거래 유형 지출');
  });

  test('search result semantics label includes transaction summary', () {
    final label = searchResultSemanticLabel(_transaction);
    expect(label, '지출, 12,800원, 상호 Star Coffee, 메모 Latte, 2026년 5월 8일 9시 30분');
  });

  test('search finds a transaction without a memo by its exact amount',
      () async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    final container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(database),
    ]);
    addTearDown(database.close);
    addTearDown(container.dispose);

    final amountOnly = Transaction(
      localId: 'tx-amount-only',
      type: 'expense',
      amount: 3200,
      occurredAt: _transaction.occurredAt,
      createdAt: _transaction.createdAt,
      lastModifiedAt: _transaction.lastModifiedAt,
    );
    await database.into(database.transactions).insert(_transaction);
    await database.into(database.transactions).insert(amountOnly);

    final loaded = Completer<void>();
    container.listen(searchResultsProvider, (_, results) {
      if (results.length == 2 && !loaded.isCompleted) loaded.complete();
    });
    await loaded.future.timeout(const Duration(seconds: 5));

    final filter = container.read(searchFilterProvider.notifier);
    for (final amount in ['3200', '3,200', '3,200원', '₩3,200', '-3,200원']) {
      filter.state = SearchFilter(keyword: amount);
      expect(container.read(searchResultsProvider), [amountOnly],
          reason: amount);
    }

    filter.state = const SearchFilter(keyword: '320');
    expect(container.read(searchResultsProvider), isEmpty);
    filter.state = const SearchFilter(keyword: 'coffee');
    expect(container.read(searchResultsProvider), [_transaction]);
    filter.state = const SearchFilter(keyword: 'latte');
    expect(container.read(searchResultsProvider), [_transaction]);
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets(
        'search uses its scheme and announces a result once in ${mode.name}',
        (tester) async {
      final semantics = tester.ensureSemantics();
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      final light = AppTheme.light();
      final dark = AppTheme.dark();
      final scheme = (mode == ThemeMode.light ? light : dark).colorScheme;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(database),
            searchResultsProvider.overrideWith((_) => [_transaction]),
          ],
          child: MaterialApp(
            theme: light,
            darkTheme: dark,
            themeMode: mode,
            home: const SearchScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.text('Star Coffee')).style?.color,
          scheme.onSurface);
      expect(tester.widget<Text>(find.text('-12,800원')).style?.color,
          scheme.onSurface);
      expect(tester.widget<Text>(find.text('Latte · 지출')).style?.color,
          scheme.onSurfaceVariant);
      expect(tester.widget<Text>(find.text('검색 결과 1건')).style?.color,
          scheme.onSurface);
      final chip = tester.widget<ChoiceChip>(find.byType(ChoiceChip).first);
      expect(chip.selectedColor, scheme.primary);
      expect(chip.labelStyle?.color, scheme.onPrimary);
      expect(find.bySemanticsLabel(searchResultSemanticLabel(_transaction)),
          findsOneWidget);
      expect(find.bySemanticsLabel('Star Coffee'), findsNothing);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
      // Drift closes watched queries on deferred timers in widget tests.
      var closed = false;
      final closing = database.close().whenComplete(() => closed = true);
      for (var attempt = 0; attempt < 20 && !closed; attempt++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(closed, isTrue);
      await closing;
    });
  }
}

final _transaction = Transaction(
  localId: 'tx-1',
  type: 'expense',
  amount: 12800,
  occurredAt: DateTime(2026, 5, 8, 9, 30),
  createdAt: DateTime(2026, 5, 8, 9, 31),
  lastModifiedAt: DateTime(2026, 5, 8, 9, 31),
  merchantName: 'Star Coffee',
  memo: 'Latte',
);
