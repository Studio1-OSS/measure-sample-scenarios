import 'package:measure_flutter/measure_flutter.dart';

import 'release_info.dart';

/// Starts a Measure span tagged with the running Shorebird patch, so the same
/// span can be compared before and after a patch.
Span startSpan(String name, {Span? parent}) {
  final span = Measure.instance.startSpan(name);
  if (parent != null) span.setParent(parent);
  span.setAttributes(ReleaseInfo.current.attributes);
  return span;
}
