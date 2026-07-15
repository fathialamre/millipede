#!/usr/bin/env bash
# install.sh — compile millipede_cli to a standalone binary and install it.
#
# Usage:
#   ./tool/install.sh                        # installs to ~/.local/bin/millipede
#   ./tool/install.sh /usr/local/bin/millipede  # custom output path
set -euo pipefail

# ---------------------------------------------------------------------------
# 1. Locate the dart executable
# ---------------------------------------------------------------------------
find_dart() {
  # Prefer whatever is already on PATH
  if command -v dart &>/dev/null; then
    command -v dart
    return
  fi

  # Common Flutter SDK and standalone Dart SDK install locations
  local candidates=(
    "$HOME/development/flutter/bin/dart"
    "$HOME/flutter/bin/dart"
    "/opt/homebrew/bin/dart"
    "/usr/local/bin/dart"
  )
  for candidate in "${candidates[@]}"; do
    if [[ -x "$candidate" ]]; then
      echo "$candidate"
      return
    fi
  done

  echo "" # not found
}

DART_BIN="$(find_dart)"
if [[ -z "$DART_BIN" ]]; then
  echo "ERROR: dart not found on PATH or in common Flutter SDK locations." >&2
  echo "  Add the flutter/bin directory to your PATH, or install Dart from https://dart.dev/get-dart" >&2
  exit 1
fi
echo "Using dart: $DART_BIN"

# ---------------------------------------------------------------------------
# 2. Resolve paths
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(dirname "$SCRIPT_DIR")"
ENTRY="$REPO/packages/millipede_cli/bin/millipede_cli.dart"
OUT="${1:-$HOME/.local/bin/millipede}"

if [[ ! -f "$ENTRY" ]]; then
  echo "ERROR: Entry point not found: $ENTRY" >&2
  exit 1
fi

mkdir -p "$(dirname "$OUT")"

# ---------------------------------------------------------------------------
# 3. Compile
# ---------------------------------------------------------------------------
echo "Resolving packages..."
"$DART_BIN" pub get --directory "$REPO"

echo "Compiling $ENTRY → $OUT ..."
"$DART_BIN" compile exe "$ENTRY" -o "$OUT" "--define=MILLIPEDE_PROBE_PATH=$REPO/packages/millipede_probe"

# ---------------------------------------------------------------------------
# 4. Success message
# ---------------------------------------------------------------------------
echo ""
echo "millipede installed at: $OUT"
echo ""
echo "Next: register the MCP server with Claude Code:"
echo ""
echo "  claude mcp add millipede -- \"$OUT\" --project /abs/path/to/your/app"
echo ""
echo "  --flutter-bin is auto-detected (omit unless detection fails)."
echo "  --device is optional — the agent calls list_devices at runtime."
echo ""
echo "Then open Claude Code and ask it to test your app."
