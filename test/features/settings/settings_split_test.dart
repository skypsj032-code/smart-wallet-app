import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:smart_wallet_app/app/theme/app_theme.dart';
import 'package:smart_wallet_app/core/database/app_database.dart';
import 'package:smart_wallet_app/features/settings/application/settings_provider.dart';
import 'package:smart_wallet_app/features/settings/presentation/settings_screen.dart';
import 'package:smart_wallet_app/features/tools/presentation/tools_screen.dart';

void main() {
  testWidgets('ToolsScreen focuses on money-related actions',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const ToolsScreen(),
        ),
      ),
    );

    await tester.pump();

    expect(find.text('거래 검색'), findsOneWidget);
    final searchLabel = find.bySemanticsLabel(RegExp('거래 검색'));
    expect(searchLabel, findsOneWidget);
    final searchAction = tester.getSemantics(searchLabel).getSemanticsData();
    expect(searchAction.label, '거래 검색');
    expect(searchAction.hasAction(SemanticsAction.tap), isTrue);
    expect(find.text('계좌 관리'), findsOneWidget);
    expect(find.text('예산 관리'), findsOneWidget);
    expect(find.text('정기 거래'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('영수증 촬영'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('영수증 촬영'), findsOneWidget);
    expect(find.text('백업 만들기'), findsNothing);
    expect(find.text('화면 모드'), findsNothing);
  });

  testWidgets('opening a tool preserves the tools page for Back',
      (tester) async {
    final router = GoRouter(initialLocation: '/tools', routes: [
      GoRoute(path: '/tools', builder: (_, __) => const ToolsScreen()),
      GoRoute(
        path: '/calendar',
        builder: (_, __) =>
            Scaffold(appBar: AppBar(title: const Text('달력 화면'))),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('달력'));
    await tester.pumpAndSettle();
    expect(find.text('달력 화면'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('거래 검색'), findsOneWidget);
  });

  testWidgets('SettingsScreen focuses on app settings and data management',
      (WidgetTester tester) async {
    final container = ProviderContainer(
      overrides: [
        appSettingsProvider.overrideWith(
          (ref) => Stream.value(_testSettings()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const SettingsScreen(),
        ),
      ),
    );

    await tester.pump();

    expect(find.text('백업 만들기'), findsOneWidget);
    expect(find.text('CSV 내보내기'), findsOneWidget);
    for (final title in ['백업 만들기', '백업에서 복원']) {
      final actionLabel = find.bySemanticsLabel(RegExp(title));
      expect(actionLabel, findsOneWidget);
      final action = tester.getSemantics(actionLabel).getSemanticsData();
      expect(action.label, startsWith(title));
      expect(action.hasAction(SemanticsAction.tap), isTrue);
    }
    expect(find.bySemanticsLabel(RegExp('^Open |^Restore from backup')),
        findsNothing);
    await tester.scrollUntilVisible(
      find.text('앱 잠금'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final lockLabel = find.bySemanticsLabel(RegExp('앱 잠금'));
    expect(lockLabel, findsOneWidget);
    final lock = tester.getSemantics(lockLabel).getSemanticsData();
    expect(lock.label, startsWith('앱 잠금'));
    expect(lock.hasAction(SemanticsAction.tap), isTrue);
    expect(lock.flagsCollection.isToggled, Tristate.isFalse);
    await tester.scrollUntilVisible(
      find.text('화면 모드'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('화면 모드'), findsOneWidget);
    final themeLabel = find.bySemanticsLabel('화면 모드, 기기 설정');
    expect(themeLabel, findsOneWidget);
    expect(
      tester
          .getSemantics(themeLabel)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isTrue,
    );
    expect(find.text('거래 검색'), findsNothing);
    expect(find.text('계좌 관리'), findsNothing);
    expect(find.text('예산 관리'), findsNothing);
    expect(find.text('영수증 촬영'), findsNothing);
  });
}

AppSetting _testSettings() {
  final now = DateTime(2026, 1, 1);

  return AppSetting(
    id: 1,
    currencyCode: 'KRW',
    weekStart: 'monday',
    themeMode: 'system',
    defaultCategorySeedVersion: 0,
    appLockEnabled: false,
    biometricEnabled: false,
    exportIncludeDeleted: false,
    pinCode: null,
    createdAt: now,
    lastModifiedAt: now,
  );
}
