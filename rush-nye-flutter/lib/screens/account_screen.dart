import 'package:material_ui/material_ui.dart';
import 'package:measure_flutter/measure_flutter.dart';

import '../app_clock.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../telemetry/bug_report.dart';
import '../telemetry/release_info.dart';
import '../widgets/common.dart';

class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 28,
                  child: Icon(Icons.person, size: 30),
                ),
                const SizedBox(width: 14),
                Expanded(
                  // The customer's name and phone are personal data.
                  child: MsrMask(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Ananya Rao',
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text('+91 98450 •••••', style: text.bodySmall),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Saved addresses',
            child: Column(
              children: [
                for (final address in state.addresses)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.location_on_outlined),
                    title: Text(address.label),
                    subtitle: MsrMask(
                      child: Text('${address.line1}, ${address.line2}'),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Help',
            child: Column(
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.bug_report_outlined),
                  title: const Text('Report a problem'),
                  subtitle: const Text(
                    'Or shake your phone anywhere in the app',
                  ),
                  onTap: () => openBugReport(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'About',
            child: Column(
              children: [
                const AmountRow('Version', '1.0.0 (1)'),
                AmountRow('Shorebird patch', ReleaseInfo.current.label),
                if (AppClock.isPinned)
                  AmountRow('Demo clock', formatHhMm(AppClock.now())),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
