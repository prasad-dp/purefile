import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Runtime app version read dynamically from Android PackageManager / iOS Bundle
/// (sourced automatically from `pubspec.yaml` at build time).
class AppVersionInfo {
  const AppVersionInfo({
    required this.version,
    required this.buildNumber,
  });

  final String version;
  final String buildNumber;

  /// Human-readable display label, e.g. `1.0.1 (2)` or `1.0.1`.
  String get display {
    final v = version.trim();
    final b = buildNumber.trim();
    if (v.isEmpty) return '';
    if (b.isEmpty) return v;
    return '$v ($b)';
  }
}

/// Loads the installed app version dynamically at runtime.
final appVersionProvider = FutureProvider<AppVersionInfo>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return AppVersionInfo(
      version: info.version,
      buildNumber: info.buildNumber,
    );
  } catch (_) {
    return const AppVersionInfo(version: '', buildNumber: '');
  }
});
