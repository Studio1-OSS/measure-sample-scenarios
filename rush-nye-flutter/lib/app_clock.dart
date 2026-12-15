/// The app reads the current time from here instead of `DateTime.now()`, so
/// the New Year's Eve rush can be replayed at any time of day:
///
///     flutter run --dart-define=RUSH_NOW=2026-12-31T23:42:00
///
/// When `RUSH_NOW` is set, the clock starts at that time and keeps ticking.
class AppClock {
  static final DateTime? _pinnedStart = DateTime.tryParse(
    const String.fromEnvironment('RUSH_NOW'),
  );
  static final DateTime _realStart = DateTime.now();

  static DateTime now() {
    final pinned = _pinnedStart;
    if (pinned == null) return DateTime.now();
    return pinned.add(DateTime.now().difference(_realStart));
  }

  static bool get isPinned => _pinnedStart != null;
}
