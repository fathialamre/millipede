import 'dart:async';
import 'dart:convert';
import 'dart:io';

const String simUdid = '381568F1-2A0E-4EF4-A14D-968A28004B85';

late Process cli;
int _nextId = 0;
final Map<int, Completer<Map<String, Object?>>> _pending = {};

Future<Map<String, Object?>> rpc(String method,
    [Map<String, Object?> params = const {}]) {
  final id = ++_nextId;
  final completer = Completer<Map<String, Object?>>();
  _pending[id] = completer;
  cli.stdin.writeln(jsonEncode(
      {'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params}));
  return completer.future.timeout(const Duration(minutes: 4));
}

/// tools/call wrapper: unwraps text content back to a JSON map.
Future<Map<String, Object?>> call(String tool,
    [Map<String, Object?> args = const {}]) async {
  final res = await rpc('tools/call', {'name': tool, 'arguments': args});
  final error = res['error'];
  if (error != null) throw StateError('$tool rpc error: $error');
  final result = (res['result']! as Map).cast<String, Object?>();
  final content =
      ((result['content']! as List).first as Map).cast<String, Object?>();
  if (result['isError'] == true) {
    throw StateError('$tool failed: ${content['text']}');
  }
  if (content['type'] == 'text') {
    return (jsonDecode(content['text']! as String) as Map)
        .cast<String, Object?>();
  }
  return content; // image content
}

List<Map<String, Object?>> elementsOf(Map<String, Object?> snap) =>
    (snap['elements']! as List).cast<Map<String, Object?>>();

String idWhere(Map<String, Object?> snap, String what,
    bool Function(Map<String, Object?>) predicate) {
  final match = elementsOf(snap).where(predicate).toList();
  if (match.isEmpty) {
    throw StateError('no element found for: $what — snapshot: $snap');
  }
  return match.first['id']! as String;
}

int _passed = 0;
void check(bool condition, String what) {
  if (!condition) throw StateError('CHECK FAILED: $what');
  _passed++;
  stdout.writeln('  ok: $what');
}

Future<void> main() async {
  // 1. Simulator up.
  stdout.writeln('booting simulator...');
  await Process.run('xcrun', ['simctl', 'bootstatus', simUdid, '-b']);

  // 2. CLI up (from repo root).
  final flutterBin = Platform.environment['FLUTTER_BIN'] ??
      '/Users/alamre/development/flutter/bin/flutter';
  cli = await Process.start('dart', [
    'run',
    'packages/millipede_cli/bin/millipede_cli.dart',
    '--project', 'examples/demo_app',
    '--flutter-bin', flutterBin,
    '--device', simUdid,
  ]);
  cli.stderr.transform(utf8.decoder).listen(stderr.write);
  cli.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen((line) {
    final message = (jsonDecode(line) as Map).cast<String, Object?>();
    final id = message['id'];
    if (id is int) _pending.remove(id)?.complete(message);
  });

  try {
    // 3. MCP handshake.
    final init = await rpc('initialize', {
      'protocolVersion': '2025-06-18',
      'capabilities': <String, Object?>{},
      'clientInfo': {'name': 'e2e', 'version': '0'},
    });
    check(init['result'] != null, 'initialize');
    cli.stdin.writeln(jsonEncode(
        {'jsonrpc': '2.0', 'method': 'notifications/initialized'}));

    // 4. Boot app + probe handshake.
    stdout.writeln('booting demo app (first build can take minutes)...');
    final boot = await call('boot');
    check(boot['booted'] == true, 'boot + probe ping');

    // 5. Perceive login screen.
    var snap = await call('snapshot');
    check(snap['route'] == '/', 'starts on /');
    check(elementsOf(snap).length < 30, 'denoised snapshot is compact');
    String email() => idWhere(snap, 'email field',
        (e) => e['type'] == 'textField' && e['label'] == 'Email');
    String password() => idWhere(snap, 'password field',
        (e) => e['type'] == 'textField' && e['label'] == 'Password');
    String login() => idWhere(snap, 'login button',
        (e) => e['type'] == 'button' && e['label'] == 'Login');

    // 6. Wrong password → 401 + warn log, no navigation.
    await call('type', {'id': email(), 'text': 'user@demo.com'});
    await call('type', {'id': password(), 'text': 'wrongpass'});
    await call('tap', {'id': login()});
    final noNav =
        await call('wait_for_route', {'timeout_ms': 3000});
    check(noNav['changed'] == false, 'wrong password does not navigate');
    var network = await call('get_network');
    var requests =
        (network['requests']! as List).cast<Map<String, Object?>>();
    check(
        requests.any((r) =>
            (r['url']! as String).endsWith('/auth') && r['status'] == 401),
        'POST /auth recorded with 401');
    final logs = await call('get_logs');
    check(
        (logs['logs']! as List).any((l) =>
            ((l! as Map)['message']! as String).contains('rejected')),
        'MilliLog.warn captured');

    // 7. Correct password → /home.
    snap = await call('snapshot'); // fresh ids after UI changed
    final routeBeforeTap = snap['route'] as String; // capture pre-tap route
    await call('type', {'id': password(), 'text': 'secret123'});
    await call('tap', {'id': login()});
    // Pass from_route so the probe detects navigations that settle before
    // this call arrives (fast in-process HTTP server completes in <1ms).
    final nav = await call('wait_for_route', {'from_route': routeBeforeTap});
    check(nav['route'] == '/home' && nav['changed'] == true,
        'navigated to /home');

    // 8. Verify auth 200 + invoices fetched + list visible.
    network = await call('get_network');
    requests =
        (network['requests']! as List).cast<Map<String, Object?>>();
    check(
        requests.any((r) =>
            (r['url']! as String).endsWith('/auth') && r['status'] == 200),
        'POST /auth recorded with 200');
    check(
        requests.any((r) =>
            (r['url']! as String).endsWith('/invoices') &&
            r['status'] == 200),
        'GET /invoices recorded with 200');
    snap = await call('snapshot');
    check(
        elementsOf(snap)
            .any((e) => (e['text'] ?? e['label']) == 'Invoice #1'),
        'invoice list rendered');

    // 9. Scroll the list (drag path works on-device).
    final listId = idWhere(
        snap, 'invoices list', (e) => e['scrollable'] == true);
    final scrolled = await call('scroll', {'id': listId, 'dy': 300});
    check(scrolled['scrolled'] == listId, 'scroll executed');

    // 10. Switch to Settings tab, verify content.
    snap = await call('snapshot');
    final settingsTab = idWhere(snap, 'settings tab',
        (e) =>
            e['tappable'] == true &&
            (e['label'] as String? ?? '').contains('Settings'));
    await call('tap', {'id': settingsTab});
    snap = await call('snapshot');
    check(elementsOf(snap).any((e) => e['type'] == 'switch'),
        'settings switch visible');
    check(
        elementsOf(snap).any((e) => e['text'] == 'Version 1.0.0'),
        'settings text visible');

    // 11. Screenshot sanity.
    final shot = await call('screenshot');
    check(
        shot['type'] == 'image' &&
            (shot['data']! as String).length > 1000,
        'screenshot returns a real PNG');

    // 12. Shut down.
    final stopped = await call('stop');
    check(stopped['stopped'] == true, 'clean stop');

    stdout.writeln('\nE2E PASS — $_passed checks green.');
    cli.kill();
    exit(0);
  } catch (e) {
    stderr.writeln('\nE2E FAIL: $e');
    cli.kill();
    exit(1);
  }
}
