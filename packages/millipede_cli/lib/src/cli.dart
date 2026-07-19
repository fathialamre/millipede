enum MilliCommand { serve, doctor, init, register, dashboard, help }

/// Parses [argv] into a (command, rest) pair.
///
/// Rules (evaluated in order):
/// 1. If argv contains '--help' or '-h' anywhere → help; rest = argv.
/// 2. Find the first token that does NOT start with '-'.
///    a. If none exists (flags-only) → serve; rest = argv.
///    b. If the token is 'doctor', 'init', 'register', 'help' → that command;
///       rest = argv with that token removed.
///    c. If the token is 'serve' or 'run' → serve; rest = argv with that token
///       removed.
///    d. Any other non-flag word (unknown) → help; rest = argv.

/// Returns the index of the first token that is neither a flag (starting with
/// `-`) nor a value consumed by a preceding long option (`--foo VALUE`).
/// Returns -1 if every token is a flag or flag-value.
int _firstNonFlagIndex(List<String> argv) {
  var skipNext = false;
  for (var i = 0; i < argv.length; i++) {
    if (skipNext) {
      skipNext = false;
      continue;
    }
    final tok = argv[i];
    if (tok.startsWith('--')) {
      // Long option: next token is its value unless it contains '='
      if (!tok.contains('=')) skipNext = true;
      continue;
    }
    if (tok.startsWith('-')) {
      // Short option (-h, -v, …): no separate value token for our purposes.
      continue;
    }
    return i;
  }
  return -1;
}

(MilliCommand, List<String>) parseArgs(List<String> argv) {
  // Rule 1: explicit help flags anywhere.
  if (argv.contains('--help') || argv.contains('-h')) {
    return (MilliCommand.help, argv);
  }

  // Rule 2: find first non-flag token.
  // Skip values that immediately follow a long option (--foo <value>).
  final nonFlagIndex = _firstNonFlagIndex(argv);

  if (nonFlagIndex == -1) {
    // Flags-only: default serve, rest = full argv.
    return (MilliCommand.serve, argv);
  }

  final word = argv[nonFlagIndex];
  final rest = [...argv.sublist(0, nonFlagIndex), ...argv.sublist(nonFlagIndex + 1)];

  switch (word) {
    case 'doctor':
      return (MilliCommand.doctor, rest);
    case 'init':
      return (MilliCommand.init, rest);
    case 'register':
      return (MilliCommand.register, rest);
    case 'dashboard':
      return (MilliCommand.dashboard, rest);
    case 'help':
      return (MilliCommand.help, rest);
    case 'serve' || 'run':
      return (MilliCommand.serve, rest);
    default:
      // Unknown non-flag word → show help.
      return (MilliCommand.help, argv);
  }
}

const String helpText = '''millipede — drive & verify a live Flutter app from an AI agent (MCP).

USAGE:
  millipede [--project <path>] [--flutter-bin <path>] [--device <id>]
      Run the MCP server over stdio (default; this is what Claude Code invokes).
  millipede doctor [--project <path>]     Check setup (flutter, device, probe install).
  millipede init <app-path>               Install the probe into a Flutter app.
  millipede register [--project <path>]   Register this server with Claude Code (claude mcp add).
  millipede dashboard [--project <path>] [--port <n>] [--no-open]
      Serve the local web report of recorded sessions (default port 4700).
  millipede help | --help | -h            Show this help.

FLAGS (serve):
  --project <path>      Flutter app to drive (default: current directory)
  --flutter-bin <path>  flutter binary (default: auto-detected)
  --device <id>         device/simulator UDID (default: agent picks via list_devices)
''';
