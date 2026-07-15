import 'package:millipede_cli/src/flutter_bin.dart';
import 'package:test/test.dart';

void main() {
  group('FlutterBin.resolve', () {
    test('explicit that exists is returned as-is', () {
      final result = FlutterBin.resolve(
        explicit: '/custom/flutter',
        candidates: ['/candidate/flutter'],
        exists: (p) => true,
      );
      expect(result, '/custom/flutter');
    });

    test('explicit that does NOT exist falls through to candidates', () {
      final result = FlutterBin.resolve(
        explicit: '/missing/flutter',
        candidates: ['/candidate/flutter'],
        exists: (p) => p == '/candidate/flutter',
      );
      expect(result, '/candidate/flutter');
    });

    test('null explicit uses first existing candidate', () {
      final result = FlutterBin.resolve(
        explicit: null,
        candidates: ['/a/flutter', '/b/flutter'],
        exists: (p) => p == '/a/flutter',
      );
      expect(result, '/a/flutter');
    });

    test('empty explicit uses first existing candidate', () {
      final result = FlutterBin.resolve(
        explicit: '',
        candidates: ['/a/flutter', '/b/flutter'],
        exists: (p) => p == '/b/flutter',
      );
      expect(result, '/b/flutter');
    });

    test('none exist returns null', () {
      final result = FlutterBin.resolve(
        explicit: null,
        candidates: ['/a/flutter', '/b/flutter'],
        exists: (p) => false,
      );
      expect(result, isNull);
    });

    test('candidate order respected — first existing wins', () {
      final result = FlutterBin.resolve(
        explicit: null,
        candidates: ['/first/flutter', '/second/flutter', '/third/flutter'],
        exists: (p) => p == '/second/flutter' || p == '/third/flutter',
      );
      expect(result, '/second/flutter');
    });

    test('empty candidates with no explicit returns null', () {
      final result = FlutterBin.resolve(
        explicit: null,
        candidates: [],
        exists: (p) => true,
      );
      expect(result, isNull);
    });
  });
}
