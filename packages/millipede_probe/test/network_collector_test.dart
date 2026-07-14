import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:millipede_probe/src/network_collector.dart';

void main() {
  late HttpServer server;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) {
      req.response.statusCode = req.uri.path == '/ok' ? 200 : 404;
      req.response.write('done');
      req.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    HttpOverrides.global = null;
  });

  test('records method, url, status, duration for a real request', () async {
    final c = NetworkCollector(10);
    HttpOverrides.global = MilliHttpOverrides(collector: c);
    final client = HttpClient();
    final req = await client
        .getUrl(Uri.parse('http://127.0.0.1:${server.port}/ok'));
    final res = await req.close();
    await res.drain<void>();
    client.close();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final t = c.tail(10);
    expect(t.length, 1);
    expect(t[0]['method'], 'GET');
    expect(t[0]['url'], 'http://127.0.0.1:${server.port}/ok');
    expect(t[0]['status'], 200);
    expect(t[0]['durationMs'], isA<int>());
  });

  test('records non-2xx statuses', () async {
    final c = NetworkCollector(10);
    HttpOverrides.global = MilliHttpOverrides(collector: c);
    final client = HttpClient();
    final req = await client
        .getUrl(Uri.parse('http://127.0.0.1:${server.port}/missing'));
    final res = await req.close();
    await res.drain<void>();
    client.close();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(c.tail(10).single['status'], 404);
  });

  test('records connection failures as status -1 with error', () async {
    final c = NetworkCollector(10);
    HttpOverrides.global = MilliHttpOverrides(collector: c);
    final client = HttpClient();
    final deadPort = server.port; // grab a port then free it
    await server.close(force: true);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0); // keep tearDown happy
    try {
      final req = await client
          .getUrl(Uri.parse('http://127.0.0.1:$deadPort/ok'));
      final res = await req.close();
      await res.drain<void>();
    } catch (_) {
      // expected — connection refused
    }
    client.close();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final t = c.tail(10);
    expect(t.length, 1);
    expect(t[0]['status'], -1);
    expect(t[0]['error'], isNotNull);
  });

  test('capacity drops oldest', () {
    final c = NetworkCollector(2);
    for (var i = 0; i < 3; i++) {
      c.record(method: 'GET', url: 'u$i', status: 200, durationMs: 1);
    }
    expect(c.tail(10).map((e) => e['url']), ['u1', 'u2']);
  });
}
