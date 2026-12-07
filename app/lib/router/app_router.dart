import 'package:finova_ai/features/assistant/assistant_page.dart';
import 'package:finova_ai/features/auth/business_setup_page.dart';
import 'package:finova_ai/features/auth/forgot_password_page.dart';
import 'package:finova_ai/features/auth/login_page.dart';
import 'package:finova_ai/features/auth/register_page.dart';
import 'package:finova_ai/features/auth/splash_page.dart';
import 'package:finova_ai/features/auth/welcome_page.dart';
import 'package:finova_ai/features/charge/amount_page.dart';
import 'package:finova_ai/features/charge/charge_qr_page.dart';
import 'package:finova_ai/features/charge/charge_success_page.dart';
import 'package:finova_ai/features/dashboard/dashboard_page.dart';
import 'package:finova_ai/features/goals/goals_page.dart';
import 'package:finova_ai/features/history/charge_detail_page.dart';
import 'package:finova_ai/features/history/history_page.dart';
import 'package:finova_ai/features/profile/profile_page.dart';
import 'package:finova_ai/features/shell/home_shell.dart';
import 'package:finova_ai/features/stats/stats_page.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

abstract final class Routes {
  static const splash = '/splash';
  static const welcome = '/welcome';
  static const login = '/login';
  static const register = '/register';
  static const forgot = '/forgot-password';
  static const setup = '/setup-business';
  static const home = '/home';
  static const activity = '/activity';
  static const assistant = '/assistant';
  static const newCharge = '/charge/new';
  static const stats = '/stats';
  static const goals = '/goals';
  static const profile = '/profile';

  static String chargeQr(String id) => '/charge/$id/qr';
  static String chargeSuccess(String id) => '/charge/$id/success';
  static String chargeDetail(String id) => '/activity/$id';
}

const Set<String> _publicRoutes = {
  Routes.welcome,
  Routes.login,
  Routes.register,
  Routes.forgot,
};

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<SessionStatus>(SessionStatus.loading);
  ref
    ..listen(
      sessionProvider,
      (_, next) => refresh.value = next.status,
      fireImmediately: true,
    )
    ..onDispose(refresh.dispose);

  final router = GoRouter(
    initialLocation: Routes.splash,
    refreshListenable: refresh,
    redirect: (context, state) {
      final status = ref.read(sessionProvider).status;
      final loc = state.matchedLocation;
      switch (status) {
        case SessionStatus.loading:
        case SessionStatus.offline:
          return loc == Routes.splash ? null : Routes.splash;
        case SessionStatus.signedOut:
          return _publicRoutes.contains(loc) ? null : Routes.welcome;
        case SessionStatus.needsBusiness:
          return loc == Routes.setup ? null : Routes.setup;
        case SessionStatus.ready:
          final onEntry =
              loc == Routes.splash ||
              loc == Routes.setup ||
              _publicRoutes.contains(loc);
          return onEntry ? Routes.home : null;
      }
    },
    routes: [
      GoRoute(path: Routes.splash, builder: (_, _) => const SplashPage()),
      GoRoute(path: Routes.welcome, builder: (_, _) => const WelcomePage()),
      GoRoute(path: Routes.login, builder: (_, _) => const LoginPage()),
      GoRoute(path: Routes.register, builder: (_, _) => const RegisterPage()),
      GoRoute(
        path: Routes.forgot,
        builder: (_, _) => const ForgotPasswordPage(),
      ),
      GoRoute(path: Routes.setup, builder: (_, _) => const BusinessSetupPage()),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => HomeShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.home,
                builder: (_, _) => const DashboardPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.activity,
                builder: (_, _) => const HistoryPage(),
                routes: [
                  GoRoute(
                    path: ':id',
                    builder: (_, s) =>
                        ChargeDetailPage(chargeId: s.pathParameters['id']!),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.assistant,
                builder: (_, _) => const AssistantPage(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: Routes.newCharge,
        pageBuilder: (_, _) =>
            const MaterialPage(fullscreenDialog: true, child: AmountPage()),
      ),
      GoRoute(
        path: '/charge/:id/qr',
        builder: (_, s) => ChargeQrPage(chargeId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/charge/:id/success',
        builder: (_, s) => ChargeSuccessPage(chargeId: s.pathParameters['id']!),
      ),
      GoRoute(path: Routes.stats, builder: (_, _) => const StatsPage()),
      GoRoute(path: Routes.goals, builder: (_, _) => const GoalsPage()),
      GoRoute(path: Routes.profile, builder: (_, _) => const ProfilePage()),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
