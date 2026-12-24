import 'dart:io' show Platform;

/// Where the app finds the mock backend in `server/rush_server.mjs`.
///
/// Override with `--dart-define=RUSH_API=http://192.168.1.20:8787` when
/// running on a physical device.
class AppConfig {
  static const _apiOverride = String.fromEnvironment('RUSH_API');

  static String get apiBaseUrl {
    if (_apiOverride.isNotEmpty) return _apiOverride;
    // The Android emulator reaches the host machine on 10.0.2.2.
    return Platform.isAndroid
        ? 'http://10.0.2.2:8787'
        : 'http://localhost:8787';
  }
}
