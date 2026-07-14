import 'package:flutter/widgets.dart';

/// Tracks the current top route and lets callers await navigation settling.
class RouteTracker {
  static final RouteTracker instance = RouteTracker();

  String _current = '<unknown>';
  DateTime _lastChangeAt = DateTime.now();

  String get current => _current;

  void onRouteChanged(String name) {
    _current = name;
    _lastChangeAt = DateTime.now();
  }

  Future<Map<String, Object?>> waitForRoute({
    int timeoutMs = 10000,
    int quietMs = 300,
    String? fromRoute,
  }) async {
    // If fromRoute is provided (the caller's pre-action route), use it as the
    // baseline so we detect navigations that happened before this call was
    // processed (common with fast in-process HTTP servers).
    final startRoute = fromRoute ?? _current;
    final stopwatch = Stopwatch()..start();
    while (stopwatch.elapsedMilliseconds < timeoutMs) {
      final changed = _current != startRoute;
      final quietFor =
          DateTime.now().difference(_lastChangeAt).inMilliseconds;
      if (changed && quietFor >= quietMs) {
        return {'route': _current, 'changed': true};
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return {'route': _current, 'changed': _current != startRoute};
  }
}

/// Register in MaterialApp.navigatorObservers (via MilliProbe.routeObserver).
class MilliRouteObserver extends NavigatorObserver {
  MilliRouteObserver(this.tracker);

  final RouteTracker tracker;

  String _name(Route<dynamic>? route) =>
      route?.settings.name ?? '<${route?.runtimeType ?? 'none'}>';

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      tracker.onRouteChanged(_name(route));

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      tracker.onRouteChanged(_name(previousRoute));

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      tracker.onRouteChanged(_name(newRoute));

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      tracker.onRouteChanged(_name(previousRoute));
}
