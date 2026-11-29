import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purefile/features/home/home_screen.dart';
import 'package:purefile/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpHome(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const HomeScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('tapping search field focuses and shows clear button when text typed', (tester) async {
    await _pumpHome(tester);

    final textFieldFinder = find.byType(TextField);
    expect(textFieldFinder, findsOneWidget);

    // Initial state: no clear button
    expect(find.byIcon(Icons.close_rounded), findsNothing);

    // Tap to focus and enter text
    await tester.tap(textFieldFinder);
    await tester.enterText(textFieldFinder, 'pdf');
    await tester.pumpAndSettle();

    // Suffix clear button appears
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);

    // Quick access header should be hidden during search
    expect(find.text('Quick Access'), findsNothing);

    // Clear search using the clear button
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();

    // Cleared: Quick Access is visible again
    expect(find.text('Quick Access'), findsOneWidget);
    expect(find.byIcon(Icons.close_rounded), findsNothing);
  });

  testWidgets('tapping outside search field unfocuses keyboard', (tester) async {
    await _pumpHome(tester);

    final textFieldFinder = find.byType(TextField);
    await tester.tap(textFieldFinder);
    await tester.pumpAndSettle();

    final editableText = tester.state<EditableTextState>(find.byType(EditableText));
    expect(editableText.currentTextEditingValue.text, isEmpty);

    // Tap outside (e.g. on the title or background)
    await tester.tap(find.text('PureFile'));
    await tester.pumpAndSettle();

    // Focus is lost
    final FocusNode focusNode = tester.widget<TextField>(textFieldFinder).focusNode!;
    expect(focusNode.hasFocus, isFalse);
  });

  testWidgets('device back button clears active search and returns to home page', (tester) async {
    await _pumpHome(tester);

    final textFieldFinder = find.byType(TextField);
    await tester.tap(textFieldFinder);
    await tester.enterText(textFieldFinder, 'merge');
    await tester.pumpAndSettle();

    // Unfocus keyboard first to simulate soft keyboard dismissal
    final FocusNode focusNode = tester.widget<TextField>(textFieldFinder).focusNode!;
    focusNode.unfocus();
    await tester.pumpAndSettle();

    // User is searching: Quick Access is hidden
    expect(find.text('Quick Access'), findsNothing);

    // Simulate device back button press
    final dynamic widgetsAppState = tester.state(find.byType(WidgetsApp));
    await widgetsAppState.didPopRoute();
    await tester.pumpAndSettle();

    // Search query is cleared and home page is restored (Quick Access visible)
    expect(find.text('Quick Access'), findsOneWidget);
    expect(find.byIcon(Icons.close_rounded), findsNothing);
  });

  testWidgets('renders without overflow on narrow phone viewports and scaled text',
      (tester) async {
    for (final size in const [
      Size(360, 800),
      Size(390, 844),
      Size(560, 800),
    ]) {
      for (final textScale in const [1.0, 1.35]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(textScale),
                ),
                child: child!,
              ),
              home: const HomeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Scroll through the tool grid so all ToolCards lay out.
        final scrollable = find.byType(Scrollable).first;
        await tester.drag(scrollable, const Offset(0, -600));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      }
    }
  });
}

