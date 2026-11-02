import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/ui.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/utils/messaging.dart';
import '../../core/utils/parser.dart';
import '../../core/utils/money.dart' as money;
import '../worklist/worklist_provider.dart';

String _rupee(num? v) => money.rupees(v);
final _date = DateFormat('dd MMM yyyy');

final ptpListProvider = FutureProvider.family<List<Map<String, dynamic>>, String>((ref, customerId) async {
  final api = ref.watch(apiClientProvider);
  final res = await api.get<Map<String, dynamic>>('/ptps', query: {'customer_id': customerId});
  return (res.data!['ptps'] as List).cast<Map<String, dynamic>>();
});

/// PTPs previously only came into existence as a side effect of logging a
/// call with a PTP-flavored disposition -- this is the first-class create/
/// edit/reschedule path the product never had.
class PtpsController {
  final Ref ref;
  PtpsController(this.ref);

  Future<void> create({
    required String customerId,
    required double amount,
    required DateTime promisedDate,
    String? mode,
  }) async {
    final api = ref.read(apiClientProvider);
    await api.post('/ptps', data: {
      'customer_id': customerId,
      'amount': amount,
      'promised_date': DateFormat('yyyy-MM-dd').format(promisedDate),
      if (mode != null) 'mode': mode,
    });
    ref.invalidate(ptpListProvider(customerId));
  }

  Future<void> update({
    required String customerId,
    required String ptpId,
    double? amount,
    DateTime? promisedDate,
    String? mode,
    String? status,
  }) async {
    final api = ref.read(apiClientProvider);
    await api.patch('/ptps/$ptpId', data: {
      if (amount != null) 'amount': amount,
      if (promisedDate != null) 'promised_date': DateFormat('yyyy-MM-dd').format(promisedDate),
      if (mode != null) 'mode': mode,
      if (status != null) 'status': status,
    });
    ref.invalidate(ptpListProvider(customerId));
  }
}

final ptpsControllerProvider = Provider((ref) => PtpsController(ref));

class PtpsScreen extends ConsumerWidget {
  final String customerId;
  const PtpsScreen({super.key, required this.customerId});

