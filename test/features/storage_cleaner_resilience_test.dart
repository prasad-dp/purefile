import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:purefile/core/file_io.dart';
import 'package:purefile/core/image_convert_service.dart';
import 'package:purefile/core/pdf/pdf_compress_service.dart';
import 'package:purefile/core/pdf/pdf_merge_service.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempBase;
  late Directory outputsDir;

  setUp(() {
    tempBase = Directory.systemTemp.createTempSync('pf_resilience_test');
    outputsDir = Directory('${tempBase.path}${Platform.pathSeparator}outputs');
    outputsDir.createSync(recursive: true);
  });

  tearDown(() {
    try {
      tempBase.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('Storage cleaner deletion resilience', () {
    test('Merge PDF succeeds even if outputs folder was completely deleted', () async {
      // Create a dummy PDF
      final doc1 = PdfDocument();
      doc1.pages.add().graphics.drawString('Test 1', PdfStandardFont(PdfFontFamily.helvetica, 12));
      final pdfBytes1 = Uint8List.fromList(doc1.saveSync());
      doc1.dispose();

      final pdfFile1 = File('${tempBase.path}${Platform.pathSeparator}doc1.pdf')
        ..writeAsBytesSync(pdfBytes1);

      // Simulate user tapping "Clear Outputs" in Settings (deletes outputs directory completely)
      if (outputsDir.existsSync()) {
        outputsDir.deleteSync(recursive: true);
      }
      expect(outputsDir.existsSync(), isFalse);

      // Run Merge PDF into the deleted directory path
      final result = await pdfMergeTask(
        MergeArgs(
          items: [
            MergeItem(path: pdfFile1.path, name: 'doc1.pdf', isPdf: true),
          ],
          outputDir: outputsDir.path,
        ),
      );

      // Must succeed and recreate directory
      expect(File(result.outputPath).existsSync(), isTrue);
      expect(File(result.outputPath).lengthSync(), greaterThan(0));
    });

    test('atomicWriteBytes and atomicWritePdf recreate missing directory automatically', () async {
      final subDir = Directory('${tempBase.path}${Platform.pathSeparator}deep_missing_dir');
      expect(subDir.existsSync(), isFalse);

      final target = '${subDir.path}${Platform.pathSeparator}test.pdf';
      await atomicWritePdf(target, Uint8List.fromList([1, 2, 3]));
      expect(File(target).existsSync(), isTrue);
      expect(File(target).readAsBytesSync(), [1, 2, 3]);

      final target2 = '${subDir.path}${Platform.pathSeparator}test2.bin';
      await atomicWriteBytes(target2, Uint8List.fromList([4, 5, 6]));
      expect(File(target2).existsSync(), isTrue);
      expect(File(target2).readAsBytesSync(), [4, 5, 6]);
    });

    test('Convert Image succeeds even if outputs folder was deleted', () async {
      // Create a minimal 1x1 PNG
      final pngBytes = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53,
        0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41,
        0x54, 0x08, 0xD7, 0x63, 0xF8, 0xCF, 0xC0, 0x00,
        0x00, 0x03, 0x01, 0x01, 0x00, 0x18, 0xDD, 0x8D,
        0xB0, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
        0x44, 0xAE, 0x42, 0x60, 0x82
      ]);

      final imgFile = File('${tempBase.path}${Platform.pathSeparator}sample.png')
        ..writeAsBytesSync(pngBytes);

      // Simulate output directory deleted
      if (outputsDir.existsSync()) {
        outputsDir.deleteSync(recursive: true);
      }
      expect(outputsDir.existsSync(), isFalse);

      final result = await imageConvertTask(
        ImageConvertArgs(
          items: [ImageConvertItem(path: imgFile.path, name: 'sample.png')],
          outputDir: outputsDir.path,
          target: ImageTarget.jpeg,
        ),
      );

      expect(result.files, hasLength(1));
      expect(File(result.files.first.path).existsSync(), isTrue);
    });
  });
}
