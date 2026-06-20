import 'dart:io';

import 'package:screen_protector/screen_protector.dart';

/// Android already sets FLAG_SECURE in MainActivity (covers the whole app).
/// On iOS we toggle screen-capture protection on a per-screen basis.
class ScreenSecurity {
  const ScreenSecurity();

  Future<void> enable() async {
    if (!Platform.isIOS) return;
    try {
      await ScreenProtector.preventScreenshotOn();
      await ScreenProtector.protectDataLeakageOn();
    } catch (_) {
      // Ignore — best-effort. Vault is still encrypted at rest.
    }
  }

  Future<void> disable() async {
    if (!Platform.isIOS) return;
    try {
      await ScreenProtector.preventScreenshotOff();
      await ScreenProtector.protectDataLeakageOff();
    } catch (_) {}
  }
}
