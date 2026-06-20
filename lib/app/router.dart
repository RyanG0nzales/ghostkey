import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/entry/entry_detail_screen.dart';
import '../features/generator/generator_screen.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/unlock/unlock_screen.dart';
import '../features/vault/vault_list_screen.dart';
import 'providers.dart';

class AppRoutes {
  static const onboarding = '/onboarding';
  static const unlock = '/unlock';
  static const vault = '/vault';
  static const entryNew = '/vault/new';
  static const generator = '/generator';
  static const settings = '/settings';
}

GoRouter buildRouter(WidgetRef ref) {
  return GoRouter(
    initialLocation: AppRoutes.unlock,
    redirect: (context, state) async {
      final hasVault = await ref.read(secureStoreProvider).hasVault();
      final session = ref.read(vaultSessionProvider);
      final loc = state.matchedLocation;

      if (!hasVault) {
        return loc == AppRoutes.onboarding ? null : AppRoutes.onboarding;
      }
      if (session == null) {
        return loc == AppRoutes.unlock ? null : AppRoutes.unlock;
      }
      if (loc == AppRoutes.unlock || loc == AppRoutes.onboarding) {
        return AppRoutes.vault;
      }
      return null;
    },
    refreshListenable: _RouterRefresh(ref),
    routes: [
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (_, _) => const OnboardingScreen(),
      ),
      GoRoute(
        path: AppRoutes.unlock,
        builder: (_, _) => const UnlockScreen(),
      ),
      GoRoute(
        path: AppRoutes.vault,
        builder: (_, _) => const VaultListScreen(),
      ),
      GoRoute(
        path: AppRoutes.entryNew,
        builder: (_, _) => const EntryDetailScreen(entryId: null),
      ),
      GoRoute(
        path: '/vault/:id',
        builder: (_, state) =>
            EntryDetailScreen(entryId: state.pathParameters['id']),
      ),
      GoRoute(
        path: AppRoutes.generator,
        builder: (_, _) => const GeneratorScreen(),
      ),
      GoRoute(
        path: AppRoutes.settings,
        builder: (_, _) => const SettingsScreen(),
      ),
    ],
  );
}

/// Bridges Riverpod state into GoRouter so unlock/lock transitions trigger a
/// redirect re-evaluation.
class _RouterRefresh extends ChangeNotifier {
  _RouterRefresh(WidgetRef ref) {
    ref.listen(vaultSessionProvider, (_, _) => notifyListeners());
  }
}
