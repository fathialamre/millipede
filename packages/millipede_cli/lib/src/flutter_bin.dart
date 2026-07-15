/// Pure, testable resolver for the flutter binary path.
///
/// No I/O is performed inside this class; callers inject the [exists] predicate
/// so that the logic can be unit-tested without touching the real filesystem.
abstract final class FlutterBin {
  /// Returns the first usable flutter binary path, or null if none found.
  ///
  /// Resolution order:
  /// 1. If [explicit] is non-null and non-empty AND [exists] returns true for
  ///    it → return it immediately.
  /// 2. Otherwise iterate [candidates] in order and return the first one for
  ///    which [exists] returns true.
  /// 3. If no candidate exists, return null.
  static String? resolve({
    String? explicit,
    required List<String> candidates,
    required bool Function(String) exists,
  }) {
    if (explicit != null && explicit.isNotEmpty && exists(explicit)) {
      return explicit;
    }
    for (final candidate in candidates) {
      if (exists(candidate)) return candidate;
    }
    return null;
  }
}
