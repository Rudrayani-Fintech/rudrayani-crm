import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/models/customer.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/ui.dart';
import '../../core/utils/friendly_error.dart';
import 'reminders_provider.dart';

/// Bottom sheet to set a follow-up reminder, optionally against a customer.
Future<void> showReminderSheet(
  BuildContext context,
  WidgetRef ref, {
  Customer? customer,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surfaceContainerLowest,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
    ),
    builder: (ctx) => _ReminderSheet(customer: customer),
  );
}

class _ReminderSheet extends ConsumerStatefulWidget {
  final Customer? customer;
  const _ReminderSheet({this.customer});

  @override
  ConsumerState<_ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends ConsumerState<_ReminderSheet> {
  DateTime _date = DateTime.now().add(const Duration(hours: 1));
  final _noteCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_date),
    );
    if (time == null) return;
    setState(() {
      _date = DateTime(
        picked.year,
        picked.month,
        picked.day,
        time.hour,
        time.minute,
      );
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref
          .read(remindersControllerProvider)
          .create(
            customerId: widget.customer?.id,
            remindAt: _date,
            note: _noteCtrl.text.trim(),
          );
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Reminder set for ${DateFormat('dd MMM, HH:mm').format(_date)}',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not set reminder: ${friendlyError(e)}'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        top: AppSpacing.md,
        bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSheetHandle(),
          const SizedBox(height: AppSpacing.md),
          Text('Set reminder', style: AppType.headlineSm),
          if (widget.customer != null)
            Text(
              widget.customer!.customerName,
              style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
            ),
          const SizedBox(height: AppSpacing.lg),
          Text('When', style: AppType.labelLg),
          const SizedBox(height: AppSpacing.xs),
          Material(
            color: AppColors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: InkWell(
              onTap: _pickDate,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              child: SizedBox(
                height: AppDimens.tapTarget,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      const Icon(Icons.schedule, size: 20, color: AppColors.primary),
                      const SizedBox(width: AppSpacing.md),
                      Text(DateFormat('dd MMM yyyy, HH:mm').format(_date), style: AppType.bodyLg),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          AppFormField(
            label: 'Note',
            hint: 'What to follow up on',
            controller: _noteCtrl,
            maxLines: 3,
          ),
          const SizedBox(height: AppSpacing.lg),
          AppPrimaryButton(
            label: 'Save reminder',
            icon: Icons.notifications_active_outlined,
            loading: _saving,
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
    );
  }
}
