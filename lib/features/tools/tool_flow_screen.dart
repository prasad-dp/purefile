import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, FilteringTextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/ads/ad_service.dart';
import '../../core/errors.dart';
import '../../core/monetization/monetization_providers.dart';
import '../../core/monetization/pro_limits.dart';
import '../../core/retention/review_prompt_service.dart';
import '../../widgets/ad_banner_widget.dart';
import '../../widgets/pro_limit_upgrade_card.dart';
import '../../core/file_io.dart';
import '../../core/formats.dart';
import '../../core/history/history_store.dart';
import '../../core/jobs/copy_through_service.dart';
import '../../core/jobs/job_controller.dart';
import '../../core/pdf/pdf_compress_service.dart';
import '../../core/pdf/pdf_merge_service.dart';
import '../../core/pdf/pdf_split_service.dart';
import '../../core/pdf/images_to_pdf_service.dart';
import '../../core/pdf/pdf_to_images_service.dart';
import '../../core/pdf/ocr_service.dart';
import '../../core/image_compress_service.dart';
import '../../core/image_convert_service.dart';
import '../../core/zip_service.dart';
import '../../core/tools.dart';
import '../../core/share_intake/share_intake.dart';
import '../../core/theme.dart' show PfHaptics;
import '../../core/validation/validator.dart';
import '../../core/theme.dart' show PfColors;
import '../../l10n/generated/app_localizations.dart';
import '../../widgets/file_chip.dart';

/// The shared pipeline every tool uses (docs/architecture.md):
/// pick → validate → options → isolate run (progress/cancel) → result.
///
/// Per-tool behavior is expressed via [ToolUiSpec]: which file types are
/// allowed, the options widget, and how the args + result map to the generic
/// output model. Feature 2 (Compress PDF) is the first real tool; features
/// 3+ register their own spec instead of touching this screen.
class ToolFlowScreen extends ConsumerStatefulWidget {
  const ToolFlowScreen({super.key, required this.tool});

  final PfTool tool;

  static PfTool? fromRoute(String toolId) {
    for (final t in kPfTools) {
      if (t.route == '/tools/$toolId') return t;
    }
    return null;
  }

  @override
  ConsumerState<ToolFlowScreen> createState() => _ToolFlowScreenState();
}

class _ToolFlowScreenState extends ConsumerState<ToolFlowScreen> {
  PfTool get tool => widget.tool;
  Timer? _interstitialDelayTimer;

  ToolUiSpec _spec(AppLocalizations loc) => toolUiSpec(tool.id);

