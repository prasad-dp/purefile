import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purefile/core/ads/ad_connectivity.dart';
import 'package:purefile/core/ads/ad_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AdConnectivity helper methods', () {
    test('isAnyConnected returns false for empty or none results', () {
      expect(AdConnectivity.isAnyConnected([]), isFalse);
      expect(AdConnectivity.isAnyConnected([ConnectivityResult.none]), isFalse);
    });

    test('isAnyConnected returns true for active connection types', () {
      expect(AdConnectivity.isAnyConnected([ConnectivityResult.wifi]), isTrue);
      expect(AdConnectivity.isAnyConnected([ConnectivityResult.mobile]), isTrue);
      expect(AdConnectivity.isAnyConnected([ConnectivityResult.ethernet]), isTrue);
      expect(AdConnectivity.isAnyConnected([ConnectivityResult.vpn]), isTrue);
      expect(
        AdConnectivity.isAnyConnected([
          ConnectivityResult.none,
          ConnectivityResult.wifi,
        ]),
        isTrue,
      );
    });
  });

  group('AdConnectivity simulation and reconnection triggers', () {
    late AdConnectivity connectivity;

    setUp(() {
      connectivity = AdConnectivity(forceSupportedForTesting: true);
    });

    tearDown(() {
      connectivity.dispose();
    });

    test('emits onConnectivityChanged when connection status updates', () async {
      final statuses = <bool>[];
      final sub = connectivity.onConnectivityChanged.listen(statuses.add);

      connectivity.simulateConnectivityChange(false);
      connectivity.simulateConnectivityChange(true);

      await pumpEventQueue();
      await sub.cancel();

      expect(statuses, [false, true]);
    });

    test('emits onReconnected ONLY when transitioning from offline to online', () async {
      int reconnectedEvents = 0;
      final sub = connectivity.onReconnected.listen((_) {
        reconnectedEvents++;
      });

      // Initially online -> go offline
      connectivity.simulateConnectivityChange(false);
      await pumpEventQueue();
      expect(reconnectedEvents, 0);

      // Offline -> Online (Reconnection event!)
      connectivity.simulateConnectivityChange(true);
      await pumpEventQueue();
      expect(reconnectedEvents, 1);

      // Online -> Online (Redundant event, should NOT re-trigger reconnection)
      connectivity.simulateConnectivityChange(true);
      await pumpEventQueue();
      expect(reconnectedEvents, 1);

      // Offline -> Online again (Second reconnection event!)
      connectivity.simulateConnectivityChange(false);
      connectivity.simulateConnectivityChange(true);
      await pumpEventQueue();
      expect(reconnectedEvents, 2);

      await sub.cancel();
    });
  });

  group('AdService lifecycle', () {
    test('AdService instance initializes cleanly and disposes safely', () async {
      final service = AdService.instance;
      await service.initialize();
      // Safe no-op or clean exit on desktop/test environments
      service.dispose();
    });
  });
}
