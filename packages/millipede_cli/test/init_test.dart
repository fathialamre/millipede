import 'package:millipede_cli/src/init.dart';
import 'package:millipede_cli/src/version.dart';
import 'package:test/test.dart';

void main() {
  // ---------------------------------------------------------------------------
  // patchPubspec
  // ---------------------------------------------------------------------------
  group('patchPubspec', () {
    const probePath = '/Users/dev/millipede/packages/millipede_probe';

    // ── path mode ─────────────────────────────────────────────────────────────
    group('path mode', () {
      test('adds millipede_probe path dep under existing dev_dependencies', () {
        const input = '''
name: my_app
version: 1.0.0

dependencies:
  flutter:
    sdk: flutter

dev_dependencies:
  flutter_test:
    sdk: flutter
''';
        final result = patchPubspec(input, path: probePath);
        expect(result.status, PatchStatus.patched);
        expect(result.content, contains('millipede_probe'));
        expect(result.content, contains('path: $probePath'));
        // original deps still there
        expect(result.content, contains('flutter_test'));
        expect(result.content, contains('flutter:'));
      });

      test('creates dev_dependencies section when absent (path mode)', () {
        const input = '''
name: my_app
version: 1.0.0

dependencies:
  flutter:
    sdk: flutter
''';
        final result = patchPubspec(input, path: probePath);
        expect(result.status, PatchStatus.patched);
        expect(result.content, contains('dev_dependencies'));
        expect(result.content, contains('millipede_probe'));
        expect(result.content, contains('path: $probePath'));
        // original content still intact
        expect(result.content, contains('dependencies:'));
        expect(result.content, contains('flutter:'));
      });

      test('preserves comments in the pubspec', () {
        const input = '''
name: my_app
# this is important
version: 1.0.0

dev_dependencies:
  # test dep
  flutter_test:
    sdk: flutter
''';
        final result = patchPubspec(input, path: probePath);
        expect(result.status, PatchStatus.patched);
        expect(result.content, contains('# this is important'));
        expect(result.content, contains('# test dep'));
      });

      test('does not duplicate if run twice (path mode)', () {
        const input = '''
name: my_app
dev_dependencies:
  flutter_test:
    sdk: flutter
''';
        final first = patchPubspec(input, path: probePath);
        expect(first.status, PatchStatus.patched);
        final second = patchPubspec(first.content, path: probePath);
        expect(second.status, PatchStatus.alreadyPresent);
        expect(second.content, first.content);
      });
    });

    // ── version mode (default) ────────────────────────────────────────────────
    group('version mode (default)', () {
      test('adds millipede_probe as plain version string under dev_dependencies', () {
        const input = '''
name: my_app
version: 1.0.0

dependencies:
  flutter:
    sdk: flutter

dev_dependencies:
  flutter_test:
    sdk: flutter
''';
        final result = patchPubspec(input, versionConstraint: probeVersionConstraint);
        expect(result.status, PatchStatus.patched);
        expect(result.content, contains('millipede_probe'));
        // Must be a bare version string, not a path map.
        expect(result.content, contains('millipede_probe: $probeVersionConstraint'));
        expect(result.content, isNot(contains('path:')));
        // original deps still there
        expect(result.content, contains('flutter_test'));
        expect(result.content, contains('flutter:'));
      });

      test('creates dev_dependencies section when absent (version mode)', () {
        const input = '''
name: my_app
version: 1.0.0

dependencies:
  flutter:
    sdk: flutter
''';
        final result = patchPubspec(input, versionConstraint: probeVersionConstraint);
        expect(result.status, PatchStatus.patched);
        expect(result.content, contains('dev_dependencies'));
        expect(result.content, contains('millipede_probe: $probeVersionConstraint'));
        expect(result.content, isNot(contains('path:')));
        // original content still intact
        expect(result.content, contains('dependencies:'));
        expect(result.content, contains('flutter:'));
      });

      test('idempotent — already present (version) returns alreadyPresent unchanged', () {
        const input = '''
name: my_app

dev_dependencies:
  flutter_test:
    sdk: flutter
  millipede_probe: ^0.3.0
''';
        final result = patchPubspec(input, versionConstraint: probeVersionConstraint);
        expect(result.status, PatchStatus.alreadyPresent);
        expect(result.content, input);
      });

      test('idempotent — already present (path) still returns alreadyPresent', () {
        const input = '''
name: my_app

dev_dependencies:
  flutter_test:
    sdk: flutter
  millipede_probe:
    path: /some/path
''';
        final result = patchPubspec(input, versionConstraint: probeVersionConstraint);
        expect(result.status, PatchStatus.alreadyPresent);
        expect(result.content, input);
      });

      test('does not duplicate if run twice (version mode)', () {
        const input = '''
name: my_app
dev_dependencies:
  flutter_test:
    sdk: flutter
''';
        final first = patchPubspec(input, versionConstraint: probeVersionConstraint);
        expect(first.status, PatchStatus.patched);
        final second = patchPubspec(first.content, versionConstraint: probeVersionConstraint);
        expect(second.status, PatchStatus.alreadyPresent);
        expect(second.content, first.content);
      });
    });

    // ── shared ────────────────────────────────────────────────────────────────
    test('idempotent — already present returns alreadyPresent with unchanged content', () {
      const input = '''
name: my_app

dev_dependencies:
  flutter_test:
    sdk: flutter
  millipede_probe:
    path: /some/path
''';
      final result = patchPubspec(input, path: probePath);
      expect(result.status, PatchStatus.alreadyPresent);
      expect(result.content, input);
    });
  });

  // ---------------------------------------------------------------------------
  // patchMainDart
  // ---------------------------------------------------------------------------
  group('patchMainDart', () {
    test('patches plain void main() with existing imports', () {
      const input = '''
import 'package:flutter/material.dart';

void main() {
  runApp(const MyApp());
}
''';
      final result = patchMainDart(input);
      expect(result.status, PatchStatus.patched);
      // import is added after existing imports
      expect(result.content,
          contains("import 'package:millipede_probe/millipede_probe.dart';"));
      // install() is inside main
      expect(result.content, contains('MilliProbe.install();'));
      // install() comes after the {
      final installIdx = result.content.indexOf('MilliProbe.install();');
      final braceIdx = result.content.indexOf('void main() {') +
          'void main() {'.length;
      expect(installIdx, greaterThan(braceIdx));
      // original code still there
      expect(result.content, contains('runApp(const MyApp());'));
    });

    test('patches Future<void> main() async {', () {
      const input = '''
import 'package:flutter/material.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}
''';
      final result = patchMainDart(input);
      expect(result.status, PatchStatus.patched);
      expect(result.content, contains('MilliProbe.install();'));
      expect(result.content,
          contains("import 'package:millipede_probe/millipede_probe.dart';"));
      // install is after the opening brace
      final mainOpenIdx =
          result.content.indexOf('Future<void> main() async {') +
              'Future<void> main() async {'.length;
      final installIdx = result.content.indexOf('MilliProbe.install();');
      expect(installIdx, greaterThan(mainOpenIdx));
    });

    test('idempotent — already has MilliProbe.install returns alreadyPresent', () {
      const input = '''
import 'package:flutter/material.dart';
import 'package:millipede_probe/millipede_probe.dart';

void main() {
  MilliProbe.install();
  runApp(const MyApp());
}
''';
      final result = patchMainDart(input);
      expect(result.status, PatchStatus.alreadyPresent);
      expect(result.content, input);
    });

    test('couldNotPatch when no recognizable main opening', () {
      const input = '''
// This file has no main function
class Foo {
  void bar() {}
}
''';
      final result = patchMainDart(input);
      expect(result.status, PatchStatus.couldNotPatch);
      expect(result.content, input); // unchanged
    });

    test('handles main with no existing imports', () {
      const input = '''
void main() {
  print('hello');
}
''';
      final result = patchMainDart(input);
      expect(result.status, PatchStatus.patched);
      expect(result.content,
          contains("import 'package:millipede_probe/millipede_probe.dart';"));
      expect(result.content, contains('MilliProbe.install();'));
    });

    test('import is placed after LAST existing import line', () {
      const input = '''
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:some_other/pkg.dart';

void main() {
  runApp(const MyApp());
}
''';
      final result = patchMainDart(input);
      expect(result.status, PatchStatus.patched);
      final lines = result.content.split('\n');
      // find positions
      final lastImportLine =
          lines.lastIndexWhere((l) => l.trim().startsWith('import ') && !l.contains('millipede_probe'));
      final probeImportLine =
          lines.indexWhere((l) => l.contains('millipede_probe'));
      expect(probeImportLine, equals(lastImportLine + 1));
    });

    test('void main(List<String> args) { is patched', () {
      const input = '''
import 'package:flutter/material.dart';

void main(List<String> args) {
  runApp(const MyApp());
}
''';
      final result = patchMainDart(input);
      expect(result.status, PatchStatus.patched);
      expect(result.content, contains('MilliProbe.install();'));
    });

    test('comment-before-main: comment line with main() { is not matched', () {
      const input = '''
import 'package:flutter/material.dart';

// call main() { somewhere
void main() {
  runApp(const MyApp());
}
''';
      final result = patchMainDart(input);
      // Must be patched (real main found), not couldNotPatch.
      expect(result.status, isNot(equals(PatchStatus.couldNotPatch)),
          reason: 'should find the real main(), not bail out');
      final lines = result.content.split('\n');
      final installIdx =
          lines.indexWhere((l) => l.contains('MilliProbe.install();'));
      // install() must not appear before imports (top-level injection = broken Dart).
      final firstImportIdx =
          lines.indexWhere((l) => l.trim().startsWith('import '));
      expect(installIdx, greaterThan(firstImportIdx),
          reason:
              'install() before imports means comment line was matched (top-level broken Dart)');
      // install() must follow the real void main() { line, not the comment line.
      final realMainIdx = lines.indexWhere(
          (l) => RegExp(r'^\s*void main\s*\(').hasMatch(l));
      expect(installIdx, greaterThan(realMainIdx),
          reason: 'install() must be inside the real main(), not at top level');
    });

    test('identifier-substring: setupMain() is not matched instead of main()', () {
      const input = '''
import 'package:flutter/material.dart';

void setupMain() {
  doThing();
}

void main() {
  runApp(const MyApp());
}
''';
      final result = patchMainDart(input);
      expect(result.status, PatchStatus.patched);
      final lines = result.content.split('\n');
      // install() must NOT be injected into setupMain().
      final setupMainIdx =
          lines.indexWhere((l) => l.contains('void setupMain()'));
      expect(lines[setupMainIdx + 1].trim(),
          isNot(contains('MilliProbe.install')),
          reason: 'install() must not be inserted into setupMain()');
      // install() must come immediately after the real void main() { line.
      final realMainIdx = lines.indexWhere(
          (l) => RegExp(r'^\s*void main\s*\(').hasMatch(l));
      final installIdx =
          lines.indexWhere((l) => l.contains('MilliProbe.install();'));
      expect(installIdx, equals(realMainIdx + 1),
          reason: 'install() must be first statement inside real main()');
    });
  });
}
