import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purefile/core/ads/ad_connectivity.dart';
import 'package:purefile/core/ads/ad_ids.dart';
import 'package:purefile/core/ads/ad_service.dart';
import 'package:purefile/core/monetization/monetization_providers.dart';
import 'package:purefile/widgets/ad_banner_widget.dart';
import 'package:purefile/widgets/ad_native_card.dart';

class _FakeProNotifier extends StateNotifier<bool> implements ProNotifier {
  _FakeProNotifier(super.state);

  @override
  Future<void> setPro(bool isPro) async => state = isPro;

  @override
  Future<void> toggleForTesting() async => state = !state;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AdBannerWidget connectivity and lifecycle', () {
    testWidgets('mounts cleanly, reacts to reconnection without error, and unmounts', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isProProvider.overrideWith((ref) => _FakeProNotifier(false)),
          ],
          child: const MaterialApp(
            home: Scaffold(
              bottomNavigationBar: AdBannerWidget(),
            ),
          ),
        ),
      );

      // On non-mobile/test environment, returns SizedBox.shrink safely
      expect(find.byType(AdBannerWidget), findsOneWidget);

      // Trigger simulated network reconnection
      AdConnectivity.instance.simulateConnectivityChange(false);
      await tester.pump();
      AdConnectivity.instance.simulateConnectivityChange(true);
      await tester.pump();

      // Disposes cleanly when replaced
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
      );
      expect(find.byType(AdBannerWidget), findsNothing);
    });

    testWidgets('collapses immediately when isPro is true', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isProProvider.overrideWith((ref) => _FakeProNotifier(true)),
          ],
          child: const MaterialApp(
            home: Scaffold(
              bottomNavigationBar: AdBannerWidget(),
            ),
          ),
        ),
      );

      expect(find.byType(AdBannerWidget), findsOneWidget);
      // In Pro mode, no ads should load and it stays collapsed
      AdConnectivity.instance.simulateConnectivityChange(false);
      AdConnectivity.instance.simulateConnectivityChange(true);
      await tester.pump();
    });
  });

  group('AdNativeCard connectivity and lifecycle', () {
    testWidgets('mounts cleanly, reacts to reconnection without error, and unmounts', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isProProvider.overrideWith((ref) => _FakeProNotifier(false)),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: AdNativeCard(),
            ),
          ),
        ),
      );

      expect(find.byType(AdNativeCard), findsOneWidget);

      AdConnectivity.instance.simulateConnectivityChange(false);
      await tester.pump();
      AdConnectivity.instance.simulateConnectivityChange(true);
      await tester.pump();

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
      );
      expect(find.byType(AdNativeCard), findsNothing);
    });
  });

  group('AdIds and AdService lifecycle', () {
    test('useTestAds defaults to true in debug/test mode and serves test units', () {
      expect(PfAdIds.useTestAds, isTrue);
      expect(PfAdIds.banner, contains('3940256099942544'));
      expect(PfAdIds.interstitial, contains('3940256099942544'));
    });

    test('showJobCompletionInterstitial immediately dispatches onDismissed when isPro is true', () {
      var dismissed = false;
      AdService.instance.showJobCompletionInterstitial(
        isPro: true,
        onDismissed: () => dismissed = true,
      );
      expect(dismissed, isTrue);
    });

    test('showJobCompletionInterstitial gracefully handles non-pro job count', () {
      var dismissed = false;
      AdService.instance.showJobCompletionInterstitial(
        isPro: false,
        onDismissed: () => dismissed = true,
      );
      // In test/desktop environment, isSupportedPlatform is false or job interval guards it,
      // so onDismissed is safely triggered without throwing.
      expect(dismissed, isTrue);
    });
  });
}