  Color _statusColor(String status) => switch (status) {
        'kept' => AppColors.success,
        'broken' => AppColors.error,
        _ => AppColors.accent,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ptps = ref.watch(ptpListProvider(customerId));
    final customerAsync = ref.watch(customerByIdProvider(customerId));
    final borrower = customerAsync.valueOrNull?.customerName;

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('PTPs', style: AppType.headlineSm),
            if (borrower != null)
              Text(
                borrower,
                style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
              ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: () => ref.invalidate(ptpListProvider(customerId)),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showPtpFormSheet(context, ref, customerId: customerId),
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.onPrimary,
        icon: const Icon(Icons.add),
        label: Text('New PTP', style: AppType.labelLg.copyWith(color: AppColors.onPrimary)),
      ),
      body: ptps.when(
        loading: () => const AppLoadingState(),
        error: (e, _) => AppErrorState(
          message: 'Could not load PTPs.\n${friendlyError(e)}',
          onRetry: () => ref.invalidate(ptpListProvider(customerId)),
        ),
        data: (list) {
          if (list.isEmpty) {
            return AppEmptyState(
              icon: Icons.event_available_outlined,
              message: 'No PTPs for this customer yet.',
              hint: 'Tap New PTP to record a promise.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 96),
            itemCount: list.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
            itemBuilder: (ctx, i) {
              final ptp = list[i];
              final status = ptp['status'] as String;
              final amount = parseDouble(ptp['amount']);
              final promised = ptp['promised_date'] != null
                  ? DateTime.parse(ptp['promised_date'] as String)
                  : null;
              // Date-only comparison -- comparing against DateTime.now()
              // directly (which carries a time-of-day) marked a PTP due
              // *today* as "Overdue" from 00:00 onward.
              final today = DateTime.now();
              final todayDateOnly = DateTime(today.year, today.month, today.day);
              final isOverdue = promised != null &&
                  status == 'pending' &&
                  promised.isBefore(todayDateOnly);
              final color = _statusColor(status);

              return Material(
                color: AppColors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(AppRadius.xl),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                  onTap: status == 'pending'
                      ? () => showPtpFormSheet(
                            context,
                            ref,
                            customerId: customerId,
                            existing: ptp,
                          )
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(AppRadius.full),
                          ),
                          child: Text(
                            status.toUpperCase(),
                            style: AppType.labelSm.copyWith(
                              color: color,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (amount != null)
                                Text(_rupee(amount), style: AppType.numeralMd),
                              if (promised != null)
                                Text(
                                  isOverdue
                                      ? 'Overdue · ${_date.format(promised)}'
                                      : 'Due ${_date.format(promised)}',
                                  style: AppType.labelSm.copyWith(
                                    color: isOverdue ? AppColors.error : AppColors.onSurfaceVariant,
                                    letterSpacing: 0,
                                  ).tabular,
                                ),
                              if (ptp['mode'] != null)
                                Text(
                                  '${ptp["mode"]}',
                                  style: AppType.labelSm.copyWith(
                                    color: AppColors.onSurfaceVariant,
                                    letterSpacing: 0,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (status == 'pending')
                          const Icon(Icons.chevron_right, color: AppColors.textTertiary),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// Shared create/edit sheet. [existing] present = edit/reschedule/resolve an
/// already-pending PTP; absent = create a new one.
Future<void> showPtpFormSheet(
  BuildContext context,
  WidgetRef ref, {
  required String customerId,
  Map<String, dynamic>? existing,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surfaceContainerLowest,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
    ),
    builder: (_) => _PtpFormSheet(customerId: customerId, existing: existing),
  );
}

class _PtpFormSheet extends ConsumerStatefulWidget {
  final String customerId;
  final Map<String, dynamic>? existing;
  const _PtpFormSheet({required this.customerId, this.existing});

  @override
  ConsumerState<_PtpFormSheet> createState() => _PtpFormSheetState();
}

class _PtpFormSheetState extends ConsumerState<_PtpFormSheet> {
  late final TextEditingController _amountCtrl;
  DateTime _date = DateTime.now();
  String? _mode;
  bool _saving = false;
  String? _error;
  // Set once a *new* PTP is created -- swaps the sheet to a share prompt
  // instead of popping immediately, mirroring the payment receipt flow.
  bool _created = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _amountCtrl = TextEditingController(text: parseDouble(e?['amount'])?.toStringAsFixed(0) ?? '');
    if (e?['promised_date'] != null) _date = DateTime.parse(e!['promised_date'] as String);
    _mode = e?['mode'] as String?;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amountCtrl.text.replaceAll(',', ''));
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Enter a valid promised amount');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final controller = ref.read(ptpsControllerProvider);
      if (_isEdit) {
        await controller.update(
          customerId: widget.customerId,
          ptpId: widget.existing!['id'] as String,
          amount: amount,
          promisedDate: _date,
          mode: _mode,
        );
        if (mounted) Navigator.of(context).pop();
      } else {
        await controller.create(
          customerId: widget.customerId,
          amount: amount,
          promisedDate: _date,
          mode: _mode,
        );
        final mobileNumber = ref.read(customerByIdProvider(widget.customerId)).valueOrNull?.mobileNumber;
        if (mounted) {
          if (mobileNumber != null && mobileNumber.isNotEmpty) {
            setState(() => _created = true);
          } else {
            Navigator.of(context).pop();
          }
        }
      }
    } catch (e) {
      setState(() => _error = 'Could not save: ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _resolve(String status) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(ptpsControllerProvider).update(
            customerId: widget.customerId,
            ptpId: widget.existing!['id'] as String,
            status: status,
          );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      setState(() => _error = 'Could not update: ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_created) {
      final customer = ref.read(customerByIdProvider(widget.customerId)).valueOrNull;
      final mobileNumber = customer?.mobileNumber;
      final amount = double.tryParse(_amountCtrl.text.replaceAll(',', ''));
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppSheetHandle(),
              const SizedBox(height: AppSpacing.lg),
              Center(
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: const BoxDecoration(color: AppColors.successContainer, shape: BoxShape.circle),
                  child: const Icon(Icons.check_circle, color: AppColors.successStrong, size: 32),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'PTP set for ${_date.formatted}',
                textAlign: TextAlign.center,
                style: AppType.headlineSm,
              ),
              const SizedBox(height: AppSpacing.lg),
              if (mobileNumber != null && mobileNumber.isNotEmpty) ...[
                AppSecondaryButton(
                  icon: Icons.chat,
                  label: 'Confirm on WhatsApp',
                  onPressed: () => shareMessage(
                    context,
                    mobileNumber: mobileNumber,
                    viaWhatsApp: true,
                    message: 'Hi ${customer?.customerName ?? ''}, confirming your promise to pay '
                        '${amount != null ? _rupee(amount) : ''} by ${_date.formatted}. '
                        'Thank you — Rudrayani Fintech',
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                AppSecondaryButton(
                  icon: Icons.sms,
                  label: 'Confirm via SMS',
                  onPressed: () => shareMessage(
                    context,
                    mobileNumber: mobileNumber,
                    viaWhatsApp: false,
                    message: 'Hi ${customer?.customerName ?? ''}, confirming your promise to pay '
                        '${amount != null ? _rupee(amount) : ''} by ${_date.formatted}. '
                        'Thank you — Rudrayani Fintech',
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              AppPrimaryButton(label: 'Done', onPressed: () => Navigator.of(context).pop()),
            ],
          ),
        ),
      );
    }
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: AppSpacing.lg,
          right: AppSpacing.lg,
          top: AppSpacing.md,
          bottom: AppSpacing.lg + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppSheetHandle(),
            const SizedBox(height: AppSpacing.md),
            Text(
              _isEdit ? 'Reschedule PTP' : 'New promise to pay',
              style: AppType.headlineSm,
            ),
            Text(
              _isEdit ? 'Update promised amount or date' : 'Record a commitment for this borrower',
              style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppFormField(
              label: 'Promised amount',
              hint: '₹',
              controller: _amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              prefixIcon: const Icon(Icons.currency_rupee),
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Promised date', style: AppType.labelLg),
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
                        const Icon(Icons.calendar_today, size: 20, color: AppColors.outline),
                        const SizedBox(width: AppSpacing.md),
                        Text(_date.formatted, style: AppType.bodyLg),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Mode (optional)', style: AppType.labelLg),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final m in const ['Cash', 'UPI', 'NEFT', 'RTGS', 'Cheque', 'DD'])
                  ChoiceChip(
                    label: Text(m),
                    selected: _mode == m,
                    onSelected: (_) => setState(() => _mode = _mode == m ? null : m),
                    selectedColor: AppColors.primarySurface,
                    labelStyle: AppType.labelMd.copyWith(
                      color: _mode == m ? AppColors.primary : AppColors.onSurfaceVariant,
                      letterSpacing: 0,
                    ),
                  ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(_error!, style: AppType.bodyMd.copyWith(color: AppColors.error)),
            ],
            const SizedBox(height: AppSpacing.lg),
            AppPrimaryButton(
              label: _isEdit ? 'Save changes' : 'Create PTP',
              loading: _saving,
              onPressed: _saving ? null : _save,
            ),
            if (_isEdit) ...[
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: AppDimens.tapTarget,
                      child: OutlinedButton(
                        onPressed: _saving ? null : () => _resolve('kept'),
                        style: OutlinedButton.styleFrom(foregroundColor: AppColors.success),
                        child: const Text('Mark kept'),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: SizedBox(
                      height: AppDimens.tapTarget,
                      child: OutlinedButton(
                        onPressed: _saving ? null : () => _resolve('broken'),
                        style: OutlinedButton.styleFrom(foregroundColor: AppColors.error),
                        child: const Text('Mark broken'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

extension on DateTime {
  String get formatted => _date.format(this);
}
