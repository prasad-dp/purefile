import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ads/ad_connectivity.dart';

/// Manages Google Play / App Store In-App Review prompts after repeated
/// successful jobs.
///
/// Retention & store-policy rules:
/// - Never prompts on Day 1 (requires >= [minInstallAge] since first job).
/// - Never prompts on errors or right after a single use (requires >=
///   [minSuccessfulJobs] completed jobs).
/// - Never prompts while offline (keeps offline UX 100% clean).
/// - Enforces a [minCooldown] (45 days) and a hard [maxPromptCount] cap (3).
class ReviewPromptService {
  ReviewPromptService({
    InAppReview? inAppReview,
    DateTime Function()? clock,
    bool Function()? isMobilePlatform,
    bool Function()? isConnected,
  })  : _clock = clock ?? DateTime.now,
        _isMobilePlatform = isMobilePlatform ?? _defaultIsMobilePlatform,
        _isConnected = isConnected ?? (() => AdConnectivity.instance.isConnected) {
    _inAppReview = inAppReview;
  }

  static final ReviewPromptService instance = ReviewPromptService();

  static const String prefKeyFirstJobMs = 'pf.review.first_job_ms';
  static const String prefKeySuccessfulJobs = 'pf.review.successful_jobs';
  static const String prefKeyLastPromptMs = 'pf.review.last_prompt_ms';
  static const String prefKeyPromptCount = 'pf.review.prompt_count';

  /// Minimum completed jobs before asking for a rating (sweet spot: 3–5).
  static const int minSuccessfulJobs = 4;

  /// Never ask on Day 1 — wait at least 24 hours after first successful job.
  static const Duration minInstallAge = Duration(hours: 24);

  /// Minimum time between successive review prompt attempts.
  static const Duration minCooldown = Duration(days: 45);

  /// Lifetime cap on review prompt requests.
  static const int maxPromptCount = 3;

  InAppReview? _inAppReview;
  InAppReview get _review => _inAppReview ??= InAppReview.instance;
  final DateTime Function() _clock;
  final bool Function() _isMobilePlatform;
  final bool Function() _isConnected;

  static bool _defaultIsMobilePlatform() =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Records a successfully completed job. Safe to call offline or in tests.
  Future<int> recordSuccessfulJob({SharedPreferences? prefs}) async {
    try {
      final store = prefs ?? await SharedPreferences.getInstance();
      final nowMs = _clock().millisecondsSinceEpoch;
      if (!store.containsKey(prefKeyFirstJobMs)) {
        await store.setInt(prefKeyFirstJobMs, nowMs);
      }
      final nextCount = (store.getInt(prefKeySuccessfulJobs) ?? 0) + 1;
      await store.setInt(prefKeySuccessfulJobs, nextCount);
      return nextCount;
    } catch (_) {
      return 0;
    }
  }

  /// Returns whether all retention and cooldown criteria are satisfied.
  Future<bool> isEligible({SharedPreferences? prefs}) async {
    if (!_isMobilePlatform() || !_isConnected()) return false;
    try {
      final store = prefs ?? await SharedPreferences.getInstance();
      final jobs = store.getInt(prefKeySuccessfulJobs) ?? 0;
      if (jobs < minSuccessfulJobs) return false;

      final promptCount = store.getInt(prefKeyPromptCount) ?? 0;
      if (promptCount >= maxPromptCount) return false;

      final now = _clock();
      final firstJobMs = store.getInt(prefKeyFirstJobMs);
      if (firstJobMs == null) return false;
      final firstJob = DateTime.fromMillisecondsSinceEpoch(firstJobMs);
      if (now.difference(firstJob) < minInstallAge) return false;

      final lastPromptMs = store.getInt(prefKeyLastPromptMs);
      if (lastPromptMs != null) {
        final lastPrompt = DateTime.fromMillisecondsSinceEpoch(lastPromptMs);
        if (now.difference(lastPrompt) < minCooldown) return false;
      }

      return true;
    } catch (_) {
      return false;
    }
  }

  /// Requests the native Google Play / App Store In-App Review sheet if the
  /// user meets all eligibility rules. Returns `true` if a review request was
  /// dispatched to the platform.
  Future<bool> maybeRequestReview({SharedPreferences? prefs}) async {
    final eligible = await isEligible(prefs: prefs);
    if (!eligible) return false;

    try {
      final available = await _review.isAvailable();
      if (!available) return false;

      final store = prefs ?? await SharedPreferences.getInstance();
      final nowMs = _clock().millisecondsSinceEpoch;
      final promptCount = (store.getInt(prefKeyPromptCount) ?? 0) + 1;
      // Record attempt BEFORE invoking requestReview so we never re-prompt in a loop.
      await store.setInt(prefKeyLastPromptMs, nowMs);
      await store.setInt(prefKeyPromptCount, promptCount);

      await _review.requestReview();
      return true;
    } catch (e) {
      debugPrint('[ReviewPromptService] In-app review unavailable: $e');
      return false;
    }
  }
}
