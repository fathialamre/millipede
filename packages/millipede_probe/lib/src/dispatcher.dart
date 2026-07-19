import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/scheduler.dart';

import 'element_registry.dart';
import 'gesture_driver.dart';
import 'log_collector.dart';
import 'network_collector.dart';
import 'route_tracker.dart';
import 'screenshot.dart';
import 'tree_reader.dart';

const String probeVersion = '0.4.0';

typedef _Handler = Future<Map<String, Object?>> Function(
    Map<String, String> params);

/// Routes ext.millipede.* calls to the probe units and shapes all errors
/// into one in-band JSON form: {error: {code, message}}.
class MilliDispatcher {
  MilliDispatcher({
    ElementRegistry? registry,
    TreeReader? reader,
    GestureDriver? driver,
    LogCollector? logs,
    NetworkCollector? network,
    RouteTracker? routes,
    ScreenshotCapture? screenshots,
  })  : _registry = registry ?? ElementRegistry.instance,
        _logs = logs ?? LogCollector.instance,
        _network = network ?? NetworkCollector.instance,
        _routes = routes ?? RouteTracker.instance,
        _screenshots = screenshots ?? ScreenshotCapture() {
    _reader = reader ?? TreeReader(_registry);
    _driver = driver ?? GestureDriver(_registry);
  }

  final ElementRegistry _registry;
  late final TreeReader _reader;
  late final GestureDriver _driver;
  final LogCollector _logs;
  final NetworkCollector _network;
  final RouteTracker _routes;
  final ScreenshotCapture _screenshots;

  Map<String, _Handler> get _handlers => {
        'ping': (_) async => {'ok': true, 'version': probeVersion},
        'snapshot': (_) async {
          await _outsideFrame();
          final snap = _reader.snapshot();
          snap['route'] = _routes.current;
          return snap;
        },
        'tap': (p) async {
          await _outsideFrame();
          return _driver.tap(_required(p, 'id'));
        },
        'type': (p) async {
          await _outsideFrame();
          return _driver.type(_required(p, 'id'), p['text'] ?? '');
        },
        'scroll': (p) async {
          await _outsideFrame();
          return _driver.scroll(
              _required(p, 'id'), double.parse(p['dy'] ?? '300'));
        },
        'longPress': (p) async {
          await _outsideFrame();
          return _driver.longPress(_required(p, 'id'),
              holdMs: int.parse(p['holdMs'] ?? '600'));
        },
        'doubleTap': (p) async {
          await _outsideFrame();
          return _driver.doubleTap(_required(p, 'id'));
        },
        'swipe': (p) async {
          await _outsideFrame();
          return _driver.swipe(_required(p, 'id'), _required(p, 'direction'),
              distance: double.parse(p['distance'] ?? '200'));
        },
        'drag': (p) async {
          await _outsideFrame();
          return _driver.drag(_required(p, 'id'), _required(p, 'toId'),
              holdMs: int.parse(p['holdMs'] ?? '0'));
        },
        'pinch': (p) async {
          await _outsideFrame();
          return _driver.pinch(
              _required(p, 'id'), double.parse(_required(p, 'scale')));
        },
        'route': (_) async => {'route': _routes.current},
        'waitForRoute': (p) => _routes.waitForRoute(
              timeoutMs: int.parse(p['timeoutMs'] ?? '10000'),
              quietMs: int.parse(p['quietMs'] ?? '300'),
              fromRoute: p['fromRoute'],
            ),
        'logs': (p) async =>
            {'logs': _logs.tail(int.parse(p['limit'] ?? '50'))},
        'network': (p) async =>
            {'requests': _network.tail(int.parse(p['limit'] ?? '30'))},
        'screenshot': (_) async =>
            {'png': await _screenshots.capturePngBase64()},
      };

  Future<Map<String, Object?>> handle(
      String method, Map<String, String> params) async {
    final handler = _handlers[method];
    if (handler == null) {
      return _error('unknown_method', 'No such probe method: $method');
    }
    try {
      return await handler(params);
    } on MilliStaleElementException catch (e) {
      return _error('stale_element', e.toString());
    } on MilliActionException catch (e) {
      return _error(e.code, e.message);
    } catch (e) {
      return _error('probe_error', e.toString());
    }
  }

  /// Never touch the tree mid-frame: wait for the frame to finish first.
  Future<void> _outsideFrame() async {
    if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.idle) {
      await SchedulerBinding.instance.endOfFrame;
    }
  }

  String _required(Map<String, String> params, String key) {
    final value = params[key];
    if (value == null || value.isEmpty) {
      throw MilliActionException(
          'missing_param', 'Required param "$key" was not provided.');
    }
    return value;
  }

  Map<String, Object?> _error(String code, String message) =>
      {'error': <String, Object?>{'code': code, 'message': message}};

  void registerExtensions() {
    for (final name in _handlers.keys) {
      developer.registerExtension('ext.millipede.$name',
          (String method, Map<String, String> params) async {
        final result =
            await handle(method.substring('ext.millipede.'.length), params);
        return developer.ServiceExtensionResponse.result(jsonEncode(result));
      });
    }
  }
}
