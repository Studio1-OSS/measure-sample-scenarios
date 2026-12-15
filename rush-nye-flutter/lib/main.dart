import 'package:material_ui/material_ui.dart';
import 'package:measure_flutter/measure_flutter.dart';

import 'data/rush_api.dart';
import 'screens/shell.dart';
import 'state/app_state.dart';
import 'telemetry/bug_report.dart';
import 'telemetry/release_info.dart';
import 'theme.dart';

final _navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  await Measure.instance.init(() async {
    await ReleaseInfo.load();
    ReleaseInfo.current.report();
    // Shake anywhere to report a problem, with the session attached.
    Measure.instance.setShakeListener(() {
      final context = _navigatorKey.currentContext;
      if (context != null) openBugReport(context);
    });
    final state = AppState(RushApi());
    // Addresses load in the background; nothing waits on them.
    state.loadAddresses().ignore();
    runApp(MeasureWidget(child: RushApp(state: state)));
  }, config: const MeasureConfig());
}

class RushApp extends StatelessWidget {
  const RushApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: MaterialApp(
        title: 'Rush',
        navigatorKey: _navigatorKey,
        debugShowCheckedModeBanner: false,
        navigatorObservers: [MsrNavigatorObserver()],
        theme: buildRushTheme(),
        home: const Shell(),
      ),
    );
  }
}
