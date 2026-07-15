import 'package:millipede_cli/src/flutter_resolver.dart';
import 'package:test/test.dart';

void main() {
  group('resolveFlutterBinAuto', () {
    test('explicit path that exists is returned immediately', () {
      final result = resolveFlutterBinAuto(
        explicit: '/custom/flutter',
        env: {'HOME': '/home/user'},
        exists: (p) => p == '/custom/flutter',
        whichFlutter: () => null,
      );
      expect(result.path, '/custom/flutter');
      expect(result.detected, isTrue);
    });

    test('explicit path missing falls through to candidates', () {
      const home = '/Users/dev';
      final result = resolveFlutterBinAuto(
        explicit: '/missing/flutter',
        env: {'HOME': home},
        exists: (p) => p == '$home/development/flutter/bin/flutter',
        whichFlutter: () => null,
      );
      expect(result.path, '$home/development/flutter/bin/flutter');
      expect(result.detected, isTrue);
    });

    test('which flutter result is the first candidate (beats HOME paths)', () {
      const home = '/Users/dev';
      final visited = <String>[];
      resolveFlutterBinAuto(
        explicit: null,
        env: {'HOME': home},
        exists: (p) {
          visited.add(p);
          return true; // all exist — first visited wins
        },
        whichFlutter: () => '/usr/local/bin/flutter',
      );
      expect(visited.first, '/usr/local/bin/flutter');
    });

    test('which flutter path is resolved when it is the first existing candidate', () {
      final result = resolveFlutterBinAuto(
        explicit: null,
        env: {'HOME': '/home/user'},
        exists: (p) => p == '/usr/local/bin/flutter',
        whichFlutter: () => '/usr/local/bin/flutter',
      );
      expect(result.path, '/usr/local/bin/flutter');
      expect(result.detected, isTrue);
    });

    test('HOME/development/flutter candidate used when which returns null', () {
      const home = '/Users/dev';
      final result = resolveFlutterBinAuto(
        explicit: null,
        env: {'HOME': home},
        exists: (p) => p == '$home/development/flutter/bin/flutter',
        whichFlutter: () => null,
      );
      expect(result.path, '$home/development/flutter/bin/flutter');
      expect(result.detected, isTrue);
    });

    test('HOME/flutter candidate used as second home fallback', () {
      const home = '/Users/dev';
      final result = resolveFlutterBinAuto(
        explicit: null,
        env: {'HOME': home},
        exists: (p) => p == '$home/flutter/bin/flutter',
        whichFlutter: () => null,
      );
      expect(result.path, '$home/flutter/bin/flutter');
      expect(result.detected, isTrue);
    });

    test('homebrew candidate used when HOME is absent from env', () {
      final result = resolveFlutterBinAuto(
        explicit: null,
        env: {},
        exists: (p) => p == '/opt/homebrew/bin/flutter',
        whichFlutter: () => null,
      );
      expect(result.path, '/opt/homebrew/bin/flutter');
      expect(result.detected, isTrue);
    });

    test('/usr/local/bin/flutter used as last-resort candidate', () {
      final result = resolveFlutterBinAuto(
        explicit: null,
        env: {},
        exists: (p) => p == '/usr/local/bin/flutter',
        whichFlutter: () => null,
      );
      expect(result.path, '/usr/local/bin/flutter');
      expect(result.detected, isTrue);
    });

    test('returns null path with detected=false when nothing found', () {
      final result = resolveFlutterBinAuto(
        explicit: null,
        env: {'HOME': '/home/user'},
        exists: (p) => false,
        whichFlutter: () => null,
      );
      expect(result.path, isNull);
      expect(result.detected, isFalse);
    });

    test('null whichFlutter result is skipped (not added as empty string)', () {
      final visited = <String>[];
      resolveFlutterBinAuto(
        explicit: null,
        env: {},
        exists: (p) {
          visited.add(p);
          return false;
        },
        whichFlutter: () => null,
      );
      expect(visited, everyElement(isNot(isEmpty)));
    });
  });
}
