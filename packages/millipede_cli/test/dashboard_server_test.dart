import 'dart:convert';
import 'dart:io';

import 'package:millipede_cli/src/dashboard/server.dart';
import 'package:test/test.dart';

void _seed(Directory root) {
  final d = Directory('${root.path}/20260719-143207/shots')
    ..createSync(recursive: true);
  final s = d.parent.path;
  File('$s/meta.json').writeAsStringSync(jsonEncode({
    'id': '20260719-143207',
    'app': 'demo_app',
    'device': 'iPhone',
    'startedAt': '2026-07-19T14:32:07Z',
    'verdict': {'status': 'failed', 'summary': '401'},
  }));
  File('$s/events.jsonl').writeAsStringSync(
      '${jsonEncode({'seq': 1, 'tool': 'tap', 'args': {'id': 'm3'}})}\n');
  File('$s/shots/000001.png').writeAsBytesSync([137, 80, 78, 71]);
}

Future<Map<String, Object?>> _getJson(int port, String path) async {
  final client = HttpClient();
  final req = await client.get('127.0.0.1', port, path);
  final resp = await req.close();
  final body = await resp.transform(utf8.decoder).join();
  client.close();
  return jsonDecode(body) as Map<String, Object?>;
}

void main() {
  test('lists sessions and reads one', () async {
    final tmp = Directory.systemTemp.createTempSync('milli_dash');
    addTearDown(() => tmp.deleteSync(recursive: true));
    _seed(tmp);
    final server = await DashboardServer.bind(sessionsDir: tmp, port: 0);
    addTearDown(server.close);

    final client = HttpClient();
    final listResp =
        await (await client.get('127.0.0.1', server.port, '/api/sessions'))
            .close();
    final list = jsonDecode(await listResp.transform(utf8.decoder).join())
        as List;
    expect(list, hasLength(1));
    expect((list.first as Map)['app'], 'demo_app');
    expect((list.first as Map)['steps'], 1);

    final one = await _getJson(server.port, '/api/sessions/20260719-143207');
    expect((one['meta'] as Map)['app'], 'demo_app');
    expect((one['events'] as List).single['tool'], 'tap');
    client.close();
  });

  test('serves a shot and 404s the unknown', () async {
    final tmp = Directory.systemTemp.createTempSync('milli_dash');
    addTearDown(() => tmp.deleteSync(recursive: true));
    _seed(tmp);
    final server = await DashboardServer.bind(sessionsDir: tmp, port: 0);
    addTearDown(server.close);
    final client = HttpClient();

    final shot = await (await client.get('127.0.0.1', server.port,
            '/shots/20260719-143207/000001.png'))
        .close();
    expect(shot.statusCode, 200);
    expect(shot.headers.contentType.toString(), contains('image/png'));

    final missing =
        await (await client.get('127.0.0.1', server.port, '/nope')).close();
    expect(missing.statusCode, 404);

    final traversal = await (await client.get(
            '127.0.0.1', server.port, '/api/sessions/..%2f..%2fetc'))
        .close();
    expect(traversal.statusCode, 404);
    client.close();
  });

  test('serves index and report shells', () async {
    final tmp = Directory.systemTemp.createTempSync('milli_dash');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final server = await DashboardServer.bind(sessionsDir: tmp, port: 0);
    addTearDown(server.close);
    final client = HttpClient();

    final index =
        await (await client.get('127.0.0.1', server.port, '/')).close();
    expect(index.statusCode, 200);
    expect(await index.transform(utf8.decoder).join(), contains('recorded sessions'));

    final report =
        await (await client.get('127.0.0.1', server.port, '/s/abc')).close();
    expect(report.statusCode, 200);
    expect(await report.transform(utf8.decoder).join(), contains('class="steps"'));
    client.close();
  });

  test('dashboardUrl builds a loopback url', () {
    expect(dashboardUrl(4700), 'http://localhost:4700/');
  });
}
