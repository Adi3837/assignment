import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Debug knobs for demos: override real connectivity without flipping OS radios.
enum NetworkDebugOverride {
  none,
  forceOffline,
  forceOnline,
}

final networkDebugOverrideProvider =
    StateProvider<NetworkDebugOverride>((ref) => NetworkDebugOverride.none);

final connectivityClientProvider = Provider<Connectivity>((ref) => Connectivity());

/// Answers "are we allowed to hit the network?" combining OS signal + debug override.
class ConnectivityService {
  ConnectivityService({
    required Connectivity connectivity,
    required NetworkDebugOverride Function() readOverride,
  })  : _connectivity = connectivity,
        _readOverride = readOverride;

  final Connectivity _connectivity;
  final NetworkDebugOverride Function() _readOverride;

  Future<bool> isOnline() async {
    final o = _readOverride();
    if (o == NetworkDebugOverride.forceOffline) return false;
    if (o == NetworkDebugOverride.forceOnline) return true;

    final r = await _connectivity.checkConnectivity();
    return _hasNetwork(r);
  }

  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      _connectivity.onConnectivityChanged;

  bool _hasNetwork(List<ConnectivityResult> r) {
    // Desktop simulators sometimes report an empty list; treat as "unknown -> online"
    // so the assignment demo doesn't get stuck offline forever.
    if (r.isEmpty) return true;
    return r.any((e) => e != ConnectivityResult.none);
  }
}

final connectivityServiceProvider = Provider<ConnectivityService>((ref) {
  return ConnectivityService(
    connectivity: ref.watch(connectivityClientProvider),
    // Use `read` here: this closure runs outside provider rebuild scope.
    readOverride: () => ref.read(networkDebugOverrideProvider),
  );
});

final connectivityStreamProvider = StreamProvider<List<ConnectivityResult>>((ref) {
  final c = ref.watch(connectivityClientProvider);
  return c.onConnectivityChanged;
});
