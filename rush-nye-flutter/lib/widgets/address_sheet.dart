import 'package:material_ui/material_ui.dart';
import 'package:measure_flutter/measure_flutter.dart';

import '../state/app_state.dart';

/// Lets the customer pick one of their saved addresses.
Future<void> showAddressSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      final state = AppScope.of(context);
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Deliver to',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            for (final address in state.addresses)
              ListTile(
                leading: Icon(
                  address.id == 'home'
                      ? Icons.home_outlined
                      : address.id == 'work'
                      ? Icons.work_outline
                      : Icons.location_on_outlined,
                ),
                title: Text(address.label),
                // Addresses are personal data: always masked in Measure screenshots.
                subtitle: MsrMask(
                  child: Text('${address.line1}, ${address.line2}'),
                ),
                trailing: address.id == state.address?.id
                    ? Icon(
                        Icons.check_circle,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : null,
                onTap: () {
                  state.selectAddress(address);
                  Navigator.of(context).pop();
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}
