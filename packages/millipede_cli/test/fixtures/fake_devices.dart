import 'dart:convert';

/// Mimics `flutter devices --machine`: prints a JSON array of devices.
void main() {
  print(jsonEncode([
    {
      'name': 'iPhone 15 Pro Simulator',
      'id': 'A1B2C3D4-1234-5678-ABCD-0123456789AB',
      'isSupported': true,
      'targetPlatform': 'ios',
      'emulator': true,
      'sdk': 'iOS 17.0',
      'capabilities': {'hotReload': true},
    },
    {
      'name': 'iPhone 13',
      'id': 'physical-device-001',
      'isSupported': true,
      'targetPlatform': 'ios',
      'emulator': false,
      'sdk': 'iOS 16.5',
      'capabilities': {'hotReload': true},
    },
  ]));
}
