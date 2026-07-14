import 'package:millipede_cli/src/run_event_parser.dart';
import 'package:test/test.dart';

void main() {
  test('collects appId, wsUri, started from machine events', () {
    final events = FlutterRunEvents();
    events
      ..feed('Launching lib/main.dart on iPhone 17 Pro in debug mode...')
      ..feed('[{"event":"daemon.connected","params":{"version":"0.6.1"}}]')
      ..feed('[{"event":"app.start","params":{"appId":"abc-123","deviceId":"381568F1"}}]');
    expect(events.ready, isFalse);
    events.feed(
        '[{"event":"app.debugPort","params":{"appId":"abc-123","port":58001,"wsUri":"ws://127.0.0.1:58001/Tok3n=/ws"}}]');
    expect(events.ready, isFalse, reason: 'not started yet');
    events.feed('[{"event":"app.started","params":{"appId":"abc-123"}}]');
    expect(events.appId, 'abc-123');
    expect(events.wsUri, 'ws://127.0.0.1:58001/Tok3n=/ws');
    expect(events.started, isTrue);
    expect(events.ready, isTrue);
  });

  test('ignores garbage, non-array json, and unknown events', () {
    final events = FlutterRunEvents();
    events
      ..feed('')
      ..feed('{not json at all')
      ..feed('{"event":"app.start"}') // object, not array — flutter noise
      ..feed('[{"event":"app.progress","params":{"message":"Compiling..."}}]')
      ..feed('[42]');
    expect(events.ready, isFalse);
    expect(events.appId, isNull);
  });

  test('wrong-typed params fields are ignored, not thrown on', () {
    final events = FlutterRunEvents();
    events.feed('[{"event":"app.start","params":{"appId":42}}]');
    events.feed('[{"event":"app.debugPort","params":{"wsUri":true}}]');
    events.feed('[{"event":"app.started","params":{"appId":99}}]');
    expect(events.appId, isNull);
    expect(events.wsUri, isNull);
    expect(events.started, isTrue);
    expect(events.ready, isFalse);
  });
}
