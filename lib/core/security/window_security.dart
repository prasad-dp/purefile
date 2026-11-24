import 'dart:io';
import 'package:flutter/services.dart';

/// Manages window security flags (such as Android WindowManager.LayoutParams.FLAG_SECURE)
/// to prevent screen captures, video recording, and recent-app thumbnail leakage
/// when viewing private or decrypted content.
class WindowSecurity {
  WindowSecurity._();

  static const _channel = MethodChannel('com.purefile.purefile/security');

  /// Toggles FLAG_SECURE on the native Android window.
  /// No-op on unsupported platforms or when running in tests.
  static Future<void> setSecure(bool secure) async {
    try {
      if (!Platform.isAndroid) return;
      await _channel.invokeMethod('setSecure', {'secure': secure});
    } catch (_) {
      // Safe fallback if channel is unregistered or during widget tests
    }
  }
}
