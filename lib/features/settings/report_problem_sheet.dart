import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/app_version.dart';
import '../../core/privacy/crash_log_store.dart';
import '../../core/theme.dart';

/// Modal bottom sheet allowing users to report issues and view/share
/// diagnostic crash logs safely without leaking telemetry.
class ReportProblemSheet extends ConsumerStatefulWidget {
  const ReportProblemSheet({super.key});

  /// Surfaces the problem report modal bottom sheet.
  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => const ReportProblemSheet(),
    );
  }

  @override
  ConsumerState<ReportProblemSheet> createState() => _ReportProblemSheetState();
}

class _ReportProblemSheetState extends ConsumerState<ReportProblemSheet> {
  List<CrashEntry>? _entries;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadEntries();
  }

  Future<void> _loadEntries() async {
    try {
      final entries = await ref.read(crashLogStoreProvider).load();
      if (mounted) {
        setState(() {
          _entries = entries;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _shareDiagnostics() async {
    final entries = _entries ?? [];
    final appVersion = await ref.read(appVersionProvider.future);
    final buffer = StringBuffer();
    buffer.writeln('=== PureFile Diagnostic & Bug Report ===');
    if (appVersion.display.isNotEmpty) {
      buffer.writeln('App Version: ${appVersion.display}');
    }
    buffer.writeln(
      'Platform: ${kIsWeb ? 'Web' : Platform.operatingSystem} ${kIsWeb ? '' : Platform.operatingSystemVersion}',
    );
    buffer.writeln('Timestamp: ${DateTime.now().toIso8601String()}');
    buffer.writeln('');
    if (entries.isEmpty) {
      buffer.writeln('No local crashes or unhandled errors recorded.');
    } else {
      buffer.writeln('--- Recent Crash Logs (${entries.length} recorded) ---');
      for (final e in entries) {
        buffer.writeln('${e.at.toIso8601String()} [${e.source}] ${e.message}');
      }
    }
    await SharePlus.instance.share(
      ShareParams(
        text: buffer.toString(),
        subject: 'PureFile Bug & Diagnostic Report',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = _entries?.length ?? 0;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: PfColors.primaryLight.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.support_agent_rounded,
                    color: PfColors.primaryLight,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Report a Problem',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Feedback & local diagnostics',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.brightness == Brightness.dark
                    ? const Color(0xFF1C1C1E)
                    : const Color(0xFFF2F2F7),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.lock_outline_rounded,
                    size: 18,
                    color: PfColors.success,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'PureFile collects zero remote telemetry. Diagnostic logs are stored only on this device and are only shared if you send them.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  count > 0
                      ? Icons.error_outline_rounded
                      : Icons.check_circle_outline_rounded,
                  color: count > 0 ? PfColors.warning : PfColors.success,
                ),
                title: Text(
                  count > 0
                      ? '$count issue${count == 1 ? '' : 's'} recorded locally'
                      : 'No crashes recorded',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  count > 0
                      ? 'Tap to inspect or clear error log'
                      : 'Everything has been running smoothly',
                  style: theme.textTheme.bodySmall,
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.of(context).pop();
                  context.push('/privacy/crash-log');
                },
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _shareDiagnostics,
                  icon: const Icon(Icons.share_rounded, size: 18),
                  label: const Text('Share Diagnostic Report'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