  @override
  void initState() {
    super.initState();
    // BUGFIX (cross-tool selection leak): the flow state is app-scoped, so a
    // JobReady left over from another tool (e.g. Merge) would otherwise SHOW
    // UP HERE (e.g. Split) with the old files pre-selected. Entering a tool
    // always starts from Idle — reset in the post-frame hook (providers must
    // not be modified during widget build); the share intake below then
    // fills a FRESH selection. First frame may flash the stale state for a
    // sub-frame moment; the post-frame fix keeps every interaction clean.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(jobFlowProvider.notifier).reset();
      _intakeShared();
    });
  }

  @override
  void dispose() {
    _interstitialDelayTimer?.cancel();
    _interstitialDelayTimer = null;
    super.dispose();
  }

  void _intakeShared() {
    if (!mounted) return;
    final pending = ref.read(shareIntakeProvider);
    if (pending.isEmpty) return;
    final current = ref.read(jobFlowProvider);
    if (current is! JobIdle && current is! JobReady) return;
    final spec = toolUiSpec(tool.id);
    ref.read(shareIntakeProvider.notifier).consume();
    ref.read(jobFlowProvider.notifier).selectFiles(
          pending,
          allowedMagic: spec.allowedMagic,
          maxFiles: spec.maxFiles,
        );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final state = ref.watch(jobFlowProvider);
    final controller = ref.read(jobFlowProvider.notifier);

    // F16: a share arriving while this screen is open refills the selection.
    ref.listen(shareIntakeProvider, (prev, next) {
      if (next.isNotEmpty) _intakeShared();
    });

    // Interstitial ad & Google Play In-App Review triggered smoothly after the
    // completion state settles:
    // - Always record the successful job (even offline) toward the review threshold.
    // - Never stack an interstitial on top of a job unlocked via a rewarded ad.
    // - Never overlap an In-App Review prompt with an interstitial ad.
    ref.listen(jobFlowProvider, (prev, next) {
      if (prev is! JobDone && next is JobDone) {
        final usedRewardedPass = controller.consumedRewardedPassOnLastJob;
        final recordFuture = ReviewPromptService.instance.recordSuccessfulJob();
        _interstitialDelayTimer?.cancel();
        _interstitialDelayTimer = Timer(const Duration(milliseconds: 350), () {
          if (!mounted) return;
          final isPro = ref.read(isProProvider);
          final showedAd = !usedRewardedPass &&
              AdService.instance.showJobCompletionInterstitial(isPro: isPro);
          if (!showedAd) {
            unawaited(
              recordFuture.then((_) async {
                if (mounted) {
                  await ReviewPromptService.instance.maybeRequestReview();
                }
              }),
            );
          }
        });
      } else if (next is! JobDone) {
        _interstitialDelayTimer?.cancel();
        _interstitialDelayTimer = null;
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(tool.title),
        actions: [
          if (state is JobReady || state is JobDone || state is JobError)
            IconButton(
              tooltip: loc.reset,
              onPressed: controller.reset,
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      // _PickStage renders a single inline banner above "Pick files";
      // Ready, Running, and Error stages remain ad-free per AdMob policy & UX plan.
      bottomNavigationBar: state is JobDone ? const AdBannerWidget() : null,
      body: SafeArea(
        child: switch (state) {
          JobIdle() => _PickStage(
              tool: tool,
              spec: _spec(loc),
              onPick: () => _pickAndValidate(context, controller, loc),
            ),
          JobReady(:final files, :final rejections, :final totalBytes) =>
            _ReadyStage(
              files: files,
              rejections: rejections,
              totalBytes: totalBytes,
              spec: _spec(loc),
              optionsValid:
                  tool.id != 'pdf_split' || ref.watch(splitOptionsProvider).valid,
              onReorder: controller.reorder,
              onStart: () => controller.start(
                toolId: tool.id,
                makeArgs: (outputDir) => makeToolArgs(
                  tool: tool,
                  files: files,
                  outputDir: outputDir,
                  isPro: ref.read(hasProLimitsProvider),
                  // BUGFIX (Start dead on split): ref.watch is illegal
                  // inside a tap callback — it threw when Start was tapped.
                  // Options are already live via the build's watch above;
                  // read() here is the legal one-shot lookup.
                  options: switch (tool.id) {
                    'pdf_compress' => ref.read(pdfCompressQualityProvider),
                    'pdf_split' => ref.read(splitOptionsProvider),
                    'images_to_pdf' => ref.read(imagesToPdfFitProvider),
                    'pdf_to_images' => ref.read(pdfToImagesOptionsProvider),
                    'image_compress' => ref.read(imageCompressOptionsProvider),
                    'image_convert' => ref.read(imageConvertTargetProvider),
                    'ocr' => ref.read(ocrOptionsProvider),
                    _ => null,
                  },
                ),
              ),
              // BUGFIX (add-more replaced the selection): append via
              // addFiles — selectFiles overwrote the list with only the
              // newly picked file.
              onPickMore: () => _pickMore(context, controller, loc),
              onPickAgain: () => _pickAndValidate(context, controller, loc),
              onRevalidate: controller.revalidateLastSelection,
            ),
          JobRunning(:final fraction, :final label) => _RunningStage(
              fraction: fraction,
              label: label,
              onCancel: controller.cancel,
            ),
          JobDone(:final outputs, :final result) =>
              _DoneStage(toolId: tool.id, outputs: outputs, rawResult: result),
          JobError(:final error) => _ErrorStage(
              error: error,
              onRetry: controller.reset,
              onRevalidate: controller.revalidateLastSelection,
            ),
        },
      ),
    );
  }

  Future<void> _pickAndValidate(
    BuildContext context,
    JobFlowController controller,
    AppLocalizations loc,
  ) async {
    final spec = _spec(loc);
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: (spec.maxFiles ?? 2) > 1,
      type: FileType.any,
      withData: false,
    );
    if (!mounted) return;
    final paths = result?.paths.whereType<String>().toList() ?? const [];
    if (paths.isEmpty) return;
    await controller.selectFiles(
      paths,
      allowedMagic: spec.allowedMagic,
      maxFiles: spec.maxFiles,
    );
  }

  /// "Add more files" from the Ready stage: APPEND to the selection.
  Future<void> _pickMore(
    BuildContext context,
    JobFlowController controller,
    AppLocalizations loc,
  ) async {
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.any,
      withData: false,
    );
    if (!mounted) return;
    final paths = result?.paths.whereType<String>().toList() ?? const [];
    if (paths.isEmpty) return;
    final spec = _spec(loc);
    await controller.addFiles(
      paths,
      allowedMagic: spec.allowedMagic,
      maxFiles: spec.maxFiles,
    );
  }
}

/// Per-tool UI contract, keyed by tool id (F16: shared with the share-intake
/// chooser so eligibility rules can't drift from the tool flow's own rules).
ToolUiSpec toolUiSpec(String toolId) {
  if (toolId == 'pdf_compress') {
    return ToolUiSpec(
      allowedMagic: const {PfMagic.pdf},
      maxFiles: 1,
      optionsBuilder: (context) => const PdfCompressOptions(),
    );
  }
  if (toolId == 'pdf_merge') {
    // Strictly merge 2+ PDFs only (images disallowed).
    return const ToolUiSpec(
      allowedMagic: {PfMagic.pdf},
      minFiles: 2,
      reorderable: true,
    );
  }
  if (toolId == 'zip_create') {
    // F9: pack any files into a zip (no type restriction).
    return const ToolUiSpec(minFiles: 1);
  }
  if (toolId == 'zip_extract') {
    // F9: exactly one zip archive.
    return const ToolUiSpec(
      allowedMagic: {PfMagic.zip},
      maxFiles: 1,
    );
  }
  if (toolId == 'image_convert') {
    // F8: batch images with a target-format picker.
    return const ToolUiSpec(
      allowedMagic: {PfMagic.jpeg, PfMagic.png, PfMagic.webp, PfMagic.heic},
      minFiles: 1,
      optionsBuilder: _buildImageConvertOptions,
    );
  }
  if (toolId == 'image_compress') {
    // F7: batch images with quality + downscale options.
    return const ToolUiSpec(
      allowedMagic: {PfMagic.jpeg, PfMagic.png, PfMagic.webp, PfMagic.heic},
      minFiles: 1,
      optionsBuilder: _buildImageCompressOptions,
    );
  }
  if (toolId == 'pdf_to_images') {
    // F6: one PDF; format/DPI/pages options appear in the ready stage.
    return const ToolUiSpec(
      allowedMagic: {PfMagic.pdf},
      maxFiles: 1,
      optionsBuilder: _buildPdfToImagesOptions,
    );
  }
  if (toolId == 'ocr') {
    // Top-notch OCR: accepts 1 PDF or 1+ Images (reorderable).
    return const ToolUiSpec(
      allowedMagic: {
        PfMagic.pdf,
        PfMagic.jpeg,
        PfMagic.png,
        PfMagic.webp,
        PfMagic.heic,
      },
      minFiles: 1,
      reorderable: true,
      optionsBuilder: _buildOcrOptions,
    );
  }
  if (toolId == 'images_to_pdf') {
    // F5: batch of images, reorderable, page-fit choice in options.
    return const ToolUiSpec(
      allowedMagic: {PfMagic.jpeg, PfMagic.png, PfMagic.webp, PfMagic.heic},
      minFiles: 1,
      reorderable: true,
      optionsBuilder: _buildImagesToPdfOptions,
    );
  }
  if (toolId == 'pdf_split') {
    // F11: exactly one PDF; split-mode options appear in the ready stage.
    return const ToolUiSpec(
      allowedMagic: {PfMagic.pdf},
      maxFiles: 1,
      optionsBuilder: _buildSplitOptions,
    );
  }
  // Default: no options, accept common files (copy-through fallback until
  // the tool's feature lands).
  return const ToolUiSpec();
}

/// Builds the per-tool isolate args from the picked files + options state.
Object? makeToolArgs({
  required PfTool tool,
  required List<PickedFile> files,
  required String outputDir,
  required Object? options,
  bool isPro = false,
}) {
  if (tool.id == 'pdf_compress') {
    final quality = options is PdfCompressQuality ? options : PdfCompressQuality.medium;
    final file = files.single;
    final target = uniqueDestination(outputDir, 'compressed_${file.name}');
    return PdfCompressArgs(
      inputPath: file.path,
      outputPath: target,
      quality: quality,
    );
  }
  if (tool.id == 'zip_create') {
    return ZipCreateArgs(
      items: [
        for (final f in files) ZipCreateItem(path: f.path, name: f.name),
      ],
      outputDir: outputDir,
    );
  }
  if (tool.id == 'zip_extract') {
    final file = files.single;
    return ZipExtractArgs(
      zipPath: file.path,
      outputDir: outputDir,
      maxExtractedBytes: PfProLimits.maxExtractedBytes(isPro: isPro),
    );
  }
  if (tool.id == 'image_convert') {
    final target = options is ImageTarget ? options : ImageTarget.jpeg;
    return ImageConvertArgs(
      items: [
        for (final f in files) ImageConvertItem(path: f.path, name: f.name),
      ],
      outputDir: outputDir,
      target: target,
    );
  }
  if (tool.id == 'image_compress') {
    final opts = options is ImageCompressOptionsState
        ? options
        : ImageCompressOptionsState();
    return ImageCompressArgs(
      items: [
        for (final f in files) ImageCompressItem(path: f.path, name: f.name),
      ],
      outputDir: outputDir,
      quality: opts.quality,
      maxSide: opts.downscale ? 2560 : null,
    );
  }
  if (tool.id == 'pdf_to_images') {
    final file = files.single;
    final opts = options is PdfToImagesOptionsState
        ? options
        : PdfToImagesOptionsState();
    final maxDpi = isPro ? 600 : 300;
    return PdfToImagesArgs(
      inputPath: file.path,
      outputDir: outputDir,
      pages: opts.pages, // empty = all pages (service contract)
      format: opts.format,
      dpi: opts.dpi.clamp(72, maxDpi),
    );
  }
  if (tool.id == 'ocr') {
    final opts = options is OcrOptionsState ? options : OcrOptionsState();
    final isSinglePdf = files.length == 1 && files.single.magic == PfMagic.pdf;
    if (isSinglePdf) {
      return OcrArgs(
        inputPath: files.single.path,
        outputDir: outputDir,
        pages: opts.pages, // empty = all pages (service contract)
        script: opts.script,
        enhanceImage: opts.enhanceImage,
        preserveLayout: opts.preserveLayout,
      );
    } else {
      return OcrArgs(
        inputPath: files.first.path,
        imagePaths: [for (final f in files) f.path],
        outputDir: outputDir,
        script: opts.script,
        enhanceImage: opts.enhanceImage,
        preserveLayout: opts.preserveLayout,
      );
    }
  }
  if (tool.id == 'images_to_pdf') {
    return ImagesToPdfArgs(
      images: [for (final f in files) (f.path, f.name)],
      outputDir: outputDir,
      fit: options is ImageFit ? options : ImageFit.imageSize,
    );
  }
  if (tool.id == 'pdf_split') {
    final file = files.single;
    final opts = options is SplitOptionsState ? options : SplitOptionsState();
    return SplitArgs(
      inputPath: file.path,
      outputDir: outputDir,
      mode: opts.mode,
      interval: opts.interval,
      ranges: opts.ranges,
      selection: opts.selection,
    );
  }
  if (tool.id == 'pdf_merge') {
    return MergeArgs(
      items: [
        for (final f in files)
          MergeItem(
            path: f.path,
            name: f.name,
            isPdf: f.magic == PfMagic.pdf,
          ),
      ],
      outputDir: outputDir,
    );
  }
  // Copy-through fallback for tools whose feature hasn't landed yet.
  return CopyThroughArgs(
    jobs: [
      for (final f in files) (f.path, f.name, f.sizeBytes),
    ],
    outputDir: outputDir,
  );
}

/// Per-tool UI contract.
class ToolUiSpec {
  const ToolUiSpec({
    this.allowedMagic,
    this.maxFiles,
    this.minFiles,
    this.reorderable = false,
    this.optionsBuilder,
  });

  /// Magic types this tool accepts; null = any known type.
  final Set<PfMagic>? allowedMagic;

  /// Max files this tool accepts per job; null = batch tools default.
  final int? maxFiles;

  /// Minimum files required before Start enables; null = 1.
  final int? minFiles;

  /// Whether the file list can be reordered (drag handles).
  final bool reorderable;

  final WidgetBuilder? optionsBuilder;
}

Widget _buildSplitOptions(BuildContext context) => const SplitOptions();

Widget _buildImagesToPdfOptions(BuildContext context) => const ImagesToPdfOptions();

Widget _buildPdfToImagesOptions(BuildContext context) => const PdfToImagesOptions();

Widget _buildOcrOptions(BuildContext context) => const OcrOptions();

Widget _buildImageCompressOptions(BuildContext context) => const ImageCompressOptions();

Widget _buildImageConvertOptions(BuildContext context) => const ImageConvertOptions();

class ImageConvertOptions extends ConsumerWidget {
  const ImageConvertOptions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = AppLocalizations.of(context)!;
    final target = ref.watch(imageConvertTargetProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(loc.convertToTitle,
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ImageTarget>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: ImageTarget.jpeg, label: Text('JPG')),
                  ButtonSegment(value: ImageTarget.png, label: Text('PNG')),
                  ButtonSegment(value: ImageTarget.webp, label: Text('WebP')),
                ],
                selected: {target},
                onSelectionChanged: (s) =>
                    ref.read(imageConvertTargetProvider.notifier).state = s.first,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ImageCompressOptions extends ConsumerWidget {
  const ImageCompressOptions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = AppLocalizations.of(context)!;
    final options = ref.watch(imageCompressOptionsProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(loc.qualityTitle, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ImageQuality>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: ImageQuality.low, label: Text(loc.qualityLow)),
                  ButtonSegment(value: ImageQuality.medium, label: Text(loc.qualityMedium)),
                  ButtonSegment(value: ImageQuality.high, label: Text(loc.qualityHigh)),
                ],
                selected: {options.quality},
                onSelectionChanged: (s) => ref
                    .read(imageCompressOptionsProvider.notifier)
                    .state = options.withQuality(s.first),
              ),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(loc.downscaleTitle),
              subtitle: Text(loc.downscaleSubtitle),
              value: options.downscale,
              onChanged: (v) => ref
                  .read(imageCompressOptionsProvider.notifier)
                  .state = options.withDownscale(v),
            ),
          ],
        ),
      ),
    );
  }
}

