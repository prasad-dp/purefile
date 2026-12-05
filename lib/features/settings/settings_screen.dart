import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/ads/ad_service.dart';
import '../../core/app_version.dart';
import '../../core/appearance.dart';
import '../../core/errors.dart' show formatMb;
import '../../core/jobs/job_controller.dart';
import '../../core/monetization/monetization_providers.dart';
import '../../core/theme.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../widgets/ad_banner_widget.dart';
import '../../widgets/ios_group.dart';

/// Settings: iOS inset-grouped rows — appearance with the theme-mode
/// segmented control, storage & cache cleaner, privacy dashboard, and about.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  int? _tempCacheBytes;
  int? _outputsBytes;
  int? _outputsCount;
  bool _clearingCache = false;
  bool _showAd = false;
  bool _privacyOptionsRequired = false;

  @override
  void initState() {
    super.initState();
    _checkSettingsAdFrequency();
    _checkPrivacyOptions();
    _refreshStorage();
  }

  Future<void> _checkPrivacyOptions() async {
    final required = await AdService.instance.isPrivacyOptionsRequired();
    if (mounted && required != _privacyOptionsRequired) {
      setState(() => _privacyOptionsRequired = required);
    }
  }

  Future<void> _checkSettingsAdFrequency() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final count = (prefs.getInt('pf_settings_open_count') ?? 0) + 1;
      await prefs.setInt('pf_settings_open_count', count);
      // Display ad banner once every 3 times the user opens settings.
      if (mounted && count % 3 == 0) {
        setState(() => _showAd = true);
      }
    } catch (_) {}
  }

  Future<(int bytes, int count)> _measureDirectory(Directory dir) async {
    var bytes = 0;
    var count = 0;
    if (!await dir.exists()) return (0, 0);
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        try {
          bytes += await entity.length();
          count++;
        } catch (_) {}
      }
    }
    return (bytes, count);
  }

  Future<void> _refreshStorage() async {
    var tempBytes = 0;
    try {
      final tempDir = await getTemporaryDirectory();
      tempBytes += (await _measureDirectory(tempDir)).$1;
      final docs = await getApplicationDocumentsDirectory();
      final scanSession =
          Directory('${docs.path}${Platform.pathSeparator}scan_session');
      tempBytes += (await _measureDirectory(scanSession)).$1;
    } catch (_) {}

    var outBytes = 0;
    var outCount = 0;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final outDir = Directory('${docs.path}${Platform.pathSeparator}outputs');
      final measured = await _measureDirectory(outDir);
      outBytes = measured.$1;
      outCount = measured.$2;
    } catch (_) {}

    if (mounted) {
      setState(() {
        _tempCacheBytes = tempBytes;
        _outputsBytes = outBytes;
        _outputsCount = outCount;
      });
    }
  }

  Future<void> _clearCache() async {
    setState(() => _clearingCache = true);
    try {
      final tempDir = await getTemporaryDirectory();
      if (await tempDir.exists()) {
        await for (final entity in tempDir.list(followLinks: false)) {
          try {
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      }
      final docs = await getApplicationDocumentsDirectory();
      final scanSession =
          Directory('${docs.path}${Platform.pathSeparator}scan_session');
      if (await scanSession.exists()) {
        await scanSession.delete(recursive: true);
      }
      ref.read(jobFlowProvider.notifier).reset();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Temporary cache cleared'),
            duration: Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _clearingCache = false);
        unawaited(_refreshStorage());
      }
    }
  }

  Future<void> _clearOutputs() async {
    final loc = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(loc.clearOutputsTitle),
        content: Text(loc.clearOutputsBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(loc.clearOutputsConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}${Platform.pathSeparator}outputs');
      if (await dir.exists()) {
        await for (final entity in dir.list(followLinks: false)) {
          try {
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      } else {
        await dir.create(recursive: true);
      }
      ref.read(jobFlowProvider.notifier).reset();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Saved output files removed'),
            duration: Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) unawaited(_refreshStorage());
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final mode = ref.watch(themeModeProvider);
    final isPro = ref.watch(isProProvider);
    final versionLabel = ref
        .watch(appVersionProvider)
        .maybeWhen(data: (info) => info.display, orElse: () => '');

    return Scaffold(
      bottomNavigationBar: (!isPro && _showAd) ? const AdBannerWidget() : null,
      appBar: AppBar(title: Text(loc.settingsTitle)),
      body: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 32),
        children: [
          const PfSectionHeader('Membership'),
          PfSection(
            child: PfGroupItem(
              title: isPro ? 'PureFile Pro Active' : 'Upgrade to PureFile Pro',
              subtitle: isPro
                  ? 'All features unlocked · 100% ad-free'
                  : '500 MB file cap, 100-file batches, zero ads',
              leading: const _IconPlate(
                icon: Icons.workspace_premium_rounded,
                color: Color(0xFFF59E0B),
              ),
              trailing: isPro
                  ? const Icon(Icons.verified_rounded, color: Color(0xFF10B981))
                  : const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push('/pro'),
              first: true,
              last: true,
            ),
          ),
          PfSectionHeader(loc.appearanceSection),
          PfSection(
            child: Column(
              children: [
                PfGroupItem(
                  title: loc.appearanceMode,
                  subtitle: loc.appearanceModeBody,
                  leading: const _IconPlate(
                    icon: Icons.contrast_rounded,
                    color: PfColors.primaryLight,
                  ),
                  first: true,
                  last: true,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: SegmentedButton<ThemeMode>(
                    segments: [
                      ButtonSegment(
                        value: ThemeMode.system,
                        icon: Icon(_modeIcon(ThemeMode.system), size: 18),
                        label: Text(_modeLabel(loc, ThemeMode.system)),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        icon: Icon(_modeIcon(ThemeMode.light), size: 18),
                        label: Text(_modeLabel(loc, ThemeMode.light)),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        icon: Icon(_modeIcon(ThemeMode.dark), size: 18),
                        label: Text(_modeLabel(loc, ThemeMode.dark)),
                      ),
                    ],
                    selected: {mode},
                    showSelectedIcon: false,
                    onSelectionChanged: (selection) {
                      PfHaptics.tap();
                      ref
                          .read(themeModeProvider.notifier)
                          .setMode(selection.first);
                    },
                  ),
                ),
              ],
            ),
          ),
          const PfSectionHeader('Storage & Cache'),
          if (_tempCacheBytes != null && _outputsBytes != null && ((_tempCacheBytes! + _outputsBytes!) > 0))
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      height: 8,
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFF2C2C2E)
                          : const Color(0xFFE5E5EA),
                      child: Row(
                        children: [
                          if (_tempCacheBytes! > 0)
                            Flexible(
                              flex: (_tempCacheBytes! ~/ 1024).clamp(1, 10000),
                              child: Container(color: PfColors.warning),
                            ),
                          if (_outputsBytes! > 0)
                            Flexible(
                              flex: (_outputsBytes! ~/ 1024).clamp(1, 10000),
                              child: Container(color: PfColors.categoryZip),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: PfColors.warning,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Cache: ${formatMb(_tempCacheBytes!)}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: PfColors.categoryZip,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Outputs: ${formatMb(_outputsBytes!)}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          PfSection(
            child: Column(
              children: [
                PfGroupItem(
                  title: 'Temporary Cache',
                  subtitle: _tempCacheBytes == null
                      ? loc.storageCalculating
                      : '${formatMb(_tempCacheBytes!)} · Cached buffers & temporary files',
                  leading: const _IconPlate(
                    icon: Icons.cleaning_services_rounded,
                    color: PfColors.warning,
                  ),
                  trailing: _clearingCache
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : TextButton(
                          onPressed:
                              (_tempCacheBytes ?? 0) == 0 ? null : _clearCache,
                          child: const Text('Clean'),
                        ),
                  first: true,
                ),
                PfGroupItem(
                  title: loc.storageOutputsTitle,
                  subtitle: _outputsBytes == null
                      ? loc.storageCalculating
                      : loc.storageOutputsBody(
                          _outputsCount ?? 0,
                          formatMb(_outputsBytes ?? 0),
                        ),
                  leading: const _IconPlate(
                    icon: Icons.folder_open_rounded,
                    color: PfColors.categoryZip,
                  ),
                  trailing: TextButton(
                    onPressed:
                        (_outputsCount ?? 0) == 0 ? null : _clearOutputs,
                    child: Text(loc.clearOutputsAction),
                  ),
                  last: true,
                ),
              ],
            ),
          ),
          PfSection(
            child: Column(
              children: [
                PfGroupItem(
                  title: loc.privacyDashboard,
                  subtitle: loc.privacyDashboardBody,
                  leading: const _IconPlate(
                    icon: Icons.verified_user_rounded,
                    color: PfColors.success,
                  ),
                  showChevron: true,
                  first: true,
                  last: !(!isPro && _privacyOptionsRequired),
                  onTap: () => context.push('/privacy'),
                ),
                if (!isPro && _privacyOptionsRequired)
                  PfGroupItem(
                    title: 'Ad privacy options',
                    subtitle: 'Manage personalized ad consent preferences',
                    leading: const _IconPlate(
                      icon: Icons.privacy_tip_rounded,
                      color: PfColors.primaryLight,
                    ),
                    showChevron: true,
                    last: true,
                    onTap: () {
                      PfHaptics.tap();
                      AdService.instance.showPrivacyOptionsForm();
                    },
                  ),
              ],
            ),
          ),
          PfSection(
            child: PfGroupItem(
              title: loc.aboutTitle,
              subtitle: versionLabel.isEmpty
                  ? 'On-device file processing · no accounts, no uploads'
                  : loc.aboutBody(versionLabel),
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.asset(
                  'assets/brand/icon_1024.png',
                  width: 32,
                  height: 32,
                  fit: BoxFit.cover,
                ),
              ),
              first: true,
              last: true,
            ),
          ),
        ],
      ),
    );
  }
}

IconData _modeIcon(ThemeMode mode) => switch (mode) {
      ThemeMode.system => Icons.brightness_auto_outlined,
      ThemeMode.light => Icons.light_mode_outlined,
      ThemeMode.dark => Icons.dark_mode_outlined,
    };

String _modeLabel(AppLocalizations loc, ThemeMode mode) => switch (mode) {
      ThemeMode.system => loc.appearanceAuto,
      ThemeMode.light => loc.appearanceLight,
      ThemeMode.dark => loc.appearanceDark,
    };

/// iOS-style tinted rounded icon plate for group rows.
class _IconPlate extends StatelessWidget {
  const _IconPlate({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, size: 18, color: Colors.white),
    );
  }
}
