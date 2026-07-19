import 'dart:convert';
import 'dart:io';

import 'mcp_server.dart';

/// Records an MCP session to `<sessionsRoot>/<id>/` as meta.json + events.jsonl
/// (+ shots/). All methods are no-ops when [enabled] is false.
class SessionRecorder {
  SessionRecorder({
    required this.sessionsRoot,
    required this.appName,
    required this.appPath,
    required this.deviceLabel,
    this.enabled = true,
    Future<String?> Function()? capturePng,
    Future<String?> Function()? gitCommit,
    DateTime Function()? clock,
  })  : _capturePng = capturePng ?? (() async => null),
        _gitCommit = gitCommit,
        _clock = clock ?? DateTime.now;

  final String sessionsRoot;
  final String appName;
  final String appPath;
  final String deviceLabel;
  final bool enabled;
  final Future<String?> Function() _capturePng;
  final Future<String?> Function()? _gitCommit;
  final DateTime Function() _clock;

  String? _dir;
  IOSink? _events;
  int _seq = 0;
  Map<String, Object?> _meta = {};

  bool get isRecording => _dir != null;
  String? get sessionDir => _dir;
  int get lastSeq => _seq;

  Future<void> start() async {
    if (!enabled) return;
    final started = _clock();
    final id = _uniqueId(_stamp(started));
    final dir = '$sessionsRoot/$id';
    Directory('$dir/shots').createSync(recursive: true);
    _dir = dir;
    _meta = {
      'id': id,
      'schemaVersion': 1,
      'app': appName,
      'appPath': appPath,
      'device': deviceLabel,
      'startedAt': started.toUtc().toIso8601String(),
      'endedAt': null,
      'gitCommit': await _resolveCommit(),
      'verdict': null,
    };
    _writeMeta();
    _events = File('$dir/events.jsonl').openWrite(mode: FileMode.writeOnlyAppend);
  }

  Future<void> record({
    required String tool,
    required Map<String, Object?> args,
    required bool ok,
    required int elapsedMs,
    Object? payload,
    String? shot,
    String? error,
  }) async {
    final sink = _events;
    if (sink == null) return;
    _seq++;
    sink.writeln(jsonEncode({
      'seq': _seq,
      'ts': _clock().toUtc().toIso8601String(),
      'tool': tool,
      'args': args,
      'ok': ok,
      'elapsedMs': elapsedMs,
      'result': payload,
      'shot': shot,
      'error': error,
    }));
    await sink.flush();
  }

  Future<String?> captureShot(int seq) async {
    if (_dir == null) return null;
    try {
      final b64 = await _capturePng();
      if (b64 == null) return null;
      final name = 'shots/${seq.toString().padLeft(6, '0')}.png';
      File('$_dir/$name').writeAsBytesSync(base64Decode(b64));
      return name;
    } catch (_) {
      return null;
    }
  }

  Future<void> recordVerdict(String status, String summary) async {
    if (_dir == null) return;
    _meta['verdict'] = {
      'status': status,
      'summary': summary,
      'at': _clock().toUtc().toIso8601String(),
    };
    _writeMeta();
  }

  Future<void> finish() async {
    if (_dir == null) return;
    _meta['endedAt'] = _clock().toUtc().toIso8601String();
    _writeMeta();
    await _events?.flush();
    await _events?.close();
    _events = null;
    _dir = null;
  }

  // --- wrap() ---

  static const _gestures = {
    'tap', 'type', 'scroll', 'long_press', 'double_tap', 'swipe', 'drag', 'pinch'
  };

  List<McpTool> wrap(List<McpTool> tools) {
    final out = <McpTool>[];
    for (final t in tools) {
      out.add(McpTool(
        name: t.name,
        description: t.description,
        inputSchema: t.inputSchema,
        handler: (args) async {
          final startMs = _clock().millisecondsSinceEpoch;
          final result = await t.handler(args);
          final ok = !result.isError;
          if (t.name == 'boot' && ok) await start();
          if (isRecording) {
            final elapsed = _clock().millisecondsSinceEpoch - startMs;
            String? shot;
            if (ok && _gestures.contains(t.name)) {
              shot = await captureShot(_seq + 1);
            }
            await record(
              tool: t.name,
              args: args,
              ok: ok,
              elapsedMs: elapsed,
              payload: result.payload,
              shot: shot,
              error: ok ? null : _errorText(result),
            );
          }
          if (t.name == 'stop') await finish();
          return result;
        },
      ));
    }
    out.add(_noteResultTool());
    return out;
  }

  McpTool _noteResultTool() => McpTool(
        name: 'note_result',
        description:
            'Record the final verdict for this test session and a one-line '
            'summary, so it appears in the millipede dashboard report. '
            'Call once at the end of a scenario. '
            'status: passed | failed | inconclusive.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'status': {
              'type': 'string',
              'enum': ['passed', 'failed', 'inconclusive'],
            },
            'summary': {'type': 'string'},
          },
          'required': ['status', 'summary'],
        },
        handler: (args) async {
          if (isRecording) {
            await recordVerdict(
                (args['status'] ?? 'inconclusive').toString(),
                (args['summary'] ?? '').toString());
          }
          return McpToolResult.json({'recorded': isRecording});
        },
      );

  String _errorText(McpToolResult r) {
    final c = r.content.isNotEmpty ? r.content.first : const {};
    return (c['text'] ?? 'error').toString();
  }

  // --- internals ---

  void _writeMeta() {
    final dir = _dir;
    if (dir == null) return;
    final tmp = File('$dir/meta.json.tmp');
    tmp.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(_meta));
    tmp.renameSync('$dir/meta.json');
  }

  Future<String?> _resolveCommit() async {
    if (_gitCommit != null) return _gitCommit();
    try {
      final r = await Process.run('git', ['rev-parse', '--short', 'HEAD'],
          workingDirectory: appPath);
      if (r.exitCode == 0) return (r.stdout as String).trim();
    } catch (_) {}
    return null;
  }

  String _uniqueId(String base) {
    if (!Directory('$sessionsRoot/$base').existsSync()) return base;
    for (var n = 2;; n++) {
      if (!Directory('$sessionsRoot/$base-$n').existsSync()) return '$base-$n';
    }
  }

  String _stamp(DateTime t) {
    String p(int v, [int w = 2]) => v.toString().padLeft(w, '0');
    return '${p(t.year, 4)}${p(t.month)}${p(t.day)}-${p(t.hour)}${p(t.minute)}${p(t.second)}';
  }
}
