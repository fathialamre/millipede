import 'dart:convert';

/// Accumulates state from `flutter run --machine` stdout lines.
class FlutterRunEvents {
  String? appId;
  String? wsUri;
  bool started = false;

  bool get ready => wsUri != null && started;

  void feed(String line) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('[')) return;
    Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      return;
    }
    if (decoded is! List) return;
    for (final entry in decoded) {
      if (entry is! Map) continue;
      final event = entry['event'];
      final params = entry['params'];
      if (event is! String || params is! Map) continue;
      switch (event) {
        case 'app.start':
          final id = params['appId'];
          if (id is String) appId = id;
        case 'app.debugPort':
          final uri = params['wsUri'];
          if (uri is String) wsUri = uri;
        case 'app.started':
          started = true;
      }
    }
  }
}
