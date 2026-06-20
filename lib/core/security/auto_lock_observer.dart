import 'dart:async';

import 'package:flutter/widgets.dart';

/// Tracks user activity + lifecycle. When the vault has been idle for
/// [timeout] OR the app goes to the background, calls [onLock].
///
/// Wrap the app in [AutoLockListener] to feed pointer events back here.
class AutoLockObserver with WidgetsBindingObserver {
  AutoLockObserver({required this.onLock, required Duration timeout})
      : _timeout = timeout;

  final VoidCallback onLock;
  Duration _timeout;
  Timer? _timer;
  bool _enabled = false;

  void start() {
    _enabled = true;
    WidgetsBinding.instance.addObserver(this);
    _restart();
  }

  void stop() {
    _enabled = false;
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
  }

  void updateTimeout(Duration timeout) {
    _timeout = timeout;
    if (_enabled) _restart();
  }

  void poke() {
    if (_enabled) _restart();
  }

  void _restart() {
    _timer?.cancel();
    _timer = Timer(_timeout, () {
      if (_enabled) onLock();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_enabled) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      onLock();
    } else if (state == AppLifecycleState.resumed) {
      _restart();
    }
  }
}

/// Feeds every pointer event into the observer so it can reset its timer.
class AutoLockListener extends StatelessWidget {
  const AutoLockListener({
    super.key,
    required this.observer,
    required this.child,
  });

  final AutoLockObserver observer;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => observer.poke(),
      onPointerMove: (_) => observer.poke(),
      child: child,
    );
  }
}
