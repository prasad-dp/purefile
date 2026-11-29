import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:purefile/core/errors.dart';
import 'package:purefile/core/monetization/billing_service.dart';
import 'package:purefile/core/monetization/monetization_providers.dart';
import 'package:purefile/core/monetization/pro_limits.dart';
import 'package:purefile/core/retention/review_prompt_service.dart';
import 'package:purefile/widgets/pro_limit_upgrade_card.dart';

class _FakeInAppReview implements InAppReview {
  _FakeInAppReview({this.available = true});

  bool available;
  int requestCount = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<void> requestReview() async {
    requestCount++;
  }

  @override
  Future<void> openStoreListing({String? appStoreId, String? microsoftStoreId}) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PfProLimits.isProUnlockableError', () {
    test('returns true for free-tier limits that fit within Pro caps', () {
      expect(
        PfProLimits.isProUnlockableError(
          FileTooLarge(
            fileName: 'big.pdf',
            sizeBytes: 80 * 1024 * 1024,
            limitBytes: 50 * 1024 * 1024,
          ),
        ),
        isTrue,
      );
      expect(
        PfProLimits.isProUnlockableError(
          const BatchTooLarge(files: 45, limit: 30),
        ),
        isTrue,
      );
      expect(
        PfProLimits.isProUnlockableError(
          BatchTooHeavy(
            totalBytes: 220 * 1024 * 1024,
            limitBytes: 100 * 1024 * 1024,
          ),
        ),
        isTrue,
      );
      expect(
        PfProLimits.isProUnlockableError(
          ZipBombDetected(declaredBytes: 400 * 1024 * 1024),
        ),
        isTrue,
      );
    });

