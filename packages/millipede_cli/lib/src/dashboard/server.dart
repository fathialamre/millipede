import 'dart:convert';
import 'dart:io';

import 'assets.dart';

class DashboardServer {
  DashboardServer._(this._http, this.sessionsDir) {
    _http.listen(_handle);
  }

  final HttpServer _http;
  final Directory sessionsDir;

  int get port => _http.port;
  Future<void> close() => _http.close(force: true);

  static Future<DashboardServer> bind({
    required Directory sessionsDir,
    int port = 4700,
    String host = '127.0.0.1',
  }) async {
    final http = await HttpServer.bind(host, port);
    return DashboardServer._(http, sessionsDir);
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      final path = req.uri.path;
      if (path == '/') return _html(req, indexHtml);
      if (path.startsWith('/s/')) return _html(req, reportHtml);
      if (path == '/api/sessions') return _json(req, _listSessions());
      if (path.startsWith('/api/sessions/')) {
        final id = _safeId(path.substring('/api/sessions/'.length));
        final data = id == null ? null : _readSession(id);
        return data == null ? _notFound(req) : _json(req, data);
      }
      if (path.startsWith('/shots/')) return _serveShot(req, path);
      return _notFound(req);
    } catch (_) {
      req.response.statusCode = HttpStatus.internalServerError;
      await req.response.close();
    }
  }

  List<Map<String, Object?>> _listSessions() {
    if (!sessionsDir.existsSync()) return [];
    final out = <Map<String, Object?>>[];
    for (final entry in sessionsDir.listSync().whereType<Directory>()) {
      try {
        final meta = _meta(entry.path);
        if (meta == null) continue;
        out.add({
          'id': meta['id'] ?? entry.path.split(Platform.pathSeparator).last,
          'app': meta['app'],
          'device': meta['device'],
          'startedAt': meta['startedAt'],
          'verdict': meta['verdict'],
          'steps': _countEvents(entry.path),
        });
      } catch (_) {
        // Skip malformed session directories rather than failing the list.
      }
    }
    out.sort((a, b) =>
        (b['startedAt'] ?? '').toString().compareTo((a['startedAt'] ?? '').toString()));
    return out;
  }

  Map<String, Object?>? _readSession(String id) {
    final meta = _meta('${sessionsDir.path}/$id');
    if (meta == null) return null;
    final events = <Object?>[];
    final f = File('${sessionsDir.path}/$id/events.jsonl');
    if (f.existsSync()) {
      for (final line in f.readAsLinesSync()) {
        if (line.trim().isEmpty) continue;
        try {
          events.add(jsonDecode(line));
        } catch (_) {
          // Skip a corrupt line, keep the rest.
        }
      }
    }
    return {'meta': meta, 'events': events};
  }

  Map<String, Object?>? _meta(String dir) {
    final f = File('$dir/meta.json');
    if (!f.existsSync()) return null;
    return (jsonDecode(f.readAsStringSync()) as Map).cast<String, Object?>();
  }

  int _countEvents(String dir) {
    final f = File('$dir/events.jsonl');
    if (!f.existsSync()) return 0;
    return f.readAsLinesSync().where((l) => l.trim().isNotEmpty).length;
  }

  Future<void> _serveShot(HttpRequest req, String path) async {
    final parts = path.split('/'); // ['', 'shots', '<id>', '<file>']
    if (parts.length != 4) return _notFound(req);
    final id = _safeId(parts[2]);
    final file = _safeName(parts[3]);
    if (id == null || file == null) return _notFound(req);
    final f = File('${sessionsDir.path}/$id/shots/$file');
    if (!f.existsSync()) return _notFound(req);
    req.response.headers.contentType = ContentType('image', 'png');
    await req.response.addStream(f.openRead());
    await req.response.close();
  }

  Future<void> _html(HttpRequest req, String body) async {
    req.response.headers.contentType = ContentType.html;
    req.response.write(body);
    await req.response.close();
  }

  Future<void> _json(HttpRequest req, Object? data) async {
    req.response.headers.contentType = ContentType('application', 'json');
    req.response.write(jsonEncode(data));
    await req.response.close();
  }

  Future<void> _notFound(HttpRequest req) async {
    req.response.statusCode = HttpStatus.notFound;
    await req.response.close();
  }

  /// Session ids are `[A-Za-z0-9-]+` only — rejects path traversal.
  String? _safeId(String raw) {
    final id = Uri.decodeComponent(raw);
    return RegExp(r'^[A-Za-z0-9-]+$').hasMatch(id) ? id : null;
  }

  String? _safeName(String raw) {
    final name = Uri.decodeComponent(raw);
    return RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(name) && !name.contains('..')
        ? name
        : null;
  }
}

String dashboardUrl(int port) => 'http://localhost:$port/';

String _dashFlag(List<String> argv, String name, String fallback) {
  final i = argv.indexOf(name);
  return i >= 0 && i + 1 < argv.length ? argv[i + 1] : fallback;
}

Future<int> runDashboard(List<String> argv) async {
  final projectPath = _dashFlag(argv, '--project', Directory.current.path);
  final port = int.tryParse(_dashFlag(argv, '--port', '4700')) ?? 4700;
  final noOpen = argv.contains('--no-open');
  final sessionsDir = Directory('$projectPath/.millipede/sessions');

  final DashboardServer server;
  try {
    server = await DashboardServer.bind(sessionsDir: sessionsDir, port: port);
  } on SocketException catch (e) {
    stderr.writeln('millipede dashboard: cannot bind port $port — ${e.message}');
    return 1;
  }

  final url = dashboardUrl(server.port);
  stdout.writeln('millipede dashboard → $url  (Ctrl-C to stop)');
  if (!noOpen) _openBrowser(url);
  // Serve until the process is interrupted.
  await ProcessSignal.sigint.watch().first;
  await server.close();
  return 0;
}

void _openBrowser(String url) {
  try {
    if (Platform.isMacOS) {
      Process.run('open', [url]);
    } else if (Platform.isLinux) {
      Process.run('xdg-open', [url]);
    }
  } catch (_) {
    // Best-effort: the URL is already printed to stdout.
  }
}
