import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:purefile/core/router.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('static tool routes are not shadowed by the /tools/:toolId catch-all', () {
    // F13-pre regression: /tools/scan was declared AFTER the parameterized
    // route, so go_router served the generic flow for the scanner card.
    final routes = pfRouter.configuration.routes;
    final paths = [
      for (final r in routes)
        if (r is GoRoute) r.path,
    ];
    final catchAllIndex = paths.indexOf('/tools/:toolId');
    expect(catchAllIndex, greaterThan(-1), reason: 'catch-all exists');

    // F14: the vault got its own screen — must precede catch-all.
    final vaultIndex = paths.indexOf('/tools/vault');
    expect(vaultIndex, greaterThan(-1), reason: 'vault route exists');
    expect(vaultIndex < catchAllIndex, isTrue,
        reason: 'static /tools/vault must precede /tools/:toolId');

    // F13-pre regression: if static routes like /tools/scan or /tools/sign
    // are configured (e.g. in dev), they must precede the parameterized route.
    final scanIndex = paths.indexOf('/tools/scan');
    if (scanIndex != -1) {
      expect(scanIndex < catchAllIndex, isTrue,
          reason: 'static /tools/scan must precede /tools/:toolId');
    }
    final signIndex = paths.indexOf('/tools/sign');
    if (signIndex != -1) {
      expect(signIndex < catchAllIndex, isTrue,
          reason: 'static /tools/sign must precede /tools/:toolId');
    }

    // Generic assertion: all static /tools/... routes must precede /tools/:toolId.
    for (int i = 0; i < paths.length; i++) {
      final path = paths[i];
      if (path.startsWith('/tools/') && path != '/tools/:toolId') {
        expect(i < catchAllIndex, isTrue,
            reason: 'static tool route $path must precede /tools/:toolId');
      }
    }
  });
}
