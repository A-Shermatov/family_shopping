import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/auth_controller.dart';
import '../../features/auth/auth_screens.dart';
import '../../features/circles/circle_screen.dart';
import '../../features/circles/circles_data.dart';
import '../../features/circles/onboarding_screen.dart';
import '../../features/expenses/checkout_screen.dart';
import '../../features/expenses/reports_screen.dart';
import '../../features/items/my_list_screen.dart';
import '../../features/items/shared_list_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/shell/home_shell.dart';
import '../sync/live_sync.dart';

/// Rebuilds the router's redirect whenever the session or circles change.
class _RouterRefresh extends ChangeNotifier {
  _RouterRefresh(Ref ref) {
    ref.listen(authControllerProvider, (_, __) => notifyListeners());
    ref.listen(currentCircleProvider, (_, __) => notifyListeners());
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _RouterRefresh(ref);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (context, state) {
      final loc = state.matchedLocation;
      String? to(String target) => loc == target ? null : target;

      final auth = ref.read(authControllerProvider);
      if (!auth.hasValue) return to('/splash'); // first load or error: the splash shows a retry
      if (auth.value == null) return loc.startsWith('/auth') ? null : '/auth/login';

      final circle = ref.read(currentCircleProvider);
      if (!circle.hasValue) return to('/splash');
      if (circle.value == null) return to('/onboarding');

      if (loc.startsWith('/auth') || loc == '/splash' || loc == '/onboarding') return '/list';
      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, __) => const SplashScreen()),
      GoRoute(path: '/auth/login', builder: (_, __) => const LoginScreen()),
      GoRoute(path: '/auth/register', builder: (_, __) => const RegisterScreen()),
      GoRoute(path: '/auth/reset', builder: (_, __) => const ResetPasswordScreen()),
      GoRoute(path: '/onboarding', builder: (_, __) => const OnboardingScreen()),
      GoRoute(path: '/circles/add', builder: (_, __) => const OnboardingScreen(addingAnother: true)),
      GoRoute(path: '/checkout', builder: (_, __) => const CheckoutScreen()),
      GoRoute(path: '/settings', builder: (_, __) => const SettingsScreen()),
      GoRoute(path: '/circle/requests', builder: (_, __) => const JoinRequestsScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => LiveSync(child: HomeShell(shell: shell)),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/list', builder: (_, __) => const SharedListScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/my', builder: (_, __) => const MyListScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/reports', builder: (_, __) => const ReportsScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/circle', builder: (_, __) => const CircleScreen())]),
        ],
      ),
    ],
  );
});
