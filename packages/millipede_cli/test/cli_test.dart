import 'package:millipede_cli/src/cli.dart';
import 'package:test/test.dart';

void main() {
  group('parseArgs', () {
    test('no args → serve with empty rest', () {
      final (cmd, rest) = parseArgs([]);
      expect(cmd, MilliCommand.serve);
      expect(rest, isEmpty);
    });

    test('flags only → serve, rest = argv (backward-compat)', () {
      final (cmd, rest) = parseArgs(['--project', '/x']);
      expect(cmd, MilliCommand.serve);
      expect(rest, ['--project', '/x']);
    });

    test('doctor subcommand strips the word, passes remaining flags', () {
      final (cmd, rest) = parseArgs(['doctor', '--project', '/x']);
      expect(cmd, MilliCommand.doctor);
      expect(rest, ['--project', '/x']);
    });

    test('init subcommand strips the word', () {
      final (cmd, rest) = parseArgs(['init', '/path/app']);
      expect(cmd, MilliCommand.init);
      expect(rest, ['/path/app']);
    });

    test('register subcommand strips the word', () {
      final (cmd, rest) = parseArgs(['register']);
      expect(cmd, MilliCommand.register);
      expect(rest, isEmpty);
    });

    test('parses the dashboard command and keeps its flags', () {
      final (cmd, rest) = parseArgs(['dashboard', '--port', '5000']);
      expect(cmd, MilliCommand.dashboard);
      expect(rest, ['--port', '5000']);
    });

    test('help word → help command', () {
      final (cmd, _) = parseArgs(['help']);
      expect(cmd, MilliCommand.help);
    });

    test('--help flag anywhere → help command', () {
      final (cmd, _) = parseArgs(['--help']);
      expect(cmd, MilliCommand.help);
    });

    test('-h flag → help command', () {
      final (cmd, _) = parseArgs(['-h']);
      expect(cmd, MilliCommand.help);
    });

    test('serve word → serve, rest = remaining flags', () {
      final (cmd, rest) = parseArgs(['serve', '--project', '/x']);
      expect(cmd, MilliCommand.serve);
      expect(rest, ['--project', '/x']);
    });

    test('run word → serve, rest = remainder', () {
      final (cmd, rest) = parseArgs(['run', '--project', '/x']);
      expect(cmd, MilliCommand.serve);
      expect(rest, ['--project', '/x']);
    });

    test('unknown non-flag word → help', () {
      final (cmd, _) = parseArgs(['bogus']);
      expect(cmd, MilliCommand.help);
    });

    test('flags-only with multiple flags → serve (backward-compat)', () {
      final (cmd, rest) = parseArgs(
          ['--flutter-bin', '/f', '--project', '/x']);
      expect(cmd, MilliCommand.serve);
      expect(rest, ['--flutter-bin', '/f', '--project', '/x']);
    });
  });
}
