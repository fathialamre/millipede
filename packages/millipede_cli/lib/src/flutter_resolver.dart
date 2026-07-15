import 'dart:io';

import 'package:millipede_cli/src/flutter_bin.dart';

/// Result of auto-detecting the Flutter binary path.
class FlutterResolution {
  const FlutterResolution({required this.path, required this.detected});

  /// Resolved binary path, or null if none was found.
  final String? path;

  /// Convenience: true iff [path] is non-null.
  final bool detected;
}

/// Resolves the Flutter binary using a priority-ordered candidate list.
///
/// Resolution priority:
/// 1. [explicit] — used immediately if non-null, non-empty, and [exists] returns true.
/// 2. `which flutter` on PATH (via [whichFlutter]).
/// 3. `$HOME/development/flutter/bin/flutter`
/// 4. `$HOME/flutter/bin/flutter`
/// 5. `/opt/homebrew/bin/flutter`
/// 6. `/usr/local/bin/flutter`
///
/// Inject [env], [exists], and [whichFlutter] for testability; all three
/// default to production I/O when omitted.
FlutterResolution resolveFlutterBinAuto({
  String? explicit,
  Map<String, String>? env,
  bool Function(String)? exists,
  String? Function()? whichFlutter,
}) {
  final effectiveEnv = env ?? Platform.environment;
  final effectiveExists = exists ?? (String p) => File(p).existsSync();
  final effectiveWhich = whichFlutter ?? _defaultWhich;

  final home = effectiveEnv['HOME'];
  final whichResult = effectiveWhich();
  final candidates = <String>[
    ?whichResult,
    if (home != null) '$home/development/flutter/bin/flutter',
    if (home != null) '$home/flutter/bin/flutter',
    '/opt/homebrew/bin/flutter',
    '/usr/local/bin/flutter',
  ];

  final resolved = FlutterBin.resolve(
    explicit: explicit,
    candidates: candidates,
    exists: effectiveExists,
  );

  return FlutterResolution(path: resolved, detected: resolved != null);
}

String? _defaultWhich() {
  try {
    final result = Process.runSync('which', ['flutter']);
    if (result.exitCode == 0) {
      final path = (result.stdout as String).trim();
      if (path.isNotEmpty) return path;
    }
  } catch (_) {
    // `which` may not exist on some systems.
  }
  return null;
}