class PdfToImagesOptions extends ConsumerWidget {
  const PdfToImagesOptions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = AppLocalizations.of(context)!;
    final options = ref.watch(pdfToImagesOptionsProvider);
    final isPro = ref.watch(isProProvider);
    final rewardedPass = ref.watch(rewardedProPassProvider);
    final hasProLimits = ref.watch(hasProLimitsProvider);
    final maxDpi = hasProLimits ? 600 : 300;
    final displayDpi = options.dpi.clamp(72, maxDpi);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(loc.formatTitle, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<PdfToImagesFormat>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: PdfToImagesFormat.png, label: const Text('PNG')),
                  ButtonSegment(value: PdfToImagesFormat.jpeg, label: const Text('JPG')),
                ],
                selected: {options.format},
                onSelectionChanged: (s) => ref
                    .read(pdfToImagesOptionsProvider.notifier)
                    .state = options.withFormat(s.first),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(loc.dpiTitle(displayDpi),
                    style: Theme.of(context).textTheme.titleSmall),
                if (isPro)
                  Text(
                    'Ultra HD up to 600 DPI',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: const Color(0xFFF59E0B),
                          fontWeight: FontWeight.w600,
                        ),
                  )
                else if (rewardedPass)
                  Text(
                    '1-job 600 DPI pass active',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: PfColors.success,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
              ],
            ),
            Slider(
              value: displayDpi.toDouble(),
              min: 72,
              max: maxDpi.toDouble(),
              divisions: hasProLimits ? 8 : 4,
              label: '$displayDpi DPI',
              onChanged: (v) => ref
                  .read(pdfToImagesOptionsProvider.notifier)
                  .state = options.withDpi(v.round(), maxDpi: maxDpi),
            ),
            if (!hasProLimits) ...[
              const SizedBox(height: 6),
              ProLimitUpgradeCard(
                compact: true,
                title: 'Want Ultra HD up to 600 DPI?',
                subtitle:
                    'Unlock 600 DPI print-sharp exports with Pro, or watch one short ad for this export.',
                rewardedLabel: 'Watch 1 ad for 600 DPI',
                onUnlocked: () {
                  final current = ref.read(pdfToImagesOptionsProvider);
                  ref.read(pdfToImagesOptionsProvider.notifier).state =
                      current.withDpi(600, maxDpi: 600);
                },
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: options.pagesController,
              decoration: InputDecoration(
                labelText: loc.pagesLabel,
                helperText: loc.pagesHint,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class OcrOptions extends ConsumerStatefulWidget {
  const OcrOptions({super.key});

  @override
  ConsumerState<OcrOptions> createState() => _OcrOptionsState();
}

class _OcrOptionsState extends ConsumerState<OcrOptions> {
  static const _scripts = [
    ('latin', 'Latin (English, Spanish, French, German, etc.)'),
    ('devanagari', 'Devanagari (हिन्दी / Marathi / Sanskrit)'),
    ('chinese', 'Chinese (中文)'),
    ('japanese', 'Japanese (日本語)'),
    ('korean', 'Korean (한국어)'),
  ];

  @override
  Widget build(BuildContext context) {
    final options = ref.watch(ocrOptionsProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              initialValue: options.script,
              decoration: const InputDecoration(
                labelText: 'Language / Script Model',
                prefixIcon: Icon(Icons.language_rounded),
              ),
              items: [
                for (final (id, label) in _scripts)
                  DropdownMenuItem(
                    value: id,
                    child: Text(label, style: const TextStyle(fontSize: 13)),
                  ),
              ],
              onChanged: (val) {
                if (val != null) {
                  setState(() {
                    options.script = val;
                  });
                }
              },
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              secondary: const Icon(Icons.auto_fix_high_rounded),
              title: const Text('Auto-Enhance for OCR'),
              subtitle: const Text('Lifts shadows and boosts contrast for higher accuracy'),
              value: options.enhanceImage,
              onChanged: (v) {
                setState(() {
                  options.enhanceImage = v;
                });
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              secondary: const Icon(Icons.format_align_left_rounded),
              title: const Text('Preserve Natural Layout'),
              subtitle: const Text('Maintains paragraphs, columns, and line structure'),
              value: options.preserveLayout,
              onChanged: (v) {
                setState(() {
                  options.preserveLayout = v;
                });
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: options.pagesController,
              decoration: const InputDecoration(
                labelText: 'Page Range (PDFs only)',
                helperText: 'e.g. 1-3, 5 (leave blank for all pages or images)',
                prefixIcon: Icon(Icons.pages_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ImagesToPdfOptions extends ConsumerWidget {
  const ImagesToPdfOptions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = AppLocalizations.of(context)!;
    final fit = ref.watch(imagesToPdfFitProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(loc.fitTitle, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ImageFit>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: ImageFit.imageSize, label: Text(loc.fitImageSize)),
                  ButtonSegment(value: ImageFit.a4, label: Text(loc.fitA4)),
                ],
                selected: {fit},
                onSelectionChanged: (s) =>
                    ref.read(imagesToPdfFitProvider.notifier).state = s.first,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SplitOptions extends ConsumerWidget {
  const SplitOptions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = AppLocalizations.of(context)!;
    final options = ref.watch(splitOptionsProvider);
    final scheme = Theme.of(context).colorScheme;

    final intervalHasError =
        options.intervalController.text.trim().isNotEmpty && !options.intervalValid;
    final rangesHasError =
        options.rangesController.text.trim().isNotEmpty && !options.rangesValid;
    final selectionHasError =
        options.selectionController.text.trim().isNotEmpty && !options.selectionValid;

    final hasError = switch (options.mode) {
      SplitMode.everyN => intervalHasError,
      SplitMode.ranges => rangesHasError,
      SplitMode.extract => selectionHasError,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<SplitMode>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: SplitMode.everyN, label: Text(loc.splitModeEveryN)),
                  ButtonSegment(value: SplitMode.ranges, label: Text(loc.splitModeRanges)),
                  ButtonSegment(value: SplitMode.extract, label: Text(loc.splitModeExtract)),
                ],
                selected: {options.mode},
                onSelectionChanged: (s) => ref
                    .read(splitOptionsProvider.notifier)
                    .state = options.publish(s.first),
              ),
            ),
            const SizedBox(height: 12),
            // BUGFIX (options out of sync): every field re-publishes the
            // options state on change — previously typing never notified
            // Riverpod, so errorText/Start stayed stale until re-entry.
            switch (options.mode) {
              SplitMode.everyN => TextField(
                  controller: options.intervalController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => ref
                      .read(splitOptionsProvider.notifier)
                      .state = options.publish(options.mode),
                  decoration: InputDecoration(
                    labelText: loc.splitIntervalLabel,
                    errorText: intervalHasError ? loc.splitIntervalError : null,
                  ),
                ),
              SplitMode.ranges => TextField(
                  controller: options.rangesController,
                  onChanged: (_) => ref
                      .read(splitOptionsProvider.notifier)
                      .state = options.publish(options.mode),
                  decoration: InputDecoration(
                    labelText: loc.splitRangesLabel,
                    helperText: loc.splitRangesHint,
                    hintText: '1-3, 5, 8-10',
                    errorText: rangesHasError ? loc.splitRangesError : null,
                  ),
                ),
              SplitMode.extract => TextField(
                  controller: options.selectionController,
                  onChanged: (_) => ref
                      .read(splitOptionsProvider.notifier)
                      .state = options.publish(options.mode),
                  decoration: InputDecoration(
                    labelText: loc.splitSelectionLabel,
                    helperText: loc.splitSelectionHint,
                    hintText: '2, 5, 9',
                    errorText: selectionHasError ? loc.splitSelectionError : null,
                  ),
                ),
            },
            if (hasError) ...[
              const SizedBox(height: 8),
              Text(
                loc.splitFixInputHint,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: scheme.error),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class PdfCompressOptions extends ConsumerWidget {
  const PdfCompressOptions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = AppLocalizations.of(context)!;
    final quality = ref.watch(pdfCompressQualityProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(loc.qualityTitle, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<PdfCompressQuality>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: PdfCompressQuality.low, label: Text(loc.qualityLow)),
                  ButtonSegment(value: PdfCompressQuality.medium, label: Text(loc.qualityMedium)),
                  ButtonSegment(value: PdfCompressQuality.high, label: Text(loc.qualityHigh)),
                ],
                selected: {quality},
                onSelectionChanged: (s) =>
                    ref.read(pdfCompressQualityProvider.notifier).state = s.first,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PickStage extends ConsumerWidget {
  const _PickStage({required this.tool, required this.spec, required this.onPick});

  final PfTool tool;
  final ToolUiSpec spec;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isPro = ref.watch(isProProvider);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header summary card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          tool.category.color.withValues(alpha: 0.22),
                          tool.category.color.withValues(alpha: 0.08),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: tool.category.color.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Icon(tool.icon,
                        color: tool.category.color, size: 24),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tool.title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tool.subtitle,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.3,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Large tactile drop & pick canvas
          Expanded(
            child: InkWell(
              onTap: () {
                PfHaptics.tap();
                onPick();
              },
              borderRadius: BorderRadius.circular(24),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      tool.category.color.withValues(alpha: isDark ? 0.08 : 0.04),
                      tool.category.color.withValues(alpha: isDark ? 0.03 : 0.01),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: tool.category.color.withValues(alpha: 0.35),
                    width: 1.5,
                  ),
                ),
                child: Center(
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 76,
                            height: 76,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  tool.category.color.withValues(alpha: 0.24),
                                  tool.category.color.withValues(alpha: 0.04),
                                ],
                              ),
                            ),
                            child: Icon(
                              Icons.file_upload_outlined,
                              size: 38,
                              color: tool.category.color,
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Select files to begin',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            spec.maxFiles == 1
                                ? 'Single file supported'
                                : 'Tap to browse or choose multiple files',
                            style: TextStyle(
                              fontSize: 13,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          if (spec.allowedMagic != null &&
                              spec.allowedMagic!.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              alignment: WrapAlignment.center,
                              children: [
                                for (final m in spec.allowedMagic!)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: tool.category.color
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: tool.category.color
                                            .withValues(alpha: 0.25),
                                      ),
                                    ),
                                    child: Text(
                                      m.name.toUpperCase(),
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.5,
                                        color: tool.category.color,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (!isPro)
            const AdBannerWidget(
              inline: true,
              margin: EdgeInsets.only(top: 12),
            ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () {
              PfHaptics.tap();
              onPick();
            },
            icon: const Icon(Icons.file_open_rounded),
            label: Text(loc.pickFiles),
          ),
        ],
      ),
    );
  }
}

class _ReadyStage extends ConsumerWidget {
  const _ReadyStage({
    required this.files,
    required this.rejections,
    required this.totalBytes,
    required this.spec,
    required this.optionsValid,
    required this.onReorder,
    required this.onStart,
    required this.onPickMore,
    required this.onPickAgain,
    required this.onRevalidate,
  });

  final List<PickedFile> files;
  final List<(String, PureError)> rejections;
  final int totalBytes;
  final ToolUiSpec spec;

  /// Whether the per-tool options state allows starting (split inputs).
  final bool optionsValid;

  final void Function(int oldIndex, int newIndex) onReorder;
  final VoidCallback onStart;
  final VoidCallback onPickMore;
  final VoidCallback onPickAgain;
  final VoidCallback onRevalidate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = AppLocalizations.of(context)!;
    final canStart = files.length >= (spec.minFiles ?? 1) && optionsValid;
    final scheme = Theme.of(context).colorScheme;
    final isPro = ref.watch(isProProvider);
    final rewardedPass = ref.watch(rewardedProPassProvider);
    final hasProLimits = ref.watch(hasProLimitsProvider);
    PureError? proUnlockableRejection;
    for (final (_, err) in rejections) {
      if (PfProLimits.isProUnlockableError(err)) {
        proUnlockableRejection = err;
        break;
      }
    }

    final listSection = spec.reorderable
        ? ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: true,
            itemCount: files.length,
            // onReorderItem passes an already-adjusted newIndex (no manual -1).
            onReorderItem: onReorder,
            itemBuilder: (context, i) {
              final file = files[i];
              return Container(
                key: ValueKey('${file.path}#$i'),
                child: FileChip(name: file.name, sizeBytes: file.sizeBytes),
              );
            },
          )
        : Column(
            children: [
              for (final file in files)
                FileChip(name: file.name, sizeBytes: file.sizeBytes),
            ],
          );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              loc.selectedFiles(files.length, formatMb(totalBytes)),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            if (spec.reorderable && files.length > 1)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.drag_indicator_rounded, size: 14, color: scheme.primary),
                    const SizedBox(width: 4),
                    Text(
                      'Drag to order',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: scheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (!isPro && rewardedPass) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: PfColors.success.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: PfColors.success.withValues(alpha: 0.3),
              ),
            ),
            child: const Row(
              children: [
                Icon(Icons.verified_rounded, size: 18, color: PfColors.success),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '1-job Pro pass active (500 MB files, 100-file batch, 600 DPI)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: PfColors.success,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        listSection,
        if (rejections.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(loc.rejectedFiles, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          for (final (name, error) in rejections)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(
                dense: true,
                leading: Icon(Icons.warning_amber_rounded,
                    color: Theme.of(context).colorScheme.onErrorContainer),
                title: Text(name),
                subtitle: Text(error.message,
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer)),
              ),
            ),
          if (!hasProLimits && proUnlockableRejection != null) ...[
            const SizedBox(height: 10),
            Builder(builder: (context) {
              final copy = PfProLimits.upgradeCopyFor(proUnlockableRejection!);
              return ProLimitUpgradeCard(
                compact: true,
                title: copy.title,
                subtitle: copy.subtitle,
                onUnlocked: onRevalidate,
              );
            }),
          ],
        ],
        if (spec.optionsBuilder != null) ...[
          const SizedBox(height: 16),
          spec.optionsBuilder!(context),
        ],
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: canStart
              ? () {
                  PfHaptics.medium();
                  onStart();
                }
              : null,
          icon: const Icon(Icons.play_arrow_rounded),
          label: Text(loc.start),
        ),
        if (files.length < (spec.minFiles ?? 1)) ...[
          const SizedBox(height: 8),
          Text(
            loc.minFilesHint(spec.minFiles ?? 1),
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ],
        if (spec.maxFiles == 1) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () {
              PfHaptics.tap();
              onPickAgain();
            },
            icon: const Icon(Icons.swap_horiz_rounded),
            label: const Text('Change file'),
          ),
        ] else if (spec.maxFiles == null || files.length < spec.maxFiles!) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () {
              PfHaptics.tap();
              onPickMore();
            },
            icon: const Icon(Icons.add_rounded),
            label: Text(loc.addMore),
          ),
        ],
      ],
    );
  }
}

