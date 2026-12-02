import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_motion.dart';
import '../../features/accounts/presentation/accounts_screen.dart';
import '../../features/budgets/presentation/budget_screen.dart';
import '../../features/calendar/presentation/calendar_screen.dart';
import '../../features/dashboard/presentation/dashboard_screen.dart';
import '../../features/dev/presentation/design_system_screen.dart';
import '../../features/notifications/presentation/notification_history_screen.dart';
import '../../features/ocr/presentation/ocr_capture_screen.dart';
import '../../features/ocr/presentation/ocr_review_screen.dart';
import '../../features/recurring_expenses/presentation/recurring_expenses_screen.dart';
import '../../features/root/presentation/app_shell.dart';
import '../../features/search/presentation/search_screen.dart';
import '../../features/settings/application/settings_provider.dart';
import '../../features/settings/presentation/lock_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/statistics/presentation/statistics_screen.dart';
import '../../features/timeline/presentation/timeline_screen.dart';
import '../../features/transactions/application/quick_entry_form_provider.dart';
import '../../features/transactions/presentation/quick_entry_screen.dart';
import '../../features/tools/presentation/tools_screen.dart';

final sessionUnlockedProvider = StateProvider<bool>((ref) => false);

/// 경로 → 탭 인덱스 정적 매핑.
/// 새 라우트를 추가할 때 이 맵만 업데이트하면 AppShell이 자동 반영된다.
const _kRouteTabIndex = <String, int>{
  '/': 0,
  '/quick-entry': 0, // 모달 — 탭 변경 없음
  '/timeline': 1,
  '/timeline/search': 1,
  '/tools': 2,
  '/calendar': 2,
  '/statistics': 2,
  '/search': 2,
  '/accounts': 2,
  '/budgets': 2,
  '/ocr-capture': 2,
  '/ocr-review': 2,
  '/recurring-expenses': 2,
  '/notification-history': 2,
  '/settings': 3,
  '/dev/design': 3, // 디자인 시스템 — 설정 탭에서 진입
  '/lock': 0, // 잠금화면 — 탭 무관
};

