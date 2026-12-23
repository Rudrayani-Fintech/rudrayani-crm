import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/models/account.dart';
import '../../core/models/customer_contact.dart';
import '../../core/offline/offline_queue.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/friendly_error.dart';
import '../today/today_provider.dart';
import 'worklist_provider.dart';

/// Agent-added numbers/addresses for one borrower, plus the button to add one.
class ContactsSection extends ConsumerWidget {
  final Account customer;
  const ContactsSection({super.key, required this.customer});

  void _reload(WidgetRef ref) {
    ref.invalidate(customerByIdProvider(customer.id));
    ref.read(todayWorklistProvider.notifier).refreshSilently();
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final added = await showModalBottomSheet<({String kind, String value})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _AddContactSheet(),
    );
    if (added == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final payload = {'customer_id': customer.id, 'kind': added.kind, 'value': added.value};
    try {
      await ref.read(apiClientProvider).post<Map<String, dynamic>>(
        '/customers/${customer.id}/contacts',
        data: {'kind': added.kind, 'value': added.value},
      );
      _reload(ref);
      messenger.showSnackBar(const SnackBar(content: Text('Saved')));
    } catch (e) {
      if (!isOfflineError(e)) {
        messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
        return;
      }
      await ref.read(offlineQueueProvider.notifier).enqueue(QueuedAction(
            clientKey: OfflineQueueNotifier.newClientKey(),
            type: 'contact',
            payload: payload,
            createdAt: DateTime.now(),
          ));
      messenger.showSnackBar(
        const SnackBar(content: Text('No network — saved offline, will sync automatically')),
      );
    }
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, CustomerContact contact) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove this entry?'),
        content: Text(contact.value),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(apiClientProvider).delete('/customers/${customer.id}/contacts/${contact.id}');
      _reload(ref);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(authProvider).user?['id'] as String?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final c in customer.contacts)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(c.kind == 'mobile' ? Icons.phone_outlined : Icons.home_outlined),
            title: Text(c.value, style: AppType.bodyMd.copyWith(fontWeight: FontWeight.w600)),
            subtitle: Text('Added by ${c.addedByName}'),
            trailing: c.addedBy == userId
                ? IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Remove',
                    onPressed: () => _remove(context, ref, c),
                  )
                : null,
          ),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: () => _add(context, ref),
          icon: const Icon(Icons.add),
          label: const Text('Add new number or address'),
        ),
      ],
    );
  }
}

class _AddContactSheet extends StatefulWidget {
  const _AddContactSheet();

  @override
  State<_AddContactSheet> createState() => _AddContactSheetState();
}

class _AddContactSheetState extends State<_AddContactSheet> {
  final _ctrl = TextEditingController();
  String _kind = 'mobile';
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _save() {
    final value = normalizeContact(_kind, _ctrl.text);
    if (value == null) {
      setState(() => _error = _kind == 'mobile' ? 'Enter a 10-digit mobile number' : 'Enter the full address');
      return;
    }
    Navigator.pop(context, (kind: _kind, value: value));
  }

  @override
  Widget build(BuildContext context) {
    final mobile = _kind == 'mobile';
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        MediaQuery.of(context).viewInsets.bottom + AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'mobile', label: Text('Mobile number')),
              ButtonSegment(value: 'address', label: Text('Address')),
            ],
            selected: {_kind},
            onSelectionChanged: (s) => setState(() {
              _kind = s.first;
              _error = null;
              _ctrl.clear();
            }),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: ValueKey(_kind),
            controller: _ctrl,
            autofocus: true,
            keyboardType: mobile ? TextInputType.phone : TextInputType.streetAddress,
            maxLines: mobile ? 1 : 3,
            decoration: InputDecoration(labelText: mobile ? 'New mobile number' : 'New address', errorText: _error),
          ),
          const SizedBox(height: AppSpacing.md),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      ),
    );
  }
}
