import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/file_io.dart';

import '../../core/history/history_store.dart';
import '../../core/theme.dart';
import '../../core/tools.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../widgets/ad_banner_widget.dart';
import '../../widgets/ios_group.dart';

enum _HistoryItemAction { saveAs, rename }

/// Local outputs history (F19b): iOS grouped rows — tinted type-icon plates,
/// hairline separators, swipe-to-delete kept, crafted empty state.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}
class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  List<HistoryEntry>? _entries;
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final entries = await ref.read(historyProvider).load();
    if (mounted) setState(() => _entries = entries);
  }

  Future<void> _confirmClear() async {
    final loc = AppLocalizations.of(context)!;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(loc.historyClearTitle),
        content: Text(loc.historyClearBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(loc.historyClearConfirm),
          ),
        ],
      ),
    );
    if (yes ?? false) {
      await ref.read(historyProvider).clear();
      if (mounted) setState(() => _entries = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final allEntries = _entries;

    final entries = allEntries?.where((e) {
      if (_filter == 'pdf') return e.fileName.toLowerCase().endsWith('.pdf');
      if (_filter == 'images') {
        final n = e.fileName.toLowerCase();
        return n.endsWith('.jpg') ||
            n.endsWith('.jpeg') ||
            n.endsWith('.png') ||
            n.endsWith('.webp');
      }
      if (_filter == 'scan') return e.toolId == 'scan';
      if (_filter == 'zip') {
        return e.fileName.toLowerCase().endsWith('.zip') ||
            e.toolId == 'zip' ||
            e.toolId == 'zip_create' ||
            e.toolId == 'zip_extract';
      }
      return true;
    }).toList();

    return Scaffold(
      bottomNavigationBar: const AdBannerWidget(),
      appBar: AppBar(
        title: Text(loc.historyTitle),
        actions: [
          if (allEntries != null && allEntries.isNotEmpty)
            IconButton(
              tooltip: loc.historyClearTitle,
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: _confirmClear,
            ),
        ],
      ),
      body: switch (allEntries) {
        null => const Center(child: CircularProgressIndicator()),
        [] => _EmptyState(loc: loc),
        _ => Column(
            children: [
              // Filter chips bar
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    children: [
                      for (final f in [
                        ('all', 'All (${allEntries.length})'),
                        ('pdf', 'PDF (${allEntries.where((e) => e.fileName.toLowerCase().endsWith('.pdf')).length})'),
                        if (allEntries.any((e) => e.toolId == 'scan'))
                          ('scan', 'Scan (${allEntries.where((e) => e.toolId == 'scan').length})'),
                        ('images', 'Images (${allEntries.where((e) {
                          final n = e.fileName.toLowerCase();
                          return n.endsWith('.jpg') || n.endsWith('.jpeg') || n.endsWith('.png') || n.endsWith('.webp');
                        }).length})'),
                        if (allEntries.any((e) => e.fileName.toLowerCase().endsWith('.zip') || e.toolId == 'zip' || e.toolId == 'zip_create' || e.toolId == 'zip_extract'))
                          ('zip', 'ZIP (${allEntries.where((e) => e.fileName.toLowerCase().endsWith('.zip') || e.toolId == 'zip' || e.toolId == 'zip_create' || e.toolId == 'zip_extract').length})'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(f.$2),
                            selected: _filter == f.$1,
                            onSelected: (sel) {
                              if (sel) {
                                PfHaptics.tap();
                                setState(() => _filter = f.$1);
                              }
                            },
                            showCheckmark: false,
                            backgroundColor: Colors.transparent,
                            selectedColor: PfColors.primaryLight.withValues(alpha: 0.18),
                            side: BorderSide(
                              color: _filter == f.$1
                                  ? (Theme.of(context).brightness == Brightness.dark
                                      ? PfColors.primaryDark
                                      : PfColors.primaryLight)
                                  : Theme.of(context).dividerColor.withValues(alpha: 0.25),
                              width: 1.2,
                            ),
                            labelStyle: TextStyle(
                              fontSize: 12.5,
                              fontWeight: _filter == f.$1 ? FontWeight.w700 : FontWeight.w500,
                              color: _filter == f.$1
                                  ? (Theme.of(context).brightness == Brightness.dark
                                      ? PfColors.primaryDark
                                      : PfColors.primaryLight)
                                  : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: entries == null || entries.isEmpty
                    ? Center(
                        child: Text(
                          'No files matching "$_filter"',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 14,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.only(top: 4, bottom: 32),
                        itemCount: entries.length,
                        itemBuilder: (context, i) {
                          final e = entries[i];
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: pfGroupH, vertical: 4),
                            child: Dismissible(
                              key: ValueKey(
                                  '${e.path}-${e.createdAt.millisecondsSinceEpoch}'),
                              direction: DismissDirection.endToStart,
                              background: Container(
                                decoration: BoxDecoration(
                                  color: PfColors.error.withValues(alpha: 0.9),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.only(right: 24),
                                child: const Icon(Icons.delete_outline_rounded,
                                    color: Colors.white),
                              ),
                              onDismissed: (_) async {
                                setState(() {
                                  allEntries.remove(e);
                                });
                                await ref.read(historyProvider).remove(e.path);
                              },
                              child: Card(
                                child: ListTile(
                                  leading: _TypePlate(icon: _iconFor(e)),
                                  title: Text(
                                    e.fileName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  subtitle: Text(
                                    '${_toolLabel(e.toolId)} · ${_fmtBytes(e.sizeBytes)} · ${_fmtDate(e.createdAt)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: loc.share,
                                        icon: Icon(Icons.ios_share_rounded,
                                            size: 20,
                                            color: Theme.of(context).colorScheme.primary),
                                        onPressed: () => e.isDirectory
                                            ? _shareFolder(e)
                                            : SharePlus.instance.share(
                                                ShareParams(files: [XFile(e.path)]),
                                              ),
                                      ),
                                      PopupMenuButton<_HistoryItemAction>(
                                        icon: const Icon(Icons.more_vert_rounded, size: 20),
                                        tooltip: 'More actions',
                                        onSelected: (action) {
                                          switch (action) {
                                            case _HistoryItemAction.saveAs:
                                              _saveToDevice(e);
                                            case _HistoryItemAction.rename:
                                              _renameEntry(e);
                                          }
                                        },
                                        itemBuilder: (context) => [
                                          if (!e.isDirectory)
                                            const PopupMenuItem(
                                              value: _HistoryItemAction.saveAs,
                                              child: Row(
                                                children: [
                                                  Icon(Icons.download_rounded, size: 18),
                                                  SizedBox(width: 8),
                                                  Text('Save to Device'),
                                                ],
                                              ),
                                            ),
                                          const PopupMenuItem(
                                            value: _HistoryItemAction.rename,
                                            child: Row(
                                              children: [
                                                Icon(Icons.edit_rounded, size: 18),
                                                SizedBox(width: 8),
                                                Text('Rename'),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  onTap: () {
                                    PfHaptics.tap();
                                    _openEntry(e);
                                  },
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
      },
    );
  }

  Future<void> _openEntry(HistoryEntry e) async {
    final result = await OpenFilex.open(e.path);
    if (!mounted || result.type == ResultType.done) return;
    final msg = result.type == ResultType.noAppToOpen
        ? 'No app installed to open ${e.fileName}'
        : (result.message.isNotEmpty
            ? result.message
            : 'Could not open ${e.fileName}');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _saveToDevice(HistoryEntry e) async {
    final file = File(e.path);
    if (!file.existsSync()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('File not found'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    try {
      final bytes = await file.readAsBytes();
      final savePath = await FilePicker.platform.saveFile(
        dialogTitle: 'Save to Device',
        fileName: e.fileName,
        type: FileType.any,
        bytes: bytes,
      );
      if (savePath != null) {
        // On Android SAF, FilePicker.saveFile already writes [bytes] to the
        // returned content:// URI; only copy directly for filesystem paths.
        if (!savePath.startsWith('content://')) {
          final targetFile = File(savePath);
          if (!targetFile.existsSync() || targetFile.lengthSync() == 0) {
            await file.copy(savePath);
          }
        }
        final savedLabel = savePath.startsWith('content://')
            ? e.fileName
            : savePath.split(Platform.pathSeparator).last;
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved: $savedLabel'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Save error: $err'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _renameEntry(HistoryEntry e) async {
    final controller = TextEditingController(text: e.fileName);
    final formKey = GlobalKey<FormState>();

    final String? newName;
    try {
      newName = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Rename File'),
          content: Form(
            key: formKey,
            child: TextFormField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'New name',
                hintText: 'Enter new file name',
              ),
              validator: (val) {
                if (val == null || val.trim().isEmpty) return 'Name cannot be empty';
                if (RegExp(r'[\\/:*?"<>|\x00-\x1f]').hasMatch(val)) {
                  return 'Invalid characters in name';
                }
                return null;
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() ?? false) {
                  Navigator.of(ctx).pop(controller.text.trim());
                }
              },
              child: const Text('Rename'),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }

    if (newName != null && newName.trim().isNotEmpty && newName.trim() != e.fileName) {
      final cleanName = newName.trim();
      final FileSystemEntity oldEntity =
          e.isDirectory ? Directory(e.path) : File(e.path);
      if (!oldEntity.existsSync()) return;

      final dir = oldEntity.parent.path;
      final uniquePath = uniqueDestination(dir, cleanName);
      try {
        final renamed = await oldEntity.rename(uniquePath);
        final actualNewName = renamed.path.split(Platform.pathSeparator).last;
        final history = ref.read(historyProvider);
        await history.remove(e.path);
        await history.record(HistoryEntry(
          path: renamed.path,
          fileName: actualNewName,
          toolId: e.toolId,
          sizeBytes: e.sizeBytes,
          createdAt: e.createdAt,
          isDirectory: e.isDirectory,
        ));
        await _reload();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Renamed to $actualNewName')),
        );
      } catch (err) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Rename failed: $err')),
        );
      }
    }
  }

  Future<void> _shareFolder(HistoryEntry e) async {
    final dir = Directory(e.path);
    if (!dir.existsSync()) return;
    final files = dir.listSync().whereType<File>().take(20).toList();
    if (files.isEmpty) return;
    await SharePlus.instance.share(
      ShareParams(files: [for (final f in files) XFile(f.path)]),
    );
  }

  IconData _iconFor(HistoryEntry e) {
    if (e.isDirectory) return Icons.folder_zip_outlined;
    final n = e.fileName.toLowerCase();
    if (n.endsWith('.pdf')) return Icons.picture_as_pdf_outlined;
    if (n.endsWith('.png') ||
        n.endsWith('.jpg') ||
        n.endsWith('.jpeg') ||
        n.endsWith('.webp')) {
      return Icons.image_outlined;
    }
    if (n.endsWith('.zip')) return Icons.folder_zip_outlined;
    return Icons.insert_drive_file_outlined;
  }

  String _fmtBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _fmtDate(DateTime d) {
    final local = d.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final that = DateTime(local.year, local.month, local.day);
    final diff = today.difference(that).inDays;
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    if (diff == 0) return '$hh:$mm';
    if (diff == 1) return 'Yesterday $hh:$mm';
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')} $hh:$mm';
  }
}

/// Tinted type plate — softer than the settings plates (history rows repeat).
class _TypePlate extends StatelessWidget {
  const _TypePlate({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(icon, size: 19, color: scheme.primary),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.loc});

  final AppLocalizations loc;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.history_rounded,
                  size: 32, color: scheme.primary),
            ),
            const SizedBox(height: 16),
            Text(
              loc.historyEmpty,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                height: 1.4,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.tonalIcon(
              onPressed: () => context.go('/'),
              icon: const Icon(Icons.grid_view_rounded, size: 18),
              label: const Text('Browse Tools'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Titles come from the tool registry so they never drift from the grid.
String _toolLabel(String toolId) {
  for (final t in kPfTools) {
    if (t.id == toolId) return t.title;
  }
  return toolId;
}
