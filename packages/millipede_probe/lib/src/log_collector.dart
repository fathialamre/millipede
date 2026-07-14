import 'dart:collection';

import 'package:flutter/foundation.dart';

/// Ring buffer of app log lines, fed by debugPrint, FlutterError, and MilliLog.
class LogCollector {
  LogCollector(this.capacity) : assert(capacity > 0, 'capacity must be > 0');

  static final LogCollector instance = LogCollector(500);

  final int capacity;
  final ListQueue<Map<String, Object?>> _entries = ListQueue();
  bool _installed = false;

  void install() {
    if (_installed) return;
    _installed = true;
    final prevPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) add('info', message);
      prevPrint(message, wrapWidth: wrapWidth);
    };
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      add('error', details.exceptionAsString());
      prevOnError?.call(details);
    };
  }

  void add(String level, String message) {
    if (_entries.length >= capacity) _entries.removeFirst();
    _entries.addLast({
      'ts': DateTime.now().toUtc().toIso8601String(),
      'level': level,
      'message': message,
    });
  }

  List<Map<String, Object?>> tail(int limit) {
    final list = _entries.toList();
    return list.length <= limit ? list : list.sublist(list.length - limit);
  }
}

/// Explicit log API for apps under test.
abstract final class MilliLog {
  static void info(String message) => LogCollector.instance.add('info', message);
  static void warn(String message) => LogCollector.instance.add('warn', message);
  static void error(String message) => LogCollector.instance.add('error', message);
}
