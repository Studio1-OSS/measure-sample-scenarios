import 'package:measure_flutter/measure_flutter.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

/// Which Shorebird patch is running on this device.
///
/// A Shorebird patch does not change the app's version name or build number,
/// so in Measure, patch 1 and patch 2 look like the same `1.0.0 (1)` release.
/// We record the patch number as an attribute so sessions and spans can be
/// split by the code that actually ran.
class ReleaseInfo {
  const ReleaseInfo._(this.patchNumber);

  /// `null` when no patch is installed, or when this is not a Shorebird build
  /// (for example `flutter run` during development).
  final int? patchNumber;

  static ReleaseInfo current = const ReleaseInfo._(null);

  /// Reads the patch number from the local Shorebird updater. This does not
  /// touch the network, so it is safe to await before `runApp`.
  static Future<void> load() async {
    final updater = ShorebirdUpdater();
    if (!updater.isAvailable) return;
    final patch = await updater.readCurrentPatch();
    current = ReleaseInfo._(patch?.number);
  }

  String get label => patchNumber == null ? 'base' : 'patch-$patchNumber';

  Map<String, AttributeValue> get attributes => AttributeBuilder()
      .add('shorebird_patch', patchNumber ?? 0)
      .add('release_label', label)
      .build();

  /// Sends one event at startup so every session carries the patch number.
  /// Crashes are linked to their session, so this is how a crash gets tied
  /// to the patch it happened on.
  void report() {
    Measure.instance.trackEvent(name: 'app_release', attributes: attributes);
  }
}
