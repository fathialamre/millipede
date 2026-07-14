import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:millipede_probe/src/log_collector.dart';

void main() {
  test('add + tail returns oldest→newest with fields', () {
    final c = LogCollector(10);
    c.add('info', 'first');
    c.add('error', 'second');
    final t = c.tail(10);
    expect(t.length, 2);
    expect(t[0]['message'], 'first');
    expect(t[1]['level'], 'error');
    expect(t[1]['ts'], isA<String>());
  });

  test('capacity drops oldest', () {
    final c = LogCollector(3);
    for (var i = 0; i < 5; i++) {
      c.add('info', 'msg$i');
    }
    final t = c.tail(10);
    expect(t.length, 3);
    expect(t.first['message'], 'msg2');
    expect(t.last['message'], 'msg4');
  });

  test('tail(limit) returns only the newest limit entries', () {
    final c = LogCollector(10);
    for (var i = 0; i < 5; i++) {
      c.add('info', 'msg$i');
    }
    final t = c.tail(2);
    expect(t.map((e) => e['message']), ['msg3', 'msg4']);
  });

  test('install captures debugPrint and FlutterError', () {
    final c = LogCollector(10);
    final prevPrint = debugPrint;
    final prevOnError = FlutterError.onError;
    c.install();
    debugPrint('hello from app');
    FlutterError.onError!(FlutterErrorDetails(exception: StateError('boom')));
    debugPrint = prevPrint;
    FlutterError.onError = prevOnError;
    final messages = c.tail(10).map((e) => e['message']).toList();
    expect(messages, contains('hello from app'));
    expect(messages.any((m) => (m! as String).contains('boom')), isTrue);
    final levels = c.tail(10).map((e) => e['level']).toList();
    expect(levels, contains('error'));
  });

  test('MilliLog routes to LogCollector.instance', () {
    MilliLog.warn('careful');
    expect(
      LogCollector.instance.tail(500).any(
          (e) => e['message'] == 'careful' && e['level'] == 'warn'),
      isTrue,
    );
  });
}
