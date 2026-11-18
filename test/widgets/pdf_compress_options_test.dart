import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purefile/core/pdf/pdf_compress_service.dart';
import 'package:purefile/features/tools/tool_flow_screen.dart';
import 'package:purefile/l10n/generated/app_localizations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('PdfCompressOptions renders consistent button segments without icon jitter', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 360,
                child: PdfCompressOptions(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify all 3 options exist
    expect(find.text('Low'), findsOneWidget);
    expect(find.text('Medium'), findsOneWidget);
    expect(find.text('High'), findsOneWidget);

    // Verify SegmentedButton has showSelectedIcon: false (no check icon)
    final segmentedButton = tester.widget<SegmentedButton<PdfCompressQuality>>(
      find.byType(SegmentedButton<PdfCompressQuality>),
    );
    expect(segmentedButton.showSelectedIcon, isFalse);

    // Get width of segments initially (default: medium)
    final lowFinder = find.ancestor(
      of: find.text('Low'),
      matching: find.byType(InkWell),
    );
    final mediumFinder = find.ancestor(
      of: find.text('Medium'),
      matching: find.byType(InkWell),
    );
    final highFinder = find.ancestor(
      of: find.text('High'),
      matching: find.byType(InkWell),
    );

    final lowWidthInitial = tester.getSize(lowFinder).width;
    final mediumWidthInitial = tester.getSize(mediumFinder).width;
    final highWidthInitial = tester.getSize(highFinder).width;

    // All segments should have equal, consistent width
    expect((lowWidthInitial - mediumWidthInitial).abs(), lessThan(2.0));
    expect((mediumWidthInitial - highWidthInitial).abs(), lessThan(2.0));

    // Tap "High"
    await tester.tap(find.text('High'));
    await tester.pumpAndSettle();

    // Verify sizes remain perfectly identical after selecting High
    final lowWidthAfter = tester.getSize(lowFinder).width;
    final highWidthAfter = tester.getSize(highFinder).width;
    expect(lowWidthAfter, equals(lowWidthInitial));
    expect(highWidthAfter, equals(highWidthInitial));

    // Tap "Low"
    await tester.tap(find.text('Low'));
    await tester.pumpAndSettle();

    final lowWidthAfterLow = tester.getSize(lowFinder).width;
    expect(lowWidthAfterLow, equals(lowWidthInitial));
  });
}
