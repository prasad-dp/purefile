import '../constants.dart';
import '../errors.dart';

/// Dynamic limits for PureFile based on user's Pro status.
///
/// Free users get the standard generous offline toolset.
/// Pro users unlock massive file sizes, huge batches, and ultra high DPI.
abstract final class PfProLimits {
  /// Maximum size of a single file in bytes.
  static int maxFileBytes({required bool isPro}) =>
      isPro ? 500 * 1024 * 1024 : PfLimits.maxFileBytes; // 500 MB vs 50 MB

  /// Maximum number of files in one job.
  static int maxBatchFiles({required bool isPro}) =>
      isPro ? 100 : PfLimits.maxBatchFiles; // 100 files vs 30 files

  /// Maximum combined size of a batch job in bytes.
  static int maxBatchBytes({required bool isPro}) =>
      isPro ? 500 * 1024 * 1024 : PfLimits.maxBatchBytes; // 500 MB vs 100 MB

  /// Available DPI presets for PDF to Image conversion.
  static List<double> dpiPresets({required bool isPro}) =>
      isPro ? const [1.0, 2.0, 3.0, 4.0] : const [1.0, 2.0];

  /// Maximum extracted archive size (zip-bomb guard).
  static int maxExtractedBytes({required bool isPro}) =>
      isPro ? 1024 * 1024 * 1024 : PfLimits.maxExtractedBytes; // 1 GB vs 200 MB

  /// Maximum number of saved signatures in Signature Studio library.
  static int maxSavedSignatures({required bool isPro}) =>
      isPro ? 999 : 1;

  /// Returns true when [error] is a free-tier limit error that Pro (or a
  /// one-job rewarded pass) can actually unlock — never promising an upgrade
  /// for files/batches/zip bombs that also exceed Pro's own safety ceilings.
  static bool isProUnlockableError(PureError error) => switch (error) {
        FileTooLarge(:final sizeBytes, :final limitBytes) =>
          limitBytes < maxFileBytes(isPro: true) &&
              sizeBytes <= maxFileBytes(isPro: true),
        BatchTooLarge(:final files, :final limit) =>
          limit < maxBatchFiles(isPro: true) &&
              files <= maxBatchFiles(isPro: true),
        BatchTooHeavy(:final totalBytes, :final limitBytes) =>
          limitBytes < maxBatchBytes(isPro: true) &&
              totalBytes <= maxBatchBytes(isPro: true),
        ZipBombDetected(:final declaredBytes) =>
          declaredBytes > maxExtractedBytes(isPro: false) &&
              declaredBytes <= maxExtractedBytes(isPro: true),
        _ => false,
      };

  /// Contextual headline and description explaining what unlocking Pro grants
  /// for a specific limit error.
  static ({String title, String subtitle}) upgradeCopyFor(PureError error) =>
      switch (error) {
        FileTooLarge() => (
            title: 'Need larger files up to 500 MB?',
            subtitle:
                'Unlock Pro for 500 MB files, 100-file batches, and zero ads — or unlock this job once.',
          ),
        BatchTooLarge() => (
            title: 'Need up to 100 files per batch?',
            subtitle:
                'Unlock Pro for 100-file batches, 500 MB jobs, and zero ads — or unlock this job once.',
          ),
        BatchTooHeavy() => (
            title: 'Need combined batches up to 500 MB?',
            subtitle:
                'Unlock Pro for 500 MB jobs, 100-file batches, and zero ads — or unlock this job once.',
          ),
        ZipBombDetected() => (
            title: 'Need archive extraction up to 1 GB?',
            subtitle:
                'Unlock Pro to extract archives up to 1 GB with zero ads — or unlock this job once.',
          ),
        _ => (
            title: 'Unlock PureFile Pro',
            subtitle:
                'Get 500 MB files, 100-file batches, 600 DPI exports, and zero ads.',
          ),
      };
}
