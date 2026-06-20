import 'dart:io';

import 'package:flutter/services.dart';

/// Detects whether Android Developer Options or ADB are currently enabled.
/// On iOS this always returns `false` — Apple does not expose Developer Mode
/// state to apps, and iOS sandboxing blocks the equivalent attack surface.
class DeveloperModeDetector {
  const DeveloperModeDetector();

  static const MethodChannel _channel = MethodChannel('ghostkey/security');

  Future<DeveloperModeState> read() async {
    if (!Platform.isAndroid) return const DeveloperModeState.safe();
    try {
      final dev = await _channel.invokeMethod<bool>('isDeveloperModeEnabled');
      final adb = await _channel.invokeMethod<bool>('isAdbEnabled');
      return DeveloperModeState(
        developerOptionsEnabled: dev ?? false,
        adbEnabled: adb ?? false,
      );
    } catch (_) {
      // If the channel is missing (older build of the app) we fail open —
      // we don't want to false-positive lock the user out.
      return const DeveloperModeState.safe();
    }
  }
}

class DeveloperModeState {
  const DeveloperModeState({
    required this.developerOptionsEnabled,
    required this.adbEnabled,
  });

  const DeveloperModeState.safe()
      : developerOptionsEnabled = false,
        adbEnabled = false;

  final bool developerOptionsEnabled;
  final bool adbEnabled;

  bool get anyEnabled => developerOptionsEnabled || adbEnabled;
}
