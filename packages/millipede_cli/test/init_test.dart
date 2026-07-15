import 'package:millipede_cli/src/init.dart';
import 'package:test/test.dart';

void main() {
  // ---------------------------------------------------------------------------
  // patchPubspec
  // ---------------------------------------------------------------------------
  group('patchPubspec', () {
    const probePath = '/Users/dev/millipede/packages/millipede_probe';

    test('adds millipede_probe under existing dev_dependencies', () {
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
      final result = patchPubspec(input, probePath);
      expect(result.status, PatchStatus.patched);
      expect(result.content, contains('millipede_probe'));
      expect(result.content, contains('path: $probePath'));
      // original deps still there
      expect(result.content, contains('flutter_test'));
      expect(result.content, contains('flutter:'));
    });

    test('creates dev_dependencies section when absent', () {
      const input = '''
name: my_app
version: 1.0.0

dependencies:
  flutter:
    sdk: flutter
''';
      final result = patchPubspec(input, probePath);
      expect(result.status, PatchStatus.patched);
      expect(result.content, contains('dev_dependencies'));
      expect(result.content, contains('millipede_probe'));
      expect(result.content, contains('path: $probePath'));
      // original content still intact
      expect(result.content, contains('dependencies:'));
      expect(result.content, contains('flutter:'));
    });

    test('idempotent — already present returns alreadyPresent with unchanged content', () {
      const input = '''
name: my_app

dev_dependencies:
  flutter_test:
    sdk: flutter
  millipede_probe:
    path: /some/path
''';
      final result = patchPubspec(input, probePath);
      expect(result.status, PatchStatus.alreadyPresent);
      expect(result.content, input);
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
      final result = patchPubspec(input, probePath);
      expect(result.status, PatchStatus.patched);
      expect(result.content, contains('# this is important'));
      expect(result.content, contains('# test dep'));
    });

    test('does not duplicate if run twice', () {
      const input = '''
name: my_app
dev_dependencies:
  flutter_test:
    sdk: flutter
''';
      final first = patchPubspec(input, probePath);
      expect(first.status, PatchStatus.patched);
      final second = patchPubspec(first.content, probePath);
      expect(second.status, PatchStatus.alreadyPresent);
      expect(second.content, first.content);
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
  });
}
