import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

/// One-shot network-interface hint (P2).
///
/// Connectivity is a hint, never proof that Firebase is reachable: the
/// attendance flow always classifies real Firebase results afterwards
/// (narrow network-failure vs permission/config errors). Fails OPEN
/// (true) when the platform channel is unavailable (e.g. desktop unit
/// tests): assuming an interface exists only leads into the normal
/// online attempt, whose own error classification stays authoritative.
abstract class ConnectivityProbe {
  Future<bool> hasUsableInterface();
}

/// Production probe: any non-`none` interface counts as usable.
class ConnectivityPlusProbe implements ConnectivityProbe {
  final Connectivity connectivity;
  final Duration timeout;

  ConnectivityPlusProbe({
    Connectivity? connectivity,
    this.timeout = const Duration(seconds: 3),
  }) : connectivity = connectivity ?? Connectivity();

  @override
  Future<bool> hasUsableInterface() async {
    try {
      final results = await connectivity
          .checkConnectivity()
          .timeout(timeout);
      return results.any((r) => r != ConnectivityResult.none);
    } catch (_) {
      return true;
    }
  }
}
