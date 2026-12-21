import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

/// Starts a callback only when the device transitions from offline to online.
/// Connectivity type is only a signal to try synchronization; HTTP failures are
/// still handled by the sync coordinator because a network interface may not
/// have Internet access.
class SyncConnectivityMonitor {
  SyncConnectivityMonitor({
    required Future<List<ConnectivityResult>> Function() checkConnectivity,
    required Stream<List<ConnectivityResult>> connectivityChanges,
    required FutureOr<void> Function() onAvailable,
  })  : _checkConnectivity = checkConnectivity,
        _connectivityChanges = connectivityChanges,
        _onAvailable = onAvailable;

  final Future<List<ConnectivityResult>> Function() _checkConnectivity;
  final Stream<List<ConnectivityResult>> _connectivityChanges;
  final FutureOr<void> Function() _onAvailable;
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  bool _networkAvailable = false;
  bool _disposed = false;

  void start() {
    if (_subscription != null || _disposed) return;
    try {
      _subscription = _connectivityChanges.listen(
        (results) => _updateAvailability(_hasNetwork(results)),
        onError: (Object _) {},
      );
    } catch (_) {
      // A platform channel may be unavailable in tests or during plugin startup.
    }
    unawaited(_readInitialConnectivity());
  }

  Future<void> _readInitialConnectivity() async {
    try {
      _updateAvailability(_hasNetwork(await _checkConnectivity()));
    } catch (_) {
      // Missing platform plugins and transient platform errors leave local-first
      // operation available; the app-resume listener can check again later.
    }
  }

  void _updateAvailability(bool available) {
    if (_disposed) return;
    final restored = available && !_networkAvailable;
    _networkAvailable = available;
    if (restored) {
      unawaited(Future<void>.sync(_onAvailable).catchError((Object _) {}));
    }
  }

  static bool _hasNetwork(List<ConnectivityResult> results) =>
      results.any((result) => result != ConnectivityResult.none);

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      await _subscription?.cancel();
    } catch (_) {
      // Disposal must not interfere with application shutdown.
    }
    _subscription = null;
  }
}
