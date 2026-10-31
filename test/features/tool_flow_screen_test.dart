import 'package:purefile/core/errors.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purefile/core/formats.dart';
import 'package:purefile/core/jobs/job_controller.dart';
import 'package:purefile/core/tools.dart';
import 'package:purefile/core/validation/validator.dart';
import 'package:purefile/features/tools/tool_flow_screen.dart';
import 'package:purefile/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpTool(
  WidgetTester tester, {
  required PfTool tool,
  required List<String> initialFiles,
}) async {
  final container = ProviderContainer();
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ToolFlowScreen(tool: tool),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  final spec = toolUiSpec(tool.id);
  await container.read(jobFlowProvider.notifier).selectFiles(
        initialFiles,
        allowedMagic: spec.allowedMagic,
        maxFiles: spec.maxFiles,
      );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late String pdfPath1;
  late String pdfPath2;
  late String imgPath;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    tempDir = Directory.systemTemp.createTempSync('pf_tool_test');

    final pdfBytes = List<int>.generate(64, (i) => i);
    pdfBytes[0] = 0x25;
    pdfBytes[1] = 0x50;
    pdfBytes[2] = 0x44;
    pdfBytes[3] = 0x46; // %PDF

    final pngBytes = List<int>.filled(64, 0);
    pngBytes[0] = 0x89;
    pngBytes[1] = 0x50;
    pngBytes[2] = 0x4E;
    pngBytes[3] = 0x47; // \x89PNG

    pdfPath1 = '${tempDir.path}${Platform.pathSeparator}doc1.pdf';
    pdfPath2 = '${tempDir.path}${Platform.pathSeparator}doc2.pdf';
    imgPath = '${tempDir.path}${Platform.pathSeparator}photo.png';

    File(pdfPath1).writeAsBytesSync(pdfBytes);
    File(pdfPath2).writeAsBytesSync(pdfBytes);
    File(imgPath).writeAsBytesSync(pngBytes);
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  group('Compress PDF (single file)', () {
    testWidgets('shows Change file instead of Add more files', (tester) async {
      final tool = kPfTools.firstWhere((t) => t.id == 'pdf_compress');
      await _pumpTool(tester, tool: tool, initialFiles: [pdfPath1]);

      // Should show 'Change file'
      expect(find.text('Change file'), findsOneWidget);
      expect(find.byIcon(Icons.swap_horiz_rounded), findsOneWidget);

      // Should NOT show 'Add more files'
      expect(find.text('Add more files'), findsNothing);
    });
  });

  group('Merge PDF (strict to PDF only)', () {
    test('spec only allows PfMagic.pdf', () {
      final spec = toolUiSpec('pdf_merge');
      expect(spec.allowedMagic, {PfMagic.pdf});
      expect(spec.minFiles, 2);
    });

    test('rejects image files when validating for pdf_merge', () async {
      final spec = toolUiSpec('pdf_merge');
      final result = await validatePick([imgPath], allowedMagic: spec.allowedMagic);
      expect(result.accepted, isEmpty);
      expect(result.rejected, hasLength(1));
      expect(result.rejected.first.$1, 'photo.png');
      expect(result.rejected.first.$2, isA<UnsupportedFormat>());
    });

    testWidgets('shows Add more files for multi-file merge', (tester) async {
      final tool = kPfTools.firstWhere((t) => t.id == 'pdf_merge');
      await _pumpTool(tester, tool: tool, initialFiles: [pdfPath1, pdfPath2]);

      // Multi-file tool: 'Add more files' button is visible
      expect(find.text('Add more files'), findsOneWidget);
      expect(find.byIcon(Icons.add_rounded), findsOneWidget);
    });
  });
}

