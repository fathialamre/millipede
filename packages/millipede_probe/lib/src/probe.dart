import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'dispatcher.dart';
import 'log_collector.dart';
import 'network_collector.dart';
import 'route_tracker.dart';

/// Entry point: call [install] before runApp(), and add [routeObserver]
/// to MaterialApp.navigatorObservers.
abstract final class MilliProbe {
  static bool _installed = false;

  static final MilliRouteObserver routeObserver =
      MilliRouteObserver(RouteTracker.instance);

  static void install() {
    if (kReleaseMode || _installed) return;
    _installed = true;
    WidgetsFlutterBinding.ensureInitialized();
    LogCollector.instance.install();
    NetworkCollector.instance.install();
    MilliDispatcher().registerExtensions();
  }
}