/// 현재 경로 문자열로부터 BottomNavigationBar 탭 인덱스를 반환한다.
/// 쿼리 파라미터는 무시한다.
int routeTabIndex(String location) {
  final path = location.split('?').first;
  return _kRouteTabIndex[path] ?? 0;
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final tabs = PageStorageBucket();
  CustomTransitionPage<T> shellPage<T>({
    required GoRouterState state,
    required Widget child,
    Offset offset = const Offset(0.025, 0),
  }) =>
      _buildShellPage<T>(
        state: state,
        child: PageStorage(bucket: tabs, child: child),
        offset: offset,
      );
  final router = GoRouter(
    initialLocation: '/',
    redirect: (context, state) {
      final appSettings = ref.read(appSettingsProvider).asData?.value;
      final isSessionUnlocked = ref.read(sessionUnlockedProvider);
      final isLockRoute = state.matchedLocation == '/lock';

      // Treat unknown lock settings as locked until the settings stream has
      // produced a valid value. The lock screen handles loading and errors.
      if (appSettings == null) {
        return isLockRoute ? null : '/lock';
      }

      if (appSettings.appLockEnabled && !isSessionUnlocked) {
        return isLockRoute ? null : '/lock';
      }

      if (isLockRoute) {
        if (ref.read(quickEntryFormProvider.notifier).needsRestoreAfterLock) {
          return '/quick-entry';
        }
        return '/';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/lock',
        name: 'lock',
        pageBuilder: (context, state) =>
            _buildTransitionPage(state: state, child: const LockScreen()),
      ),
      ShellRoute(
        builder: (context, state, child) => AppShell(child: child),
        routes: [
          GoRoute(
            path: '/',
            name: 'dashboard',
            pageBuilder: (context, state) =>
                shellPage(state: state, child: const DashboardScreen()),
          ),
          GoRoute(
            path: '/quick-entry',
            name: 'quick-entry',
            pageBuilder: (context, state) => shellPage<bool>(
              state: state,
              child: const QuickEntryScreen(),
              offset: const Offset(0, 0.045),
            ),
          ),
          GoRoute(
            path: '/calendar',
            name: 'calendar',
            pageBuilder: (context, state) =>
                shellPage(state: state, child: const CalendarScreen()),
          ),
          GoRoute(
            path: '/timeline',
            name: 'timeline',
            pageBuilder: (context, state) =>
                shellPage(state: state, child: const TimelineScreen()),
            routes: [
              GoRoute(
                path: 'search',
                name: 'timeline-search',
                pageBuilder: (context, state) => shellPage(
                  state: state,
                  child: const SearchScreen(autofocus: true),
                ),
              ),
            ],
          ),
          GoRoute(
            path: '/search',
            name: 'search',
            pageBuilder: (context, state) =>
                shellPage(state: state, child: const SearchScreen()),
          ),
          GoRoute(
            path: '/accounts',
            name: 'accounts',
            pageBuilder: (context, state) =>
                shellPage(state: state, child: const AccountsScreen()),
          ),
          GoRoute(
            path: '/tools',
            name: 'tools',
            pageBuilder: (context, state) =>
                shellPage(state: state, child: const ToolsScreen()),
          ),
          GoRoute(
            path: '/settings',
            name: 'settings',
            pageBuilder: (context, state) =>
                shellPage(state: state, child: const SettingsScreen()),
          ),
          GoRoute(
            path: '/statistics',
            name: 'statistics',
            pageBuilder: (context, state) =>
                shellPage(state: state, child: const StatisticsScreen()),
          ),
          GoRoute(
            path: '/ocr-capture',
            name: 'ocr-capture',
            pageBuilder: (context, state) =>
                shellPage(state: state, child: const OcrCaptureScreen()),
          ),
          GoRoute(
            path: '/ocr-review',
            name: 'ocr-review',
            pageBuilder: (context, state) =>
                shellPage(state: state, child: const OcrReviewScreen()),
          ),
          GoRoute(
            path: '/budgets',
            name: 'budgets',
            pageBuilder: (context, state) =>
                shellPage(state: state, child: const BudgetScreen()),
          ),
          GoRoute(
            path: '/recurring-expenses',
            name: 'recurring-expenses',
            pageBuilder: (context, state) => shellPage(
              state: state,
              child: const RecurringExpensesScreen(),
            ),
          ),
          GoRoute(
            path: '/notification-history',
            name: 'notification-history',
            pageBuilder: (context, state) => shellPage(
              state: state,
              child: const NotificationHistoryScreen(),
            ),
          ),
          GoRoute(
            path: '/dev/design',
            name: 'dev-design',
            pageBuilder: (context, state) => shellPage(
              state: state,
              child: const DesignSystemScreen(),
            ),
          ),
        ],
      ),
    ],
  );

  // Re-evaluate lock redirects without resetting the navigation stack when
  // settings change (including after a backup restore).
  ref.listen(appSettingsProvider, (_, __) => router.refresh());
  ref.listen(sessionUnlockedProvider, (_, __) => router.refresh());
  ref.onDispose(router.dispose);
  return router;
});

CustomTransitionPage<T> _buildShellPage<T>({
  required GoRouterState state,
  required Widget child,
  Offset offset = const Offset(0.025, 0),
}) {
  return CustomTransitionPage<T>(
    key: state.pageKey,
    child: child,
    transitionDuration: AppMotion.normal,
    reverseTransitionDuration: AppMotion.fast,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.disableAnimationsOf(context)) return child;
      final incoming = animation.drive(CurveTween(
        curve: const Interval(0.2, 1, curve: AppMotion.decelerate),
      ));
      final outgoing = secondaryAnimation.drive(
        Tween(begin: 1.0, end: 0.0).chain(CurveTween(
          curve: const Interval(0, 0.45, curve: AppMotion.standard),
        )),
      );
      return FadeTransition(
        opacity: outgoing,
        child: FadeTransition(
          opacity: incoming,
          child: SlideTransition(
            position: incoming.drive(Tween(begin: offset, end: Offset.zero)),
            child: child,
          ),
        ),
      );
    },
  );
}

NoTransitionPage<void> _buildTransitionPage({
  required GoRouterState state,
  required Widget child,
}) {
  // 잠금 화면은 즉시 표시해 기존 화면이 노출되는 시간을 줄입니다.
  return NoTransitionPage<void>(
    key: state.pageKey,
    child: child,
  );
}
