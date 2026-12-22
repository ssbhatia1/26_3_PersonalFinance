import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/sync/sync_connectivity_monitor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sync starts once when connectivity returns and again after a later outage', () async {
    final changes = StreamController<List<ConnectivityResult>>();
    var available = false;
    var syncAttempts = 0;
    final monitor = SyncConnectivityMonitor(
      checkConnectivity: () async =>
          available ? [ConnectivityResult.wifi] : [ConnectivityResult.none],
      connectivityChanges: changes.stream,
      onAvailable: () => syncAttempts++,
    );

    monitor.start();
    await Future<void>.delayed(Duration.zero);
    available = true;
    changes.add([ConnectivityResult.wifi]);
    await Future<void>.delayed(Duration.zero);
    changes.add([ConnectivityResult.wifi]);
    await Future<void>.delayed(Duration.zero);
    expect(syncAttempts, 1);

    available = false;
    changes.add([ConnectivityResult.none]);
    await Future<void>.delayed(Duration.zero);
    available = true;
    changes.add([ConnectivityResult.ethernet]);
    await Future<void>.delayed(Duration.zero);
    expect(syncAttempts, 2);

    await monitor.dispose();
    await changes.close();
  });

  test('sync monitor checks initial connectivity and stops after disposal', () async {
    final changes = StreamController<List<ConnectivityResult>>();
    var syncAttempts = 0;
    final monitor = SyncConnectivityMonitor(
      checkConnectivity: () async => [ConnectivityResult.wifi],
      connectivityChanges: changes.stream,
      onAvailable: () => syncAttempts++,
    );

    monitor.start();
    await Future<void>.delayed(Duration.zero);
    expect(syncAttempts, 1);
    await monitor.dispose();
    changes.add([ConnectivityResult.none]);
    changes.add([ConnectivityResult.wifi]);
    await Future<void>.delayed(Duration.zero);
    expect(syncAttempts, 1);

    await changes.close();
  });
}
