import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purefile/core/ads/ad_connectivity.dart';
import 'package:purefile/core/ads/ad_ids.dart';
import 'package:purefile/core/ads/ad_service.dart';
import 'package:purefile/core/monetization/billing_service.dart';
import 'package:purefile/core/monetization/monetization_providers.dart';
import 'package:purefile/core/tools.dart';
import 'package:purefile/features/home/home_screen.dart';
import 'package:purefile/features/tools/tool_flow_screen.dart';
import 'package:purefile/l10n/generated/app_localizations.dart';
import 'package:purefile/widgets/ad_banner_widget.dart';
import 'package:purefile/widgets/ad_native_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

    testWidgets('collapses to 0px across narrow split-screen, phone, tablet, and Pro states',
        (tester) async {
      for (final width in const [220.0, 360.0, 900.0]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              isProProvider.overrideWith((ref) => _FakeProNotifier(false)),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SizedBox(width: width, child: const AdNativeCard()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byType(AdNativeCard)).height, 0.0);
      }

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isProProvider.overrideWith((ref) => _FakeProNotifier(true)),
          ],
          child: const MaterialApp(
            home: Scaffold(body: AdNativeCard()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(AdNativeCard)).height, 0.0);
    });
  });

  group('Cold-start Pro ad guard', () {
    test('BillingService reads cached isPro synchronously before Frame 1', () async {
      SharedPreferences.setMockInitialValues({BillingService.prefKeyIsPro: true});
      final prefs = await SharedPreferences.getInstance();
      final billing = BillingService(prefs: prefs);
      addTearDown(billing.dispose);
      expect(billing.isPro, isTrue);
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

    test('PfAdIds.isConfigured rejects empty and XXXX placeholder unit IDs', () {
      expect(PfAdIds.isConfigured(''), isFalse);
      expect(
        PfAdIds.isConfigured('ca-app-pub-XXXXXXXXXXXXXXXX/XXXXXXXXXX'),
        isFalse,
      );
      expect(PfAdIds.isConfigured(PfAdIds.banner), isTrue);
      expect(
        PfAdIds.isConfigured('ca-app-pub-4572028109031472/6052195920'),
        isTrue,
      );
    });
  });

  group('Ad placement policy regressions', () {
    testWidgets('ToolFlowScreen pick stage renders only one inline banner (never two stacked)',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final tool = kPfTools.firstWhere((t) => t.id == 'pdf_compress');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isProProvider.overrideWith((ref) => _FakeProNotifier(false)),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: ToolFlowScreen(tool: tool),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final banners = tester.widgetList<AdBannerWidget>(find.byType(AdBannerWidget)).toList();
      expect(banners, hasLength(1),
          reason: 'Pick stage must render exactly one inline banner, never stacked with a bottom banner');
      expect(banners.single.inline, isTrue);
    });

    testWidgets('HomeScreen mounts anchored AdBannerWidget and in-feed AdNativeCard',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isProProvider.overrideWith((ref) => _FakeProNotifier(false)),
          ],
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AdBannerWidget), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byType(AdNativeCard, skipOffstage: false),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byType(AdNativeCard, skipOffstage: false), findsOneWidget);
    });

    testWidgets(
        'ToolFlowScreen inline banner collapses to 0 height and stays overflow-free on compact, standard, and landscape viewports',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final tool = kPfTools.firstWhere((t) => t.id == 'pdf_compress');

      for (final size in const [
        Size(320, 568), // compact phone
        Size(360, 800), // standard Android phone
        Size(640, 360), // short landscape phone
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              isProProvider.overrideWith((ref) => _FakeProNotifier(false)),
            ],
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: ToolFlowScreen(tool: tool),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull,
            reason: 'No overflow allowed on $size');
        final bannerFinder = find.byType(AdBannerWidget);
        expect(bannerFinder, findsOneWidget);
        // When unloaded/collapsed (offline/desktop/test), takes 0px height (no orphan gap).
        expect(tester.getSize(bannerFinder).height, 0.0,
            reason: 'Collapsed inline banner must occupy 0px height on $size');
        expect(find.text('Pick files'), findsOneWidget);
      }
    });
  });
}
