import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';

import '../../core/jobs/job_controller.dart';
import '../../core/security/window_security.dart';
import '../../core/theme.dart' show PfColors;
import 'package:flutter/services.dart';
import '../../core/vault/vault_crypto.dart';
import '../../core/vault/vault_store.dart';
import '../../l10n/generated/app_localizations.dart';
import 'vault_file_viewer.dart';
import 'vault_session.dart';

/// Private Vault (feature 14): setup → lock screens → encrypted file list.
/// The session controller owns all state; this widget is views + intents.
class VaultScreen extends ConsumerStatefulWidget {
  const VaultScreen({super.key});

  @override
  ConsumerState<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends ConsumerState<VaultScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Secure vault contents from screen captures and task thumbnails
    WindowSecurity.setSecure(true);
    // Attach after the first frame: attach() does sync disk probes and the
    // session must exist before any phase call. Gate stays default (device).
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final docs = await appDocumentsPath();
      if (!mounted) return;
      ref.read(vaultSessionProvider.notifier).attach(
            rootDir:
                '$docs${Platform.pathSeparator}vault',
          );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WindowSecurity.setSecure(false);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final session = ref.read(vaultSessionProvider.notifier);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      session.onBackground();
    } else if (state == AppLifecycleState.resumed) {
      session.onForeground();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(vaultSessionProvider);
    _showErrorIfAny(state);

    return PopScope(
      canPop: true,
      child: Scaffold(
        appBar: _appBar(context, ref, state),
        body: switch (state.phase) {
          VaultPhase.uninitialized => const _SetupView(),
          VaultPhase.lockedHard => const _HardLockedView(),
          VaultPhase.lockedSoft => const _SoftLockedView(),
          VaultPhase.unlocked => _UnlockedView(items: state.items),
        },
      ),
    );
  }

  PreferredSizeWidget _appBar(
    BuildContext context,
    WidgetRef ref,
    VaultSessionState state,
  ) {
    final loc = AppLocalizations.of(context)!;
    final session = ref.read(vaultSessionProvider.notifier);
    return AppBar(
      title: Text(loc.vaultTitle),
      actions: [
        if (state.phase == VaultPhase.unlocked) ...[
          IconButton(
            tooltip: loc.vaultLockNow,
            icon: const Icon(Icons.lock_rounded),
            onPressed: () =>
                session.lockNow(soft: state.items.isNotEmpty),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'destroy') _confirmDestroy(context, ref);
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'destroy',
                child: Text(loc.vaultDestroy),
              ),
            ],
          ),
        ],
      ],
    );
  }

  void _showErrorIfAny(VaultSessionState state) {
    final error = state.lastError;
    if (error == null || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
      ref.read(vaultSessionProvider.notifier).clearError();
    });
  }

  Future<void> _confirmDestroy(BuildContext context, WidgetRef ref) async {
    final loc = AppLocalizations.of(context)!;
    final controller = TextEditingController();
    final String? secret;
    try {
      secret = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(loc.vaultDestroy),
          content: TextField(
            controller: controller,
            obscureText: true,
            decoration: InputDecoration(
              labelText: loc.vaultSecretLabel,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(loc.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(controller.text),
              child: Text(loc.vaultDestroy),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
    if (secret == null || secret.isEmpty || !mounted) return;
    await ref.read(vaultSessionProvider.notifier).reset(secret);
  }
}

/// Open vault: encrypted file list + import / export / remove.
class _UnlockedView extends ConsumerStatefulWidget {
  const _UnlockedView({required this.items});

  final List<VaultItem> items;

  @override
  ConsumerState<_UnlockedView> createState() => _UnlockedViewState();
}

class _UnlockedViewState extends ConsumerState<_UnlockedView> {
  Future<void> _import() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.any);
    final path = result?.files.single.path;
    if (path == null) return;
    if (!mounted) return;
    await ref.read(vaultSessionProvider.notifier).importFile(path);
  }

  /// Secure in-memory view: for PDFs and Images, decrypts directly into RAM
  /// with zero disk footprint and renders in the in-app viewer with FLAG_SECURE.
  /// For other types, provides an explicit privacy prompt before external viewing.
  Future<void> _view(VaultItem item) async {
    final ext = item.name.contains('.')
        ? item.name.split('.').last.toLowerCase()
        : '';
    final isImage = const ['jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'].contains(ext);
    final isPdf = ext == 'pdf';

    if (isImage || isPdf) {
      final bytes = await ref.read(vaultSessionProvider.notifier).getItemBytes(item.id);
      if (bytes == null || !mounted) return;

      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (context) => VaultFileViewer(
            item: item,
            bytes: bytes,
            isPdf: isPdf,
            onSaveBack: () => _saveBack(item),
            onRemove: () => _remove(item),
            onOpenExternal: () async {
              final path = await ref.read(vaultSessionProvider.notifier).viewItem(item.id);
              if (path != null) await OpenFilex.open(path);
            },
          ),
        ),
      );
    } else {
      final loc = AppLocalizations.of(context)!;
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(loc.vaultViewerUnsupportedTitle),
          content: Text(loc.vaultViewerUnsupportedBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(loc.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(loc.open),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
      final path = await ref.read(vaultSessionProvider.notifier).viewItem(item.id);
      if (path == null || !mounted) return;
      await OpenFilex.open(path);
    }
  }

  /// Type-aware save-back: the OS save dialog starts in the type-matching
  /// collection (Pictures for images, Documents for PDFs …) and the file is
  /// written wherever the user picks. The vault copy stays encrypted.
  Future<void> _saveBack(VaultItem item) async {
    final path = await ref
        .read(vaultSessionProvider.notifier)
        .saveItemBack(item.id, item.name);
    if (!mounted) return;
    if (path != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                AppLocalizations.of(context)!.vaultExportDone(item.name))),
      );
    }
  }

  Future<void> _remove(VaultItem item) async {
    final loc = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(loc.vaultRemoveTitle),
        content: Text(loc.vaultRemoveBody(item.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(loc.vaultRemoveConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(vaultSessionProvider.notifier).remove(item.id);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final busy = ref.watch(vaultSessionProvider).busy;
    if (widget.items.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.folder_special_rounded,
                size: 64, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                loc.vaultEmpty,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: busy ? null : _import,
              icon: const Icon(Icons.add_rounded),
              label: Text(loc.vaultImport),
            ),
          ],
        ),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: busy ? null : _import,
              icon: const Icon(Icons.add_rounded),
              label: Text(loc.vaultImport),
            ),
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: widget.items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, i) {
              final item = widget.items[i];
              return Card(
                child: ListTile(
                  leading: Icon(_iconFor(item),
                      color: Theme.of(context).colorScheme.primary),
                  title: Text(item.name,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(_subtitle(loc, item)),
                  // Tap = view in place (decrypt → OS viewer).
                  onTap: busy ? null : () => _view(item),
                  trailing: busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : PopupMenuButton<String>(
                          onSelected: (v) => switch (v) {
                                'save' => _saveBack(item),
                                'remove' => _remove(item),
                                _ => null,
                              },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'save',
                              child: Text(loc.vaultSaveBack),
                            ),
                            PopupMenuItem(
                              value: 'remove',
                              child: Text(loc.vaultRemoveConfirm),
                            ),
                          ],
                        ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  String _subtitle(AppLocalizations loc, VaultItem item) {
    final kb = item.sizeBytes / 1024;
    final size = kb >= 1024
        ? '${(kb / 1024).toStringAsFixed(1)} MB'
        : '${kb.round()} KB';
    return '$size · ${loc.vaultEncryptedNote}';
  }

  /// Type-flavored icon so the list reads like a file browser.
  IconData _iconFor(VaultItem item) {
    final n = item.name.toLowerCase();
    if (n.endsWith('.pdf')) return Icons.picture_as_pdf_outlined;
    if (n.endsWith('.png') || n.endsWith('.jpg') || n.endsWith('.jpeg') ||
        n.endsWith('.webp') || n.endsWith('.heic')) {
      return Icons.image_outlined;
    }
    if (n.endsWith('.zip')) return Icons.folder_zip_outlined;
    if (n.endsWith('.mp4') || n.endsWith('.mov')) return Icons.movie_outlined;
    if (n.endsWith('.mp3') || n.endsWith('.m4a') || n.endsWith('.wav')) {
      return Icons.audiotrack_outlined;
    }
    return Icons.enhanced_encryption_rounded;
  }
}

/// First run: choose a secret, mandatory security questions, and master recovery key.
class _SetupView extends ConsumerStatefulWidget {
  const _SetupView();

  @override
  ConsumerState<_SetupView> createState() => _SetupViewState();
}

class _SetupViewState extends ConsumerState<_SetupView> {
  final _secret = TextEditingController();
  final _confirm = TextEditingController();
  final _ans1 = TextEditingController();
  final _ans2 = TextEditingController();

  late final String _recoveryKey;
  late String _q1;
  late String _q2;

  bool _obscure = true;
  bool _confirmedKeySaved = false;

  @override
  void initState() {
    super.initState();
    _recoveryKey = VaultCrypto.newRecoveryKey();
    _q1 = VaultStore.presetQuestions[0];
    _q2 = VaultStore.presetQuestions[1];
  }

  @override
  void dispose() {
    _secret.dispose();
    _confirm.dispose();
    _ans1.dispose();
    _ans2.dispose();
    super.dispose();
  }

  void _onCreate() async {
    final s = _secret.text;
    final c = _confirm.text;
    final a1 = _ans1.text.trim();
    final a2 = _ans2.text.trim();

    if (s.length < 8) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Password must be at least 8 characters')),
      );
      return;
    }
    if (s != c) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Passwords do not match')),
      );
      return;
    }
    if (_q1 == _q2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please choose two different security questions')),
      );
      return;
    }
    if (a1.length < 2 || a2.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Both security questions are mandatory (min 2 chars)')),
      );
      return;
    }
    if (!_confirmedKeySaved) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please confirm you have saved your master recovery key')),
      );
      return;
    }

    final ok = await ref.read(vaultSessionProvider.notifier).initialize(
      s,
      c,
      questions: [
        SecurityQuestionAnswer(question: _q1, answer: a1),
        SecurityQuestionAnswer(question: _q2, answer: a2),
      ],
      recoveryKey: _recoveryKey,
    );

    if (ok && mounted) {
      _secret.clear();
      _confirm.clear();
      _ans1.clear();
      _ans2.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final busy = ref.watch(vaultSessionProvider).busy;
    final scheme = Theme.of(context).colorScheme;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  gradient: PfColors.heroGradient,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: PfColors.primaryLight.withValues(alpha: 0.3),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: const Icon(Icons.shield_rounded, size: 38, color: Colors.white),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              loc.vaultSetupTitle,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              loc.vaultSetupBody,
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                color: scheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),

            // --- Password Section ---
            Text(
              'Vault Password',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _secret,
              obscureText: _obscure,
              enableSuggestions: false,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: loc.vaultSecretLabel,
                helperText: loc.vaultSecretHint,
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  icon: Icon(_obscure
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _confirm,
              obscureText: _obscure,
              enableSuggestions: false,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: loc.vaultSecretConfirm,
                prefixIcon: const Icon(Icons.lock_reset_rounded),
              ),
            ),
            const SizedBox(height: 28),

            // --- Security Questions Section ---
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.help_outline_rounded,
                          color: scheme.primary, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        'Security Questions (Mandatory)',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Select 2 different questions. Used to recover access if you forget your password.',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    value: _q1,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Security Question 1',
                      border: OutlineInputBorder(),
                    ),
                    items: VaultStore.presetQuestions
                        .map((q) => DropdownMenuItem(
                              value: q,
                              child: Text(
                                q,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _q1 = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _ans1,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Answer 1 (not case-sensitive)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    value: _q2,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Security Question 2',
                      border: OutlineInputBorder(),
                    ),
                    items: VaultStore.presetQuestions
                        .map((q) => DropdownMenuItem(
                              value: q,
                              child: Text(
                                q,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _q2 = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _ans2,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: 'Answer 2 (not case-sensitive)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // --- Master Recovery Key Section ---
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.vpn_key_rounded,
                          color: scheme.primary, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        'Master Recovery Key',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Save this key securely. If you forget both password & answers, it is your only way to restore your vault.',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            _recoveryKey,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              letterSpacing: 1.1,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.copy_rounded, size: 20),
                          tooltip: 'Copy Key',
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: _recoveryKey));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content:
                                    Text('Recovery key copied to clipboard'),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    value: _confirmedKeySaved,
                    onChanged: (v) =>
                        setState(() => _confirmedKeySaved = v ?? false),
                    title: const Text(
                      'I have saved my master recovery key in a secure place',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                    ),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),

            FilledButton(
              onPressed: busy ? null : _onCreate,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: Text(loc.vaultCreate),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fully locked: secret entry, attempt throttling, forgot password & emergency reset.
class _HardLockedView extends ConsumerStatefulWidget {
  const _HardLockedView();

  @override
  ConsumerState<_HardLockedView> createState() => _HardLockedViewState();
}

class _HardLockedViewState extends ConsumerState<_HardLockedView> {
  final _secret = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _secret.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final sessionState = ref.watch(vaultSessionProvider);
    final busy = sessionState.busy;
    final isLockedOut = sessionState.isLockedOut;
    final scheme = Theme.of(context).colorScheme;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  gradient: PfColors.heroGradient,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: PfColors.primaryLight.withValues(alpha: 0.3),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: const Icon(Icons.lock_rounded,
                    size: 40, color: Colors.white),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              loc.vaultLockedTitle,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),

            // Lockout countdown banner
            if (isLockedOut) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: scheme.error.withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.hourglass_top_rounded,
                        color: scheme.onErrorContainer),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Too many failed attempts.\nTry again in ${sessionState.lockoutRemainingSeconds}s',
                        style: TextStyle(
                          color: scheme.onErrorContainer,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ] else if (sessionState.failedAttempts > 0) ...[
              Text(
                '${sessionState.failedAttempts}/5 failed attempts (lockout after 5)',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: scheme.error,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
            ],

            TextField(
              controller: _secret,
              obscureText: _obscure,
              enabled: !busy && !isLockedOut,
              enableSuggestions: false,
              autocorrect: false,
              onSubmitted: (_) => _unlock(),
              decoration: InputDecoration(
                labelText: loc.vaultSecretLabel,
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  icon: Icon(_obscure
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: (busy || isLockedOut) ? null : _unlock,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: Text(loc.vaultUnlock),
            ),
            const SizedBox(height: 20),

            // Secondary recovery / reset actions
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton.icon(
                  onPressed: busy
                      ? null
                      : () => _showForgotPassword(context, ref, sessionState),
                  icon: const Icon(Icons.help_outline_rounded, size: 18),
                  label: const Text('Forgot password?'),
                ),
                TextButton.icon(
                  onPressed:
                      busy ? null : () => _showEmergencyReset(context, ref),
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.error,
                  ),
                  icon: const Icon(Icons.delete_forever_rounded, size: 18),
                  label: const Text('Emergency reset'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _unlock() {
    ref.read(vaultSessionProvider.notifier).unlockWithSecret(_secret.text);
  }

  void _showForgotPassword(
    BuildContext context,
    WidgetRef ref,
    VaultSessionState sessionState,
  ) {
    showDialog<void>(
      context: context,
      builder: (_) => _ForgotPasswordDialog(sessionState: sessionState),
    );
  }

  void _showEmergencyReset(BuildContext context, WidgetRef ref) {
    showDialog<void>(
      context: context,
      builder: (_) => const _EmergencyResetDialog(),
    );
  }
}

/// Dialog for resetting password via Security Questions or Master Recovery Key.
class _ForgotPasswordDialog extends ConsumerStatefulWidget {
  const _ForgotPasswordDialog({required this.sessionState});

  final VaultSessionState sessionState;

  @override
  ConsumerState<_ForgotPasswordDialog> createState() =>
      _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends ConsumerState<_ForgotPasswordDialog> {
  int _method = 0; // 0 = Questions, 1 = Recovery Key
  final _ans1 = TextEditingController();
  final _ans2 = TextEditingController();
  final _recKey = TextEditingController();
  final _newSecret = TextEditingController();
  final _confirmSecret = TextEditingController();

  bool _obscure = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.sessionState.recoveryQuestions.isEmpty) {
      _method = 1;
    }
  }

  @override
  void dispose() {
    _ans1.dispose();
    _ans2.dispose();
    _recKey.dispose();
    _newSecret.dispose();
    _confirmSecret.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final newS = _newSecret.text;
    final confS = _confirmSecret.text;

    if (newS.length < 8) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('New password must be at least 8 characters')),
      );
      return;
    }
    if (newS != confS) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Passwords do not match')),
      );
      return;
    }

    setState(() => _busy = true);
    bool ok = false;
    try {
      if (_method == 0) {
        final a1 = _ans1.text.trim();
        final a2 = _ans2.text.trim();
        if (a1.isEmpty || a2.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Please answer both security questions')),
          );
          setState(() => _busy = false);
          return;
        }
        ok = await ref.read(vaultSessionProvider.notifier).recoverWithAnswers(
              answers: [a1, a2],
              newSecret: newS,
              confirmSecret: confS,
            );
      } else {
        final key = _recKey.text.trim();
        if (key.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Please enter your recovery key')),
          );
          setState(() => _busy = false);
          return;
        }
        ok = await ref
            .read(vaultSessionProvider.notifier)
            .recoverWithRecoveryKey(
              recoveryKey: key,
              newSecret: newS,
              confirmSecret: confS,
            );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }

    if (ok && mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password reset successfully. Vault unlocked!'),
          duration: Duration(seconds: 3),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final questions = widget.sessionState.recoveryQuestions;
    final hasQuestions = questions.isNotEmpty;
    final scheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: const Text('Reset Vault Password'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hasQuestions) ...[
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(
                    value: 0,
                    label: Text('Questions'),
                    icon: Icon(Icons.help_outline_rounded, size: 16),
                  ),
                  ButtonSegment(
                    value: 1,
                    label: Text('Recovery Key'),
                    icon: Icon(Icons.vpn_key_rounded, size: 16),
                  ),
                ],
                selected: {_method},
                onSelectionChanged: (set) =>
                    setState(() => _method = set.first),
              ),
              const SizedBox(height: 16),
            ],

            if (_method == 0 && hasQuestions) ...[
              Text(
                questions[0],
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _ans1,
                decoration: const InputDecoration(
                  labelText: 'Answer 1',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              if (questions.length > 1) ...[
                Text(
                  questions[1],
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _ans2,
                  decoration: const InputDecoration(
                    labelText: 'Answer 2',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ] else ...[
              const Text(
                'Enter the 16-character Master Recovery Key generated during vault setup:',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _recKey,
                textCapitalization: TextCapitalization.characters,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.1,
                ),
                decoration: const InputDecoration(
                  labelText: 'Master Recovery Key',
                  hintText: 'PF-XXXX-XXXX-XXXX-XXXX',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.vpn_key_rounded),
                ),
              ),
              const SizedBox(height: 16),
            ],

            const Divider(),
            const SizedBox(height: 8),
            Text(
              'Set New Password',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _newSecret,
              obscureText: _obscure,
              decoration: InputDecoration(
                labelText: 'New Password (min 8 chars)',
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: IconButton(
                  icon: Icon(_obscure
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _confirmSecret,
              obscureText: _obscure,
              decoration: const InputDecoration(
                labelText: 'Confirm New Password',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Reset & Unlock'),
        ),
      ],
    );
  }
}

/// Dialog for emergency vault wipe/reset.
class _EmergencyResetDialog extends ConsumerStatefulWidget {
  const _EmergencyResetDialog();

  @override
  ConsumerState<_EmergencyResetDialog> createState() =>
      _EmergencyResetDialogState();
}

class _EmergencyResetDialogState extends ConsumerState<_EmergencyResetDialog> {
  final _confirmController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _confirmController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final canReset = _confirmController.text.trim() == 'RESET';

    return AlertDialog(
      icon: Icon(Icons.warning_amber_rounded, color: scheme.error, size: 36),
      title: const Text('Emergency Reset Vault?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'This will PERMANENTLY ERASE all encrypted files, keys, and security settings stored in your vault.\n\n'
            'This action CANNOT be undone.\n\n'
            'Type RESET below to confirm:',
            style: TextStyle(fontSize: 14, height: 1.4),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _confirmController,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'RESET',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: (canReset && !_busy)
              ? () async {
                  setState(() => _busy = true);
                  try {
                    await ref
                        .read(vaultSessionProvider.notifier)
                        .emergencyReset();
                    if (context.mounted) {
                      Navigator.of(context).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Vault was completely reset.'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  } finally {
                    if (mounted) setState(() => _busy = false);
                  }
                }
              : null,
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Erase Everything'),
        ),
      ],
    );
  }
}

/// Soft-locked: the key is in memory; biometrics (or the secret) re-gate.
class _SoftLockedView extends ConsumerWidget {
  const _SoftLockedView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = AppLocalizations.of(context)!;
    final busy = ref.watch(vaultSessionProvider).busy;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              gradient: PfColors.heroGradient,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: PfColors.primaryLight.withValues(alpha: 0.3),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: const Icon(Icons.fingerprint_rounded,
                size: 44, color: Colors.white),
          ),
          const SizedBox(height: 20),
          Text(loc.vaultSoftLockTitle,
              style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: busy
                ? null
                : () => ref
                    .read(vaultSessionProvider.notifier)
                    .unlockWithBiometrics(),
            icon: const Icon(Icons.fingerprint_rounded),
            label: Text(loc.vaultUnlockBiometrics),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: busy
                ? null
                : () => _useSecretInstead(context, ref),
            child: Text(loc.vaultUseSecret),
          ),
        ],
      ),
    );
  }

  Future<void> _useSecretInstead(BuildContext context, WidgetRef ref) async {
    final loc = AppLocalizations.of(context)!;
    final controller = TextEditingController();
    final secret = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(loc.vaultSecretLabel),
        content: TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(loc.vaultUnlock),
          ),
        ],
      ),
    );
    if (secret == null || secret.isEmpty) return;
    await ref.read(vaultSessionProvider.notifier).unlockWithSecret(secret);
  }
}
