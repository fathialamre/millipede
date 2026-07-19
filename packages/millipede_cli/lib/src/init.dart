import 'dart:io';

import 'package:yaml_edit/yaml_edit.dart';

import 'flutter_resolver.dart';
import 'version.dart';

// ---------------------------------------------------------------------------
// Public types
// ---------------------------------------------------------------------------

enum PatchStatus { patched, alreadyPresent, couldNotPatch }

class PatchResult {
  const PatchResult({
    required this.status,
    required this.content,
    this.note = '',
  });

  final PatchStatus status;
  final String content;
  final String note;
}

// ---------------------------------------------------------------------------
// patchPubspec
// ---------------------------------------------------------------------------

/// Adds `dev_dependencies.millipede_probe` using yaml_edit.
///
/// If [path] is provided → a path dependency (local dev).
/// Otherwise a hosted version dependency using [versionConstraint].
/// Idempotent: if millipede_probe already under dev_dependencies →
/// [PatchStatus.alreadyPresent] (unchanged content).
/// Creates dev_dependencies section if absent.
PatchResult patchPubspec(
  String pubspecContent, {
  String? path,
  String? versionConstraint,
}) {
  assert(
    (path != null) != (versionConstraint != null),
    'Exactly one of path or versionConstraint must be provided',
  );
  // Production fallback (asserts are stripped in the compiled exe): if neither
  // was supplied, default to a version dependency rather than throwing.
  final constraint =
      path == null ? (versionConstraint ?? probeVersionConstraint) : null;

  // Check idempotency before attempting any edit.
  if (pubspecContent.contains('millipede_probe')) {
    return PatchResult(
      status: PatchStatus.alreadyPresent,
      content: pubspecContent,
      note: 'millipede_probe already in pubspec.yaml',
    );
  }

  try {
    final editor = YamlEditor(pubspecContent);

    // Ensure dev_dependencies exists.
    try {
      final node = editor.parseAt(['dev_dependencies']);
      if (node.value == null) {
        // Key exists but is null — set to an empty map first.
        editor.update(['dev_dependencies'], {});
      }
    } catch (_) {
      // Key doesn't exist — create it.
      editor.update(['dev_dependencies'], <String, dynamic>{});
    }

    // Insert the probe entry: path map or bare version string.
    final dynamic probeValue = path != null ? {'path': path} : constraint!;
    editor.update(['dev_dependencies', 'millipede_probe'], probeValue);

    return PatchResult(
      status: PatchStatus.patched,
      content: editor.toString(),
      note: 'Added millipede_probe to dev_dependencies',
    );
  } catch (e) {
    return PatchResult(
      status: PatchStatus.couldNotPatch,
      content: pubspecContent,
      note: 'Could not parse/edit pubspec.yaml: $e',
    );
  }
}

// ---------------------------------------------------------------------------
// patchMainDart
// ---------------------------------------------------------------------------

const _probeImport =
    "import 'package:millipede_probe/millipede_probe.dart';";
const _probeInstall = '  MilliProbe.install();';

/// Patches a main.dart file to add the probe import and install call.
///
/// - If 'MilliProbe.install' already present → [PatchStatus.alreadyPresent].
/// - Inserts `import 'package:millipede_probe/millipede_probe.dart';` after
///   the LAST top-level import line.
/// - Inserts `  MilliProbe.install();` immediately after the FIRST match of
///   the main function body opening (handles `void main() {`,
///   `Future<void> main() async {`, `main() {`,
///   `void main(List<String> args) {`, etc.).
/// - If no clear main-body opening is found → [PatchStatus.couldNotPatch].
PatchResult patchMainDart(String mainContent) {
  // Idempotency check.
  if (mainContent.contains('MilliProbe.install')) {
    return PatchResult(
      status: PatchStatus.alreadyPresent,
      content: mainContent,
      note: 'MilliProbe.install already present in main.dart',
    );
  }

  final lines = mainContent.split('\n');

  // ── Step 1: find insertion point for import ───────────────────────────────
  // Last line that starts with 'import ' (after trimming).
  int lastImportIdx = -1;
  for (int i = 0; i < lines.length; i++) {
    if (lines[i].trim().startsWith('import ')) {
      lastImportIdx = i;
    }
  }

  // ── Step 2: find first main() { opening ───────────────────────────────────
  // Pattern: a line containing `main(` and ending with `{` (after trimming),
  // possibly with `async` in between.
  final mainPattern = RegExp(
      r'^\s*(?:void\s+|Future<\s*void\s*>\s+)?main\s*\([^)]*\)\s*(?:async\s*)?\{');
  int mainOpenIdx = -1;
  for (int i = 0; i < lines.length; i++) {
    if (lines[i].trimLeft().startsWith('//')) continue; // skip comment lines
    if (mainPattern.hasMatch(lines[i])) {
      mainOpenIdx = i;
      break;
    }
  }

  if (mainOpenIdx == -1) {
    return PatchResult(
      status: PatchStatus.couldNotPatch,
      content: mainContent,
      note:
          'Could not find a recognizable main() opening. '
          'Add manually:\n'
          '  $_probeImport\n'
          '  $_probeInstall inside main()',
    );
  }

  // ── Step 3: build patched lines list ─────────────────────────────────────
  final patched = [...lines];

  // Insert install() as the first statement after the opening `{`.
  // We insert on the line immediately after mainOpenIdx.
  patched.insert(mainOpenIdx + 1, _probeInstall);

  // After inserting, mainOpenIdx is still valid but import insertion point
  // may have shifted if it was AFTER mainOpenIdx (unlikely but handled).
  if (lastImportIdx == -1) {
    // No imports at all — insert the probe import at line 0.
    patched.insert(0, _probeImport);
  } else {
    // lastImportIdx is still valid if it was before mainOpenIdx (normal case).
    // If it was after (unusual — import inside main?), it shifted by 1.
    final adjustedImportIdx =
        lastImportIdx > mainOpenIdx ? lastImportIdx + 1 : lastImportIdx;
    patched.insert(adjustedImportIdx + 1, _probeImport);
  }

  return PatchResult(
    status: PatchStatus.patched,
    content: patched.join('\n'),
    note: 'Added probe import and MilliProbe.install() to main.dart',
  );
}

