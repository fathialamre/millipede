import 'dart:convert';
import 'dart:io';

/// Queries the Flutter toolchain for connected devices/simulators.
///
/// Mirrors [AppRunner]'s injectable pattern: pass [executable] + [baseArgs]
/// for testability; use the [DeviceLister.flutter] factory in production.
class DeviceLister {
  DeviceLister({required this.executable, required this.baseArgs});

  factory DeviceLister.flutter(String flutterBin) =>
      DeviceLister(executable: flutterBin, baseArgs: ['devices', '--machine']);

  final String executable;
  final List<String> baseArgs;

  /// Runs `flutter devices --machine` and returns a compact list.
  ///
  /// Each record contains: `id`, `name`, `platform`, `emulator`, `supported`.
  /// Tolerates malformed input: non-array / non-Map entries / missing fields
  /// are skipped; non-zero exit or unparseable stdout returns `[]`.
  Future<List<Map<String, Object?>>> list() async {
    try {
      final result = await Process.run(executable, baseArgs);
      if (result.exitCode != 0) return [];

      final stdout = result.stdout;
      if (stdout is! String) return [];

      final decoded = jsonDecode(stdout.trim());
      if (decoded is! List) return [];

      return decoded
          .whereType<Map>()
          .map((entry) => <String, Object?>{
                'id': entry['id'] is String ? entry['id'] as String : null,
                'name': entry['name'] is String ? entry['name'] as String : null,
                'platform': entry['targetPlatform'] is String
                    ? entry['targetPlatform'] as String
                    : null,
                'emulator': entry['emulator'] is bool
                    ? entry['emulator'] as bool
                    : null,
                'supported': entry['isSupported'] is bool
                    ? entry['isSupported'] as bool
                    : null,
              })
          .toList();
    } catch (_) {
      return [];
    }
  }
}
