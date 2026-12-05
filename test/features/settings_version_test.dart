import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:purefile/core/monetization/billing_service.dart';
import 'package:purefile/core/monetization/monetization_providers.dart';
import 'package:purefile/features/settings/settings_screen.dart';
import 'package:purefile/l10n/generated/app_localizations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Settings About row dynamically displays runtime app version',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    PackageInfo.setMockInitialValues(
      appName: 'PureFile',
      packageName: 'com.purefile.toolbox',
      version: '1.0.1',
      buildNumber: '2',
      buildSignature: '',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          billingServiceProvider.overrideWithValue(
            BillingService(prefs: prefs),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Scroll down to the About section at the bottom of Settings.
    final listView = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('About PureFile'),
      200,
      scrollable: listView,
    );

    expect(find.text('About PureFile'), findsOneWidget);
    expect(find.textContaining('PureFile 1.0.1 (2)'), findsOneWidget);
  });
}
