import 'dart:io';
import 'package:flutter/services.dart';

/// Manages window security flags (such as Android WindowManager.LayoutParams.FLAG_SECURE)
/// to prevent screen captures, video recording, and recent-app thumbnail leakage
/// when viewing private or decrypted content.
class WindowSecurity {
  WindowSecurity._();

  static const _channel = MethodChannel('com.purefile.toolbox/security');
  static int _secureRefCount = 0;

  /// Toggles FLAG_SECURE on the native Android window using reference counting
  /// so nested secure views (e.g. VaultScreen → VaultFileViewer) keep the
  /// window protected until all secure views have closed.
  /// No-op on unsupported platforms or when running in tests.
  static Future<void> setSecure(bool secure) async {
    final bool shouldEnable;
    if (secure) {
      _secureRefCount++;
      shouldEnable = true;
    } else {
      if (_secureRefCount > 0) _secureRefCount--;
      shouldEnable = _secureRefCount > 0;
    }
    try {
      if (!Platform.isAndroid) return;
      await _channel.invokeMethod('setSecure', {'secure': shouldEnable});
    } catch (_) {
      // Safe fallback if channel is unregistered or during widget tests
    }
  }
}
