import 'dart:convert';
import 'dart:io';

/// Mimics `flutter run --machine`: lifecycle events, then waits for app.stop.
void main() {
  print('Launching lib/main.dart on Fake Phone in debug mode...');
  print(jsonEncode([
    {'event': 'app.start', 'params': {'appId': 'fake-1'}}
  ]));
  print(jsonEncode([
    {
      'event': 'app.debugPort',
      'params': {'appId': 'fake-1', 'wsUri': 'ws://127.0.0.1:59999/abc=/ws'}
    }
  ]));
  print(jsonEncode([
    {'event': 'app.started', 'params': {'appId': 'fake-1'}}
  ]));
  stdin
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen((line) {
    if (line.contains('app.stop')) {
      print(jsonEncode([
        {'id': 1, 'result': true}
      ]));
      exit(0);
    }
  });
}