class _RunningStage extends StatelessWidget {
  const _RunningStage({
    required this.fraction,
    required this.label,
    required this.onCancel,
  });

  final double fraction;
  final String? label;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: SizedBox(
                width: 100,
                height: 100,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      value: fraction <= 0 ? null : fraction,
                      strokeWidth: 6,
                      backgroundColor: scheme.primary.withValues(alpha: 0.12),
                    ),
                    Center(
                      child: Text(
                        fraction <= 0
                            ? '...'
                            : '${(fraction * 100).toStringAsFixed(0)}%',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 28),
            Text(
              label ?? loc.processing,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 36),
            Center(
              child: OutlinedButton.icon(
                onPressed: () {
                  PfHaptics.tap();
                  onCancel();
                },
                icon: const Icon(Icons.close_rounded),
                label: Text(loc.cancel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _OutputAction { saveAs, rename }

class _DoneStage extends ConsumerStatefulWidget {
  const _DoneStage({
    required this.toolId,
    required this.outputs,
    this.rawResult,
  });

  final String toolId;
  final List<OutputInfo> outputs;
  final Object? rawResult;

  @override
  ConsumerState<_DoneStage> createState() => _DoneStageState();
}

class _DoneStageState extends ConsumerState<_DoneStage> {
  late List<OutputInfo> _items;

  @override
  void initState() {
    super.initState();
    _items = List<OutputInfo>.from(widget.outputs);
    PfHaptics.success();
  }

  @override
  void didUpdateWidget(covariant _DoneStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.outputs != widget.outputs) {
      _items = List<OutputInfo>.from(widget.outputs);
      PfHaptics.success();
    }
  }

  Future<void> _saveToDevice(OutputInfo output) async {
    final file = File(output.path);
    if (!file.existsSync()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('File not found on device')),
      );
      return;
    }

    try {
      final bytes = await file.readAsBytes();
      final savePath = await FilePicker.platform.saveFile(
        dialogTitle: 'Save to Device',
        fileName: output.name,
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
            ? output.name
            : savePath.split(Platform.pathSeparator).last;
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved to: $savedLabel'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Save error: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _openOutput(OutputInfo output) async {
    final result = await OpenFilex.open(output.path);
    if (!mounted || result.type == ResultType.done) return;
    final msg = result.type == ResultType.noAppToOpen
        ? 'No app installed to open ${output.name}'
        : (result.message.isNotEmpty
            ? result.message
            : 'Could not open ${output.name}');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _renameOutput(OutputInfo output) async {
    final controller = TextEditingController(text: output.name);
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

    if (newName != null && newName.trim().isNotEmpty && newName.trim() != output.name) {
      final cleanName = newName.trim();
      final oldFile = File(output.path);
      if (!oldFile.existsSync()) return;

      final dir = oldFile.parent.path;
      final uniquePath = uniqueDestination(dir, cleanName);
      try {
        final renamedFile = await oldFile.rename(uniquePath);
        final actualNewName = renamedFile.path.split(Platform.pathSeparator).last;
        // Keep history in sync with the renamed path.
        try {
          final history = ref.read(historyProvider);
          await history.remove(output.path);
          await history.record(HistoryEntry(
            path: renamedFile.path,
            fileName: actualNewName,
            toolId: widget.toolId,
            sizeBytes: output.sizeBytes,
            createdAt: DateTime.now(),
          ));
        } catch (_) {}
        if (!mounted) return;
        setState(() {
          final idx = _items.indexOf(output);
          if (idx != -1) {
            _items[idx] = OutputInfo(
              path: renamedFile.path,
              name: actualNewName,
              sizeBytes: output.sizeBytes,
              savedPercent: output.savedPercent,
              keptOriginal: output.keptOriginal,
              warning: output.warning,
            );
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Renamed to $actualNewName')),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Rename failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final realOutputCount = _items.where((o) => o.path.isNotEmpty).length;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SizedBox(height: 8),
        Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: PfColors.success.withValues(alpha: 0.14),
              border: Border.all(
                color: PfColors.success.withValues(alpha: 0.35),
                width: 2,
              ),
              boxShadow: [
                BoxShadow(
                  color: PfColors.success.withValues(alpha: 0.18),
                  blurRadius: 18,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Icon(
              Icons.check_rounded,
              color: PfColors.success,
              size: 42,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          loc.doneTitle(realOutputCount > 0 ? realOutputCount : _items.length),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
        ),
        if (widget.rawResult is OcrResult) ...[
          const SizedBox(height: 16),
          _OcrExtractedTextCard(result: widget.rawResult as OcrResult),
        ],
        for (final output in _items) ...[
          if (output.savedPercent > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: PfColors.success.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: PfColors.success.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.arrow_downward_rounded,
                          size: 16, color: PfColors.success),
                      const SizedBox(width: 6),
                      Text(
                        loc.savedPercent(output.savedPercent),
                        style: const TextStyle(
                          color: PfColors.success,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (output.keptOriginal)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                loc.keptOriginalNote,
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          if (output.warning != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                output.warning!,
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: PfColors.warning),
              ),
            ),
        ],
        const SizedBox(height: 16),
        for (final output in _items) ...[
          if (output.path.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                output.name,
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            )
          else
            Builder(builder: (context) {
              final lower = output.name.toLowerCase();
              final Color typeColor = lower.endsWith('.pdf')
                  ? PfColors.categoryPdf
                  : (lower.endsWith('.jpg') ||
                          lower.endsWith('.jpeg') ||
                          lower.endsWith('.png') ||
                          lower.endsWith('.webp'))
                      ? PfColors.categoryImage
                      : lower.endsWith('.zip')
                          ? PfColors.categoryZip
                          : PfColors.primaryLight;
              final IconData typeIcon = lower.endsWith('.pdf')
                  ? Icons.picture_as_pdf_rounded
                  : (lower.endsWith('.jpg') ||
                          lower.endsWith('.jpeg') ||
                          lower.endsWith('.png') ||
                          lower.endsWith('.webp'))
                      ? Icons.image_rounded
                      : lower.endsWith('.zip')
                          ? Icons.folder_zip_rounded
                          : Icons.insert_drive_file_rounded;

              return Card(
                child: ListTile(
                leading: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: typeColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(typeIcon, color: typeColor, size: 20),
                ),
                title: Text(output.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(formatMb(output.sizeBytes)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                    tooltip: loc.share,
                    icon: const Icon(Icons.share_rounded),
                    onPressed: () {
                      SharePlus.instance.share(
                        ShareParams(files: [XFile(output.path)]),
                      );
                    },
                  ),
                  IconButton(
                    tooltip: loc.open,
                    icon: const Icon(Icons.open_in_new_rounded),
                    onPressed: () => _openOutput(output),
                  ),
                  PopupMenuButton<_OutputAction>(
                    icon: const Icon(Icons.more_vert_rounded),
                    tooltip: 'More actions',
                    onSelected: (action) {
                      switch (action) {
                        case _OutputAction.saveAs:
                          _saveToDevice(output);
                        case _OutputAction.rename:
                          _renameOutput(output);
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: _OutputAction.saveAs,
                        child: Row(
                          children: [
                            Icon(Icons.download_rounded, size: 20),
                            SizedBox(width: 10),
                            Text('Save to Device'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: _OutputAction.rename,
                        child: Row(
                          children: [
                            Icon(Icons.edit_rounded, size: 20),
                            SizedBox(width: 10),
                            Text('Rename'),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    ],
  );
  }
}

class _OcrExtractedTextCard extends StatelessWidget {
  const _OcrExtractedTextCard({required this.result});

  final OcrResult result;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = result.extractedText.trim();
    final hasText = text.isNotEmpty && !result.noText;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.text_snippet_rounded,
                    color: scheme.onPrimaryContainer,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Recognized Text',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      if (hasText)
                        Text(
                          '${result.wordCount} words · ${result.characterCount} chars · ${result.pageCount} page(s)',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                    ],
                  ),
                ),
                if (hasText) ...[
                  IconButton.filledTonal(
                    tooltip: 'Copy all text',
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: text));
                      PfHaptics.success();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Recognized text copied to clipboard'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 6),
                  IconButton.filledTonal(
                    tooltip: 'Share text',
                    icon: const Icon(Icons.share_rounded, size: 18),
                    onPressed: () {
                      SharePlus.instance.share(ShareParams(text: text));
                    },
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            if (!hasText)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.errorContainer.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline_rounded, color: scheme.error, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'No text was detected on this document. Make sure the document is well-lit and oriented properly.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onErrorContainer,
                            ),
                      ),
                    ),
                  ],
                ),
              )
            else
              Container(
                constraints: const BoxConstraints(maxHeight: 220),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
                ),
                child: Scrollbar(
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    child: SelectableText(
                      text,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontFamily: 'monospace',
                            height: 1.45,
                          ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ErrorStage extends ConsumerWidget {
  const _ErrorStage({
    required this.error,
    required this.onRetry,
    required this.onRevalidate,
  });

  final PureError error;
  final VoidCallback onRetry;
  final VoidCallback onRevalidate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final hasProLimits = ref.watch(hasProLimitsProvider);
    final showProUpgrade =
        !hasProLimits && PfProLimits.isProUnlockableError(error);
    final upgradeCopy =
        showProUpgrade ? PfProLimits.upgradeCopyFor(error) : null;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(Icons.error_outline_rounded, color: scheme.error, size: 56),
            const SizedBox(height: 16),
            Text(
              error.message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              error.hint,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (showProUpgrade && upgradeCopy != null) ...[
              const SizedBox(height: 24),
              ProLimitUpgradeCard(
                title: upgradeCopy.title,
                subtitle: upgradeCopy.subtitle,
                onUnlocked: onRevalidate,
              ),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(loc.tryAgain),
            ),
          ],
        ),
      ),
    );
  }
}

/// go_router builder helper (route: /tools/:toolId).
Widget toolFlowBuilder(BuildContext context, GoRouterState state) {
  final tool = ToolFlowScreen.fromRoute(state.pathParameters['toolId'] ?? '');
  if (tool == null) {
    return Scaffold(
      body: Center(
        child: Text(
          AppLocalizations.of(context)?.unknownTool ?? 'Unknown tool',
        ),
      ),
    );
  }
  return ToolFlowScreen(tool: tool);
}
