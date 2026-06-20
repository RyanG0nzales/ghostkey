import 'dart:async';

import 'package:flutter/services.dart';

/// Copies a sensitive value to the clipboard and clears it after a timeout —
/// but only if our own value is still on the clipboard (don't clobber the
/// user's later copy).
class ClipboardGuard {
  ClipboardGuard();

  Timer? _timer;

  Future<void> copyEphemeral(
    String value, {
    Duration ttl = const Duration(seconds: 30),
  }) async {
    await Clipboard.setData(ClipboardData(text: value));
    _timer?.cancel();
    _timer = Timer(ttl, () async {
      final current = await Clipboard.getData(Clipboard.kTextPlain);
      if (current?.text == value) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    });
  }

  void cancel() => _timer?.cancel();
}
