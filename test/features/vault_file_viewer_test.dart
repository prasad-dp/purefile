import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purefile/core/vault/vault_store.dart';
import 'package:purefile/features/vault/vault_file_viewer.dart';
import 'package:purefile/l10n/generated/app_localizations.dart';

void main() {
  testWidgets('VaultFileViewer renders image with in-memory zero-disk badge', (tester) async {
    final item = VaultItem(
      id: 'item-1',
      name: 'private_id.jpg',
      sizeBytes: 1024,
      addedAt: DateTime.now(),
    );

    // 1x1 transparent PNG bytes
    final dummyBytes = Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
      0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
      0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
      0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
    ]);

    var saveCalled = false;
    var externalCalled = false;
    var removeCalled = false;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: VaultFileViewer(
          item: item,
          bytes: dummyBytes,
          isPdf: false,
          onSaveBack: () => saveCalled = true,
          onRemove: () => removeCalled = true,
          onOpenExternal: () => externalCalled = true,
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Verify file name and privacy badge are rendered
    expect(find.text('private_id.jpg'), findsOneWidget);
    expect(find.text('Private in-memory view · Zero disk footprint'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);

    // Open options menu
    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Save to device…'), findsOneWidget);
    expect(find.text('Open in external app?'), findsOneWidget);
    expect(find.text('Remove file'), findsOneWidget);

    // Tap 'Save to device…'
    await tester.tap(find.text('Save to device…'));
    await tester.pumpAndSettle();
    expect(saveCalled, isTrue);

    // Tap 'Open in external app?' -> shows confirmation warning
    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open in external app?'));
    await tester.pumpAndSettle();

    // Dialog must warn user before decrypting to disk
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      find.textContaining('Opening in an external app will temporarily decrypt a copy'),
      findsOneWidget,
    );

    // Confirm dialog
    await tester.tap(find.widgetWithText(FilledButton, 'Open'));
    await tester.pumpAndSettle();
    expect(externalCalled, isTrue);

    // Tap 'Remove file'
    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove file'));
    await tester.pumpAndSettle();
    expect(removeCalled, isTrue);
  });
}
