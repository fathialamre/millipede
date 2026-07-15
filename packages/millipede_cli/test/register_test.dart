import 'package:millipede_cli/src/register.dart';
import 'package:test/test.dart';

void main() {
  group('buildRegisterArgs', () {
    test('produces correct arg list for given selfPath and project', () {
      final args = buildRegisterArgs(
        selfPath: '/usr/local/bin/millipede',
        project: '/apps/foo',
      );
      expect(args, [
        'mcp',
        'add',
        'millipede',
        '--',
        '/usr/local/bin/millipede',
        '--project',
        '/apps/foo',
      ]);
    });

    test('works with a different selfPath and project', () {
      final args = buildRegisterArgs(
        selfPath: '/home/user/.local/bin/millipede',
        project: '/workspace/my_flutter_app',
      );
      expect(args, [
        'mcp',
        'add',
        'millipede',
        '--',
        '/home/user/.local/bin/millipede',
        '--project',
        '/workspace/my_flutter_app',
      ]);
    });
  });
}
