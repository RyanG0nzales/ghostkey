import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'app/providers.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'core/security/auto_lock_observer.dart';
import 'core/security/screen_security.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  // Lock orientation to portrait — vault UIs don't benefit from landscape and
  // it removes a class of input-method oddities on tablets.
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
  ]);
  await const ScreenSecurity().enable();
  runApp(const ProviderScope(child: GhostKeyApp()));
}

class GhostKeyApp extends ConsumerStatefulWidget {
  const GhostKeyApp({super.key});

  @override
  ConsumerState<GhostKeyApp> createState() => _GhostKeyAppState();
}

class _GhostKeyAppState extends ConsumerState<GhostKeyApp> {
  late final _router = buildRouter(ref);
  late final AutoLockObserver _observer = AutoLockObserver(
    timeout: const Duration(seconds: 60),
    onLock: _lock,
  );

  @override
  void initState() {
    super.initState();
    _observer.start();
    // Sync the auto-lock timeout with settings as it loads/changes.
    ref.listenManual<dynamic>(settingsProvider, (_, next) {
      _observer.updateTimeout(Duration(seconds: next.autoLockSeconds));
    });
  }

  void _lock() {
    if (ref.read(vaultSessionProvider) != null) {
      ref.read(vaultSessionProvider.notifier).state = null;
    }
  }

  @override
  void dispose() {
    _observer.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    return AutoLockListener(
      observer: _observer,
      child: MaterialApp.router(
        title: 'GhostKey',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: settings.themeMode,
        routerConfig: _router,
      ),
    );
  }
}
