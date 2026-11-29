import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Manages network connectivity events specifically for AdMob lifecycle:
/// automatically triggers ad retries and preloads when network connectivity
/// transitions from offline to online.
class AdConnectivity {
  AdConnectivity({
    Connectivity? connectivity,
    @visibleForTesting bool forceSupportedForTesting = false,
  })  : _connectivity = connectivity ?? Connectivity(),
        _forceSupported = forceSupportedForTesting;

  /// Global shared instance.
  static AdConnectivity instance = AdConnectivity();

  final Connectivity _connectivity;
  final bool _forceSupported;
  StreamSubscription<List<ConnectivityResult>>? _subscription;

  final StreamController<bool> _connectivityController =
      StreamController<bool>.broadcast();
  final StreamController<void> _reconnectController =
      StreamController<void>.broadcast();

  bool _initialized = false;
  bool _isConnected = true;

  bool get isSupportedPlatform =>
      _forceSupported ||
      (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

  /// Stream of connectivity status changes (true = connected, false = disconnected).
  Stream<bool> get onConnectivityChanged => _connectivityController.stream;

  /// Stream that emits an event ONLY when the device transitions from offline to online.
  Stream<void> get onReconnected => _reconnectController.stream;

  /// Current known connectivity status.
  bool get isConnected => _isConnected;

  /// Starts listening to platform connectivity events.
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    if (!isSupportedPlatform) {
      // In desktop/test environment, default to connected and no-op platform listener
      _isConnected = true;
      _connectivityController.add(true);
      return;
    }

    try {
      final initialResults = await _connectivity.checkConnectivity();
      _isConnected = isAnyConnected(initialResults);
      _connectivityController.add(_isConnected);
    } catch (e) {
      debugPrint('[AdConnectivity] Initial check failed: $e');
      _isConnected = true; // Fallback to optimistic
      _connectivityController.add(true);
    }

    try {
      _subscription = _connectivity.onConnectivityChanged.listen(
        (results) {
          final newlyConnected = isAnyConnected(results);
          _updateStatus(newlyConnected);
        },
        onError: (Object err) {
          debugPrint('[AdConnectivity] Connectivity stream error: $err');
        },
      );
    } catch (e) {
      debugPrint('[AdConnectivity] Failed to attach connectivity listener: $e');
    }
  }

  void _updateStatus(bool newlyConnected) {
    if (newlyConnected == _isConnected) return;

    final wasOffline = !_isConnected;
    _isConnected = newlyConnected;
    _connectivityController.add(_isConnected);

    if (wasOffline && newlyConnected) {
      debugPrint(
        '[AdConnectivity] Network connection restored. Notifying ad reload listeners.',
      );
      _reconnectController.add(null);
    }
  }

  /// Helper to test reconnection manually or in unit tests.
  @visibleForTesting
  void simulateConnectivityChange(bool isConnected) {
    _updateStatus(isConnected);
  }

  /// Evaluates whether any result in [results] represents an active network connection.
  static bool isAnyConnected(List<ConnectivityResult> results) {
    if (results.isEmpty) return false;
    return results.any((r) => r != ConnectivityResult.none);
  }

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
    _connectivityController.close();
    _reconnectController.close();
    _initialized = false;
  }
}

/// Riverpod provider for AdConnectivity.
final adConnectivityProvider = Provider<AdConnectivity>((ref) {
  final service = AdConnectivity.instance;
  service.initialize();
  return service;
});

/// Riverpod stream provider for live connectivity state.
final isOnlineProvider = StreamProvider<bool>((ref) async* {
  final connectivity = ref.watch(adConnectivityProvider);
  yield connectivity.isConnected;
  yield* connectivity.onConnectivityChanged;
});
