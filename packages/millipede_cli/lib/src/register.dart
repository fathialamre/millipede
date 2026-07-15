import 'dart:io';

/// Builds the argument list for `claude` to register this server.
/// Result: ['mcp','add','millipede','--', selfPath, '--project', project]
List<String> buildRegisterArgs({
  required String selfPath,
  required String project,
}) {
  return ['mcp', 'add', 'millipede', '--', selfPath, '--project', project];
}

/// Handler for `millipede register [--project <path>]`.
///
/// Registers this server with Claude Code via `claude mcp add`.
/// Returns 0 on success, 1 on failure.
Future<int> runRegister(List<String> argv) async {
  // Resolve --project flag or fall back to cwd.
  final projectIdx = argv.indexOf('--project');
  final project = (projectIdx >= 0 && projectIdx + 1 < argv.length)
      ? argv[projectIdx + 1]
      : Directory.current.path;

  final selfPath = Platform.resolvedExecutable;
  final args = buildRegisterArgs(selfPath: selfPath, project: project);

  stdout.writeln('Running: claude ${args.join(' ')}');

  ProcessResult result;
  try {
    result = await Process.run('claude', args);
  } on ProcessException catch (_) {
    stderr.writeln(
      'claude CLI not found. Run manually:\n'
      '  claude mcp add millipede -- $selfPath --project $project',
    );
    return 1;
  }

  final out = (result.stdout as String?) ?? '';
  final err = (result.stderr as String?) ?? '';

  if (out.isNotEmpty) stdout.write(out);
  if (err.isNotEmpty) stderr.write(err);

  if (result.exitCode != 0) {
    stderr.writeln(
      'If it already exists, run: claude mcp remove millipede  (then re-run)',
    );
    return result.exitCode;
  }

  stdout.writeln(
    'Registered. Open a new Claude Code session in this project to use the millipede tools.',
  );
  return 0;
}
