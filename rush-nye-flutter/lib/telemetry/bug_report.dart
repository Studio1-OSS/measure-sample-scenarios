import 'package:material_ui/material_ui.dart';
import 'package:measure_flutter/measure_flutter.dart';

import 'release_info.dart';

/// Opens Measure's bug report screen. Reports carry the session timeline, a
/// screenshot (masked on device) and the Shorebird patch the customer is on.
void openBugReport(
  BuildContext context, {
  Map<String, String> attributes = const {},
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'BugReport'),
      builder: (_) => Measure.instance.createBugReportWidget(
        attributes: {
          ...ReleaseInfo.current.attributes,
          for (final entry in attributes.entries)
            entry.key: StringAttr(entry.value),
        },
      ),
    ),
  );
}
