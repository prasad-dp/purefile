import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purefile/core/privacy/crash_log_store.dart';
import 'package:purefile/features/settings/privacy_dashboard_screen.dart';
import 'package:purefile/features/settings/report_problem_sheet.dart';
import 'package:purefile/features/settings/settings_screen.dart';
import 'package:purefile/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    tempDir = Directory.systemTemp.createTempSync('pf_report_test');
  });

  tearDown(() {
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('Report a Problem & Crash Log flow', () {
    testWidgets('Settings screen renders Report a Problem and opens sheet on tap', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll down to bring "Report a Problem" into view
      await tester.drag(find.byType(ListView), const Offset(0, -350));
      await tester.pumpAndSettle();

      final reportFinder = find.text('Report a Problem');
      expect(reportFinder, findsOneWidget);

      // Tap on it to open the bottom sheet
      await tester.tap(reportFinder);
      await tester.pumpAndSettle();

      // Verify the ReportProblemSheet is shown
      expect(find.byType(ReportProblemSheet), findsOneWidget);
      expect(find.text('Feedback & local diagnostics'), findsOneWidget);
      expect(find.text('Share Diagnostic Report'), findsOneWidget);
    });

    testWidgets('PrivacyDashboardScreen does not expose crash log directly', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: PrivacyDashboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Crash log title is absent from the privacy dashboard
      expect(find.text('Crash log'), findsNothing);
      expect(find.text('Local-only diagnostics · never sent anywhere'), findsNothing);
    });

    testWidgets('ReportProblemSheet displays crash count when entries exist', (tester) async {
      final logFile = File('${tempDir.path}${Platform.pathSeparator}crash.log');
      final mockStore = CrashLogStore(fileResolver: () => logFile);
      mockStore.append('flutter', 'Test error log for verification');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            crashLogStoreProvider.overrideWithValue(mockStore),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: ReportProblemSheet(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 issue recorded locally'), findsOneWidget);
      expect(find.text('Tap to inspect or clear error log'), findsOneWidget);
    });
  });
}