    test('returns false when exceeding Pro ceilings or for non-limit errors', () {
      expect(
        PfProLimits.isProUnlockableError(
          FileTooLarge(
            fileName: 'huge.pdf',
            sizeBytes: 600 * 1024 * 1024,
            limitBytes: 50 * 1024 * 1024,
          ),
        ),
        isFalse,
      );
      expect(
        PfProLimits.isProUnlockableError(
          const BatchTooLarge(files: 150, limit: 30),
        ),
        isFalse,
      );
      expect(
        PfProLimits.isProUnlockableError(
          ZipBombDetected(declaredBytes: 2 * 1024 * 1024 * 1024),
        ),
        isFalse,
      );
      expect(
        PfProLimits.isProUnlockableError(
          const CorruptedFile(fileName: 'broken.pdf'),
        ),
        isFalse,
      );
    });
  });

  group('ReviewPromptService', () {
    test('never prompts on Day 1 or before minSuccessfulJobs threshold', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var now = DateTime(2026, 5, 1, 10, 0);
      final fakeReview = _FakeInAppReview();
      final service = ReviewPromptService(
        inAppReview: fakeReview,
        clock: () => now,
        isMobilePlatform: () => true,
        isConnected: () => true,
      );

      // 3 jobs on Day 1 -> not eligible
      for (var i = 0; i < 3; i++) {
        await service.recordSuccessfulJob(prefs: prefs);
      }
      expect(await service.maybeRequestReview(prefs: prefs), isFalse);
      expect(fakeReview.requestCount, 0);

      // 4th job still on Day 1 (< 24h) -> still not eligible
      await service.recordSuccessfulJob(prefs: prefs);
      expect(await service.maybeRequestReview(prefs: prefs), isFalse);
      expect(fakeReview.requestCount, 0);

      // Advance 25 hours -> now eligible!
      now = now.add(const Duration(hours: 25));
      expect(await service.maybeRequestReview(prefs: prefs), isTrue);
      expect(fakeReview.requestCount, 1);

      // Immediately after -> blocked by 45-day cooldown
      expect(await service.maybeRequestReview(prefs: prefs), isFalse);
      expect(fakeReview.requestCount, 1);

      // Advance 46 days -> eligible again (prompt #2)
      now = now.add(const Duration(days: 46));
      expect(await service.maybeRequestReview(prefs: prefs), isTrue);
      expect(fakeReview.requestCount, 2);

      // Advance 46 days -> eligible again (prompt #3)
      now = now.add(const Duration(days: 46));
      expect(await service.maybeRequestReview(prefs: prefs), isTrue);
      expect(fakeReview.requestCount, 3);

      // Advance 46 days -> hard capped at maxPromptCount (3)
      now = now.add(const Duration(days: 46));
      expect(await service.maybeRequestReview(prefs: prefs), isFalse);
      expect(fakeReview.requestCount, 3);
    });

    test('never prompts while offline even when eligible', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var now = DateTime(2026, 5, 1, 10, 0);
      var online = false;
      final fakeReview = _FakeInAppReview();
      final service = ReviewPromptService(
        inAppReview: fakeReview,
        clock: () => now,
        isMobilePlatform: () => true,
        isConnected: () => online,
      );

      for (var i = 0; i < 4; i++) {
        await service.recordSuccessfulJob(prefs: prefs);
      }
      now = now.add(const Duration(hours: 30));

      expect(await service.maybeRequestReview(prefs: prefs), isFalse);
      expect(fakeReview.requestCount, 0);

      // Comes back online -> now prompts cleanly
      online = true;
      expect(await service.maybeRequestReview(prefs: prefs), isTrue);
      expect(fakeReview.requestCount, 1);
    });

    test('skips prompt and preserves quota when store review API is unavailable',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var now = DateTime(2026, 5, 1, 10, 0);
      final fakeReview = _FakeInAppReview(available: false);
      final service = ReviewPromptService(
        inAppReview: fakeReview,
        clock: () => now,
        isMobilePlatform: () => true,
        isConnected: () => true,
      );

      for (var i = 0; i < 4; i++) {
        await service.recordSuccessfulJob(prefs: prefs);
      }
      now = now.add(const Duration(hours: 30));

      expect(await service.maybeRequestReview(prefs: prefs), isFalse);
      expect(fakeReview.requestCount, 0);
      expect(prefs.getInt(ReviewPromptService.prefKeyPromptCount), isNull);
    });
  });

  group('ProLimitUpgradeCard', () {
    testWidgets(
      'collapses rewarded button when offline and unlocks pass when rewarded ad completes',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        var unlockedCount = 0;

        // 1. Offline mode: rewarded button is hidden (0px collapse), Pro button stays visible
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              billingServiceProvider.overrideWithValue(
                BillingService(prefs: prefs),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: ProLimitUpgradeCard(
                  title: 'Need larger files up to 500 MB?',
                  subtitle: 'Unlock with Pro.',
                  allowRewardedOverride: false,
                  onUnlocked: () => unlockedCount++,
                ),
              ),
            ),
          ),
        );

        expect(find.text('Unlock with Pro'), findsOneWidget);
        expect(find.text('Watch 1 ad for this job'), findsNothing);

        // 2. Online mode: rewarded button appears and activates 1-job Pro pass
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              billingServiceProvider.overrideWithValue(
                BillingService(prefs: prefs),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: ProLimitUpgradeCard(
                  title: 'Need larger files up to 500 MB?',
                  subtitle: 'Unlock with Pro or watch 1 ad.',
                  allowRewardedOverride: true,
                  rewardedAdRunner: ({
                    required isPro,
                    required onEarned,
                    required onDismissed,
                    required onFailedToLoad,
                  }) {
                    onEarned();
                  },
                  onUnlocked: () => unlockedCount++,
                ),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        expect(find.text('Watch 1 ad for this job'), findsOneWidget);
        await tester.tap(find.text('Watch 1 ad for this job'));
        await tester.pumpAndSettle();

        expect(unlockedCount, 1);
        // Card collapses once 1-job Pro pass is active
        expect(find.text('Unlock with Pro'), findsNothing);
      },
    );

    testWidgets('collapses completely for paid Pro users', (tester) async {
      SharedPreferences.setMockInitialValues({
        BillingService.prefKeyIsPro: true,
      });
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            billingServiceProvider.overrideWithValue(
              BillingService(prefs: prefs),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: ProLimitUpgradeCard(
                title: 'Need larger files up to 500 MB?',
                subtitle: 'Unlock with Pro.',
                allowRewardedOverride: true,
                onUnlocked: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('Unlock with Pro'), findsNothing);
      expect(find.text('Watch 1 ad for this job'), findsNothing);
    });
  });
}