// ---------------------------------------------------------------------------
// runInit
// ---------------------------------------------------------------------------

String _flagValue(List<String> argv, String flag) {
  final idx = argv.indexOf(flag);
  if (idx >= 0 && idx + 1 < argv.length) return argv[idx + 1];
  return '';
}

List<String> _nonFlags(List<String> argv) {
  final result = <String>[];
  var skip = false;
  for (final tok in argv) {
    if (skip) {
      skip = false;
      continue;
    }
    if (tok.startsWith('--')) {
      skip = true;
      continue;
    }
    if (tok.startsWith('-')) continue;
    result.add(tok);
  }
  return result;
}

/// Handler for `millipede init <app-path>`.
///
/// By default adds millipede_probe as a hosted pub.dev version dependency.
/// Pass `--probe-path <p>` to use a local path instead (contributor mode).
///
/// Returns 0 on success, 1 on hard errors.
Future<int> runInit(List<String> argv) async {
  // ── Resolve app path ──────────────────────────────────────────────────────
  final positional = _nonFlags(argv);
  if (positional.isEmpty) {
    stderr.writeln('millipede init: usage: millipede init <app-path>');
    return 1;
  }
  final appPath = positional.first;

  // ── Resolve probe dependency mode ─────────────────────────────────────────
  final probePathFlag = _flagValue(argv, '--probe-path');

  // ── Verify app path ───────────────────────────────────────────────────────
  final pubspecFile = File('$appPath/pubspec.yaml');
  if (!pubspecFile.existsSync()) {
    stderr.writeln('millipede init: not a Flutter app: no pubspec.yaml at $appPath');
    return 1;
  }

  // ── Patch pubspec.yaml ────────────────────────────────────────────────────
  final pubspecContent = pubspecFile.readAsStringSync();
  final pubspecResult = probePathFlag.isNotEmpty
      ? patchPubspec(pubspecContent, path: probePathFlag)
      : patchPubspec(pubspecContent, versionConstraint: probeVersionConstraint);

  final depDescription = probePathFlag.isNotEmpty
      ? 'millipede_probe path dependency'
      : 'millipede_probe $probeVersionConstraint';

  switch (pubspecResult.status) {
    case PatchStatus.patched:
      pubspecFile.writeAsStringSync(pubspecResult.content);
      stdout.writeln('pubspec.yaml  — patched (added $depDescription)');
    case PatchStatus.alreadyPresent:
      stdout.writeln('pubspec.yaml  — already present (no change)');
    case PatchStatus.couldNotPatch:
      stdout.writeln('pubspec.yaml  — could not patch: ${pubspecResult.note}');
  }

  // ── Patch lib/main.dart ───────────────────────────────────────────────────
  final mainDartFile = File('$appPath/lib/main.dart');
  if (mainDartFile.existsSync()) {
    final mainContent = mainDartFile.readAsStringSync();
    final mainResult = patchMainDart(mainContent);

    switch (mainResult.status) {
      case PatchStatus.patched:
        mainDartFile.writeAsStringSync(mainResult.content);
        stdout.writeln('lib/main.dart — patched (import + MilliProbe.install())');
      case PatchStatus.alreadyPresent:
        stdout.writeln('lib/main.dart — already present (no change)');
      case PatchStatus.couldNotPatch:
        stdout.writeln('lib/main.dart — could not patch automatically.');
        stdout.writeln('  Add manually:');
        stdout.writeln("    import 'package:millipede_probe/millipede_probe.dart';");
        stdout.writeln('    MilliProbe.install(); // first line of main()');
    }
  } else {
    stdout.writeln('lib/main.dart — not found (add probe manually)');
  }

  // ── Run flutter pub get ───────────────────────────────────────────────────
  final resolution = resolveFlutterBinAuto();
  final flutterBin = resolution.path ?? 'flutter';
  stdout.writeln('');
  stdout.writeln('Running flutter pub get ...');
  try {
    final result = await Process.run(
      flutterBin,
      ['pub', 'get'],
      workingDirectory: appPath,
    );
    if (result.exitCode == 0) {
      stdout.writeln('flutter pub get — OK');
    } else {
      stderr.writeln('flutter pub get failed (exit ${result.exitCode}):');
      stderr.writeln(result.stderr);
    }
  } catch (e) {
    stderr.writeln('flutter pub get — could not run: $e');
  }

  // ── Always print routeObserver instruction ────────────────────────────────
  stdout.writeln('');
  stdout.writeln(
    'Add to your MaterialApp: navigatorObservers: [MilliProbe.routeObserver],',
  );

  return 0;
}
