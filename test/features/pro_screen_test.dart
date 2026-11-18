import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purefile/core/monetization/monetization_providers.dart';
import 'package:purefile/features/pro/pro_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockProNotifier extends StateNotifier<bool> implements ProNotifier {
  _MockProNotifier(super.state);

  @override
  Future<void> setPro(bool isPro) async => state = isPro;

  @override
  Future<void> toggleForTesting() async => state = !state;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ProScreen Widget Tests', () {
    testWidgets('renders all plans, strikethroughs, and discount badges without overflow', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isProProvider.overrideWith((ref) => _MockProNotifier(false)),
          ],
          child: const MaterialApp(
            home: ProScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Header and Promo Banner
      expect(find.text('PureFile Pro'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('LIMITED-TIME OFFER'), 200);
      expect(find.text('LIMITED-TIME OFFER'), findsOneWidget);
      expect(find.text('SAVE UP TO 75%'), findsOneWidget);

      // Scroll to reveal all plans
      await tester.scrollUntilVisible(find.text('Lifetime Unlock'), 200);
      expect(find.text('Lifetime Unlock'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Annual Plan'), 200);
      expect(find.text('Annual Plan'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Monthly Plan'), 200);
      expect(find.text('Monthly Plan'), findsOneWidget);

      // Discount badges present
      expect(find.text('50% OFF'), findsWidgets);

      // Upgrade Button present
      await tester.scrollUntilVisible(find.text('Unlock PureFile Pro'), 200);
      expect(find.text('Unlock PureFile Pro'), findsOneWidget);

      // Tap on Annual plan
      await tester.scrollUntilVisible(find.text('Annual Plan'), 200);
      await tester.tap(find.text('Annual Plan'), warnIfMissed: false);
      await tester.pumpAndSettle();

      // Tap on Monthly plan
      await tester.scrollUntilVisible(find.text('Monthly Plan'), 200);
      await tester.tap(find.text('Monthly Plan'), warnIfMissed: false);
      await tester.pumpAndSettle();

      // Tap on Lifetime plan
      await tester.scrollUntilVisible(find.text('Lifetime Unlock'), 200);
      await tester.tap(find.text('Lifetime Unlock'), warnIfMissed: false);
      await tester.pumpAndSettle();

      // Tap Upgrade Button in test environment
      await tester.scrollUntilVisible(find.text('Unlock PureFile Pro'), 200);
      await tester.tap(find.text('Unlock PureFile Pro'), warnIfMissed: false);
      await tester.pumpAndSettle();
    });

    testWidgets('renders correctly in Pro Active state', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isProProvider.overrideWith((ref) => _MockProNotifier(true)),
          ],
          child: const MaterialApp(
            home: ProScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PureFile Pro Active'), findsOneWidget);
      expect(find.text('All Pro limits unlocked · Ads disabled'), findsOneWidget);
      expect(find.text('Switch to Free (Test Mode)'), findsOneWidget);
    });
  });
}
