import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/api/api_client.dart';
import '../../core/models/customer.dart';
import '../../core/models/disposition_code.dart';
import '../../core/utils/money.dart' as money;
import '../../core/offline/disposition_usage_store.dart';
import '../../core/offline/offline_queue.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/ui.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/utils/messaging.dart';
import '../today/today_provider.dart';
import '../worklist/customer_detail_provider.dart';
import '../worklist/worklist_provider.dart';

/// Result codes available to a field agent -- FV plus whatever codes were
/// tagged FV during the X1 fix's OC/FV duplication (I3: "their code list is
/// FV plus shared codes", already satisfied by a plain channel filter since
/// a genuinely shared code now exists as its own FV-tagged row).
List<DispositionCode> fvCodes(List<DispositionCode> codes) =>
    codes.where((c) => c.channel == 'FV').toList();

/// Which of the selected code's required fields are still missing (I5: a
/// code needing a date demands one before submit). No 'channel' step here,
/// unlike the old call_log_screen.dart's `missingSteps` -- mobile has
/// exactly one channel (I3), so there's nothing to pick.
List<String> missingLogVisitFields({
  required DispositionCode? code,
  required bool hasAmount,
  required bool hasDate,
  required bool hasMode,
  required bool hasReason,
  required bool hasNameRelation,
}) {
  if (code == null) return const ['trail code'];
  final missing = <String>[];
  if (code.needsAmount && !hasAmount) missing.add('amount');
  if (code.needsDate && !hasDate) missing.add('date');
  if (code.needsMode && !hasMode) missing.add('payment mode');
  if (code.needsReason && !hasReason) missing.add('reason');
  if (code.needsNameRelation && !hasNameRelation) missing.add('name/relation');
  return missing;
}

/// Groups codes by category (§5.1: "grouped pills"), each group internally
/// ordered most-used-first, and the groups themselves ordered by their own
/// most-used code so a frequently-used category surfaces first. Extracted
/// as a pure function -- both the grouping and the ordering are unit-tested
/// directly (test/field_visit_screen_test.dart) without touching Hive.
List<MapEntry<String, List<DispositionCode>>> groupCodesByCategory(
  List<DispositionCode> codes,
  Map<String, int> usageCounts,
) {
  final groups = <String, List<DispositionCode>>{};
  for (final c in codes) {
    final key = (c.category?.trim().isNotEmpty ?? false) ? c.category!.trim() : 'Other';
    groups.putIfAbsent(key, () => []).add(c);
  }
  final entries = groups.entries
      .map((e) => MapEntry(e.key, sortByUsage(e.value, (c) => c.id, usageCounts)))
      .toList();
  int topUsage(List<DispositionCode> group) =>
      group.isEmpty ? 0 : (usageCounts[group.first.id] ?? 0);
  entries.sort((a, b) => topUsage(b.value).compareTo(topUsage(a.value)));
  return entries;
}

/// Builds the `POST /call-logs` payload (I1, I2, §4.4) -- money is embedded
/// as a `payment` object only when the code actually represents a
/// collection, not a promise (`dispositionCreatesPtp`): a Promise to Pay's
/// "amount" is a *future* figure that creates a PTP via `fields`, not money
/// that changed hands today. Pure function so the payload shape (and X3's
/// fix -- the trail code always reaches `disposition_code_id`) has a direct
/// unit test independent of the widget tree.
Map<String, dynamic> buildLogVisitPayload({
  required String customerId,
  required DispositionCode code,
  required Map<String, dynamic> fields,
  required String extraRemark,
  required String clientKey,
}) {
  final isPromise = dispositionCreatesPtp(code);
  final amount = fields['amount'];
  return {
    'customer_id': customerId,
    'disposition_code_id': code.id,
    'fields': fields,
    if (extraRemark.trim().isNotEmpty) 'extra_remark': extraRemark.trim(),
    'client_key': clientKey,
    if (code.needsAmount && !isPromise && amount != null)
      'payment': {
        'amount': amount,
        if (fields['mode'] != null) 'mode': fields['mode'],
        if (fields['date'] != null) 'paid_at': fields['date'],
      },
  };
}

const _paymentModes = ['Cash', 'NEFT', 'RTGS', 'UPI', 'Cheque', 'DD'];

/// Phase 11 (I1-I6, §5.1): the merged Log Visit screen -- one form for a
/// field agent's entire interaction (trail code, embedded payment,
/// PTP-triggering date, remark), replacing three separate screens (the old
/// field-visit photo/GPS form, the standalone call-log 4-step flow, and the
/// standalone payment screen). Fixes X3: the outcome (now the trail code,
/// per I1 -- there is no second ad hoc outcome taxonomy any more) always
/// reaches the payload, by construction, since submission is blocked until
/// one is chosen.
///
/// Per §5.1's literal Log Visit component list, this screen no longer
/// captures a photo or GPS point (dropped along with the old met/no-access
/// outcome control) -- continuous background tracking (X2) already records
/// the agent's location every ~2 minutes while punched in, and I6 already
/// held photo proof to be non-mandatory in every case.
class FieldVisitScreen extends ConsumerStatefulWidget {
  final String customerId;
  const FieldVisitScreen({super.key, required this.customerId});

  @override
  ConsumerState<FieldVisitScreen> createState() => _FieldVisitScreenState();
}

class _FieldVisitScreenState extends ConsumerState<FieldVisitScreen> {
  final _amountCtrl = TextEditingController();
  final _dateCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  final _nameRelCtrl = TextEditingController();
  final _extraCtrl = TextEditingController();
  String? _mode;
  String? _selectedCodeId;
  bool _confirmedExceedsDue = false;
  bool _loading = false;
  String? _error;
  String _remarkPreview = '';
  Map<String, int> _usageCounts = const {};

  @override
  void initState() {
    super.initState();
    DispositionUsageStore.counts().then((counts) {
      if (mounted) setState(() => _usageCounts = counts);
    });
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _dateCtrl.dispose();
    _reasonCtrl.dispose();
    _nameRelCtrl.dispose();
    _extraCtrl.dispose();
    super.dispose();
  }

  List<DispositionCode> get _allFvCodes {
    final raw = ref.read(dispositionCodesProvider).valueOrNull ?? const [];
    return fvCodes(raw.map(DispositionCode.fromJson).toList());
  }

  DispositionCode? get _selectedCode {
    final id = _selectedCodeId;
    if (id == null) return null;
    for (final c in _allFvCodes) {
      if (c.id == id) return c;
    }
    return null;
  }

  double? _parseAmount() => double.tryParse(_amountCtrl.text.replaceAll(',', '').trim());

  void _selectCode(String id) {
    setState(() {
      _selectedCodeId = _selectedCodeId == id ? null : id;
      _error = null;
      _confirmedExceedsDue = false;
    });
    _updatePreview();
  }

  void _applyAmountChip(double value) {
    setState(() {
      _amountCtrl.text = value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toStringAsFixed(2);
      _confirmedExceedsDue = false;
    });
    _updatePreview();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 90)),
    );
    if (picked != null) {
      _dateCtrl.text = DateFormat('yyyy-MM-dd').format(picked);
      _updatePreview();
    }
  }

  void _updatePreview() {
    final code = _selectedCode;
    if (code == null) {
      setState(() => _remarkPreview = '');
      return;
    }
    final parts = <String>[];
    if (code.needsAmount && _amountCtrl.text.isNotEmpty) parts.add('₹${_amountCtrl.text}');
    if (code.needsDate && _dateCtrl.text.isNotEmpty) parts.add(_dateCtrl.text);
    if (code.needsMode && _mode != null) parts.add(_mode!);
    if (code.needsReason && _reasonCtrl.text.isNotEmpty) parts.add(_reasonCtrl.text);
    if (code.needsNameRelation && _nameRelCtrl.text.isNotEmpty) parts.add(_nameRelCtrl.text);
    final extra = _extraCtrl.text.isNotEmpty ? ' — ${_extraCtrl.text}' : '';
    setState(() => _remarkPreview = parts.join(' | ') + extra);
  }

  Future<void> _showReceiptSheet(String receiptNo, double amount) async {
    final customer = ref.read(customerByIdProvider(widget.customerId)).valueOrNull;
    final mobileNumber = customer?.mobileNumber;
    final hasPhone = mobileNumber != null && mobileNumber.isNotEmpty;
    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      isDismissible: true,
      backgroundColor: AppColors.surfaceContainerLowest,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (sheetContext) => SafeArea(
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
              Text('Payment recorded', textAlign: TextAlign.center, style: AppType.headlineSm),
              const SizedBox(height: 4),
              Text(
                receiptNo,
                textAlign: TextAlign.center,
                style: AppType.bodyMd.copyWith(color: AppColors.onSurfaceVariant).tabular,
              ),
              Text(
                money.rupees(amount),
                textAlign: TextAlign.center,
                style: AppType.numeralLg.copyWith(color: AppColors.secondary),
              ),
              const SizedBox(height: AppSpacing.lg),
              if (hasPhone) ...[
                AppSecondaryButton(
                  icon: Icons.chat,
                  label: 'Share receipt on WhatsApp',
                  onPressed: () => shareMessage(
                    context,
                    mobileNumber: mobileNumber,
                    viaWhatsApp: true,
                    message: 'Receipt $receiptNo\n₹${amount.toStringAsFixed(2)} received'
                        '${customer?.customerName != null ? ' from ${customer!.customerName}' : ''}.\n'
                        'Thank you — Rudrayani Fintech',
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                AppSecondaryButton(
                  icon: Icons.sms,
                  label: 'Share receipt via SMS',
                  onPressed: () => shareMessage(
                    context,
                    mobileNumber: mobileNumber,
                    viaWhatsApp: false,
                    message: 'Receipt $receiptNo\n₹${amount.toStringAsFixed(2)} received'
                        '${customer?.customerName != null ? ' from ${customer!.customerName}' : ''}.\n'
                        'Thank you — Rudrayani Fintech',
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              AppPrimaryButton(label: 'Done', onPressed: () => Navigator.of(sheetContext).pop()),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final code = _selectedCode;
    final missing = missingLogVisitFields(
      code: code,
      hasAmount: _amountCtrl.text.isNotEmpty,
      hasDate: _dateCtrl.text.isNotEmpty,
      hasMode: _mode != null,
      hasReason: _reasonCtrl.text.isNotEmpty,
      hasNameRelation: _nameRelCtrl.text.isNotEmpty,
    );
    if (missing.isNotEmpty) {
      setState(() => _error = 'Please provide: ${missing.join(', ')}');
      return;
    }
    final selected = code!;
    final isPromise = dispositionCreatesPtp(selected);
    final amount = selected.needsAmount ? _parseAmount() : null;
    if (selected.needsAmount && amount == null) {
      setState(() => _error = 'Enter a valid amount');
      return;
    }

    if (!isPromise && amount != null) {
      final dueAmount = ref.read(customerByIdProvider(widget.customerId)).valueOrNull?.dueAmount;
      final exceedsDue = dueAmount != null && amount > dueAmount;
      if (exceedsDue && !_confirmedExceedsDue) {
        setState(() => _error = 'Confirm the amount above — it\'s more than what\'s owed');
        return;
      }
    }

    final fields = <String, dynamic>{};
    if (selected.needsAmount) fields['amount'] = amount;
    if (selected.needsDate) fields['date'] = _dateCtrl.text;
    if (selected.needsMode) fields['mode'] = _mode;
    if (selected.needsReason) fields['reason'] = _reasonCtrl.text.trim();
    if (selected.needsNameRelation) fields['name_relation'] = _nameRelCtrl.text.trim();

    final clientKey = OfflineQueueNotifier.newClientKey();
    final payload = buildLogVisitPayload(
      customerId: widget.customerId,
      code: selected,
      fields: fields,
      extraRemark: _extraCtrl.text,
      clientKey: clientKey,
    );

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      Map<String, dynamic>? receiptPayment;
      try {
        final res = await api.post<Map<String, dynamic>>('/call-logs', data: payload);
        receiptPayment = res.data?['payment'] as Map<String, dynamic>?;
      } catch (e) {
        if (!isOfflineError(e)) rethrow;
        await ref.read(offlineQueueProvider.notifier).enqueue(QueuedAction(
              clientKey: clientKey,
              type: 'call_log',
              payload: payload,
              createdAt: DateTime.now(),
            ));
        if (mounted) {
          HapticFeedback.lightImpact();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No network — visit saved offline, will sync automatically'),
              backgroundColor: AppColors.warning,
            ),
          );
        }
        _finishAfterSave(collectedDelta: !isPromise ? amount : null);
        return;
      }

      await DispositionUsageStore.recordUse(selected.id);
      if (mounted) {
        HapticFeedback.mediumImpact();
        final receiptNo = receiptPayment?['receipt_no'] as String?;
        if (receiptNo != null && amount != null) {
          await _showReceiptSheet(receiptNo, amount);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Visit logged!'), backgroundColor: AppColors.success),
          );
        }
      }
      _finishAfterSave(collectedDelta: !isPromise ? amount : null);
    } catch (e) {
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Common cleanup for both the online and offline-queued success paths:
  /// Phase 10's "greys and sinks without a full reload" -- update the
  /// already-loaded Today row directly rather than refetching -- plus
  /// invalidating the detail providers so Customer Detail reflects the new
  /// disposition/PTP when the agent pops back to it.
  void _finishAfterSave({double? collectedDelta}) {
    ref.read(todayWorklistProvider.notifier).markWorked(widget.customerId, collectedDelta: collectedDelta);
    ref.invalidate(customerByIdProvider(widget.customerId));
    ref.invalidate(customerDetailProvider(widget.customerId));
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final codesAsync = ref.watch(dispositionCodesProvider);
    final customerAsync = ref.watch(customerByIdProvider(widget.customerId));
    final selectedCode = _selectedCode;
    final isPromise = selectedCode != null && dispositionCreatesPtp(selectedCode);
    final customer = customerAsync.valueOrNull;
    final dueAmount = customer?.dueAmount;
    final enteredAmount = _parseAmount();
    final exceedsDue =
        !isPromise && dueAmount != null && enteredAmount != null && enteredAmount > dueAmount;

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Log visit', style: AppType.headlineSm),
            if (customer != null)
              Text(
                customer.loanNumber,
                style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
              ),
          ],
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (customer != null) _VisitBrief(customer: customer),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'OUTCOME DISPOSITION',
              style: AppType.labelMd.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0.8),
            ),
            const SizedBox(height: AppSpacing.sm),
            codesAsync.when(
              loading: () => const AppLoadingState(),
              error: (e, _) => AppInlineErrorNote(
                message: 'Could not load trail codes: ${friendlyError(e)}',
                onRetry: () => ref.invalidate(dispositionCodesProvider),
              ),
              data: (_) {
                final groups = groupCodesByCategory(_allFvCodes, _usageCounts);
                if (groups.isEmpty) {
                  return const AppInlineErrorNote(message: 'No trail codes configured for field visits yet');
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (selectedCode != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: _DispositionRow(
                          code: selectedCode,
                          selected: true,
                          onTap: () => _selectCode(selectedCode.id),
                        ),
                      ),
                    for (final group in groups) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xs),
                        child: Text(
                          group.key,
                          style: AppType.labelSm.copyWith(color: AppColors.textTertiary, letterSpacing: 0.4),
                        ),
                      ),
                      AppChipGroup<String>(
                        options: [for (final c in group.value) AppChipOption(value: c.id, label: c.display)],
                        selected: _selectedCodeId == null ? {} : {_selectedCodeId!},
                        onSelected: _selectCode,
                      ),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.md),
            _SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isPromise ? 'Commitment details' : 'Collection details',
                          style: AppType.titleMd,
                        ),
                      ),
                      if (isPromise)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.secondaryContainer,
                            borderRadius: BorderRadius.circular(AppRadius.full),
                          ),
                          child: Text(
                            'Active PTP',
                            style: AppType.labelSm.copyWith(
                              color: AppColors.onSecondaryContainer,
                              letterSpacing: 0,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    isPromise ? 'Promised amount' : 'Amount being collected',
                    style: AppType.labelMd.copyWith(color: AppColors.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  TextField(
                    controller: _amountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: AppType.numeralLg,
                    onChanged: (_) {
                      setState(() => _confirmedExceedsDue = false);
                      _updatePreview();
                    },
                    decoration: InputDecoration(
                      prefixText: '₹ ',
                      prefixStyle: AppType.headlineSm.copyWith(color: AppColors.primary),
                      filled: true,
                      fillColor: AppColors.surfaceContainerLow,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  if (customer?.emi != null || customer?.dueAmount != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        if (customer?.dueAmount != null && customer!.dueAmount! > 0)
                          _AmountChip(
                            label: 'Full due ₹${customer.dueAmount!.toStringAsFixed(0)}',
                            selected: enteredAmount == customer.dueAmount,
                            onTap: () => _applyAmountChip(customer.dueAmount!),
                          ),
                        if (customer?.emi != null && customer!.emi! > 0)
                          _AmountChip(
                            label: 'Full EMI ₹${customer.emi!.toStringAsFixed(0)}',
                            selected: enteredAmount == customer.emi,
                            onTap: () => _applyAmountChip(customer.emi!),
                          ),
                        if (customer?.dueAmount != null && customer!.dueAmount! > 0)
                          _AmountChip(
                            label: 'Half ₹${(customer.dueAmount! / 2).toStringAsFixed(0)}',
                            selected: enteredAmount == customer.dueAmount! / 2,
                            onTap: () => _applyAmountChip(customer.dueAmount! / 2),
                          ),
                      ],
                    ),
                  ],
                  if (exceedsDue) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: AppColors.warningContainer,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'This is more than what\'s owed (₹${dueAmount.toStringAsFixed(0)} due). Double-check the amount.',
                            style: AppType.bodyMd.copyWith(color: AppColors.warningStrong).tabular,
                          ),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text('Yes, this amount is correct', style: AppType.bodyMd),
                            value: _confirmedExceedsDue,
                            onChanged: (v) => setState(() => _confirmedExceedsDue = v ?? false),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  Text('Payment instrument', style: AppType.labelMd.copyWith(color: AppColors.onSurfaceVariant)),
                  const SizedBox(height: AppSpacing.sm),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: AppSpacing.sm,
                    crossAxisSpacing: AppSpacing.sm,
                    childAspectRatio: 1.7,
                    children: [
                      for (final mode in _paymentModes)
                        _ModeTile(
                          label: mode,
                          selected: _mode == mode,
                          onTap: () {
                            setState(() => _mode = _mode == mode ? null : mode);
                            _updatePreview();
                          },
                        ),
                    ],
                  ),
                  if (selectedCode?.needsDate == true) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      isPromise ? 'Commitment date' : 'Date',
                      style: AppType.labelMd.copyWith(color: AppColors.onSurfaceVariant),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    TextField(
                      controller: _dateCtrl,
                      readOnly: true,
                      onTap: _pickDate,
                      decoration: InputDecoration(
                        hintText: isPromise ? 'Promised date *' : 'Date *',
                        suffixIcon: const Icon(Icons.calendar_today),
                        filled: true,
                        fillColor: AppColors.surfaceContainerLow,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ],
                  if (selectedCode?.needsReason == true) ...[
                    const SizedBox(height: AppSpacing.md),
                    AppFormField(
                      label: 'Reason *',
                      controller: _reasonCtrl,
                      maxLines: 2,
                      onChanged: (_) => _updatePreview(),
                    ),
                  ],
                  if (selectedCode?.needsNameRelation == true) ...[
                    const SizedBox(height: AppSpacing.md),
                    AppFormField(
                      label: 'Person met / relation *',
                      controller: _nameRelCtrl,
                      onChanged: (_) => _updatePreview(),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            _SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Field remarks', style: AppType.titleMd),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final chip in const [
                        'Borrower cooperative.',
                        'Door locked.',
                        'Salary credited tomorrow.',
                        'Agreed morning visit.',
                      ])
                        ActionChip(
                          label: Text('+ $chip', style: AppType.labelSm.copyWith(letterSpacing: 0)),
                          backgroundColor: AppColors.surfaceContainer,
                          onPressed: () {
                            final current = _extraCtrl.text.trim();
                            _extraCtrl.text = current.isEmpty ? chip : '$current $chip';
                            _updatePreview();
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  AppFormField(
                    label: 'Notes',
                    hint: 'Enter detailed interaction notes...',
                    controller: _extraCtrl,
                    maxLines: 3,
                    onChanged: (_) => _updatePreview(),
                  ),
                  if (_remarkPreview.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: AppColors.successContainer,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Preview', style: AppType.labelSm.copyWith(color: AppColors.successStrong, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(_remarkPreview, style: AppType.bodyMd.tabular),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Text(_error!, style: AppType.bodyMd.copyWith(color: AppColors.error)),
              ),
            AppPrimaryButton(
              label: _loading ? 'Saving…' : 'Confirm & log visit',
              icon: Icons.check_circle_outline,
              loading: _loading,
              onPressed: _loading ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}

class _VisitBrief extends StatelessWidget {
  final Customer customer;
  const _VisitBrief({required this.customer});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(customer.customerName, style: AppType.headlineSm),
                    if ((customer.bucket ?? '').isNotEmpty) AppStatusChip.bucket(customer.bucket),
                  ],
                ),
                Text(
                  [
                    if (customer.companyName.isNotEmpty) customer.companyName,
                    customer.loanNumber,
                  ].join(' · '),
                  style: AppType.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (customer.dueAmount != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('Overdue', style: AppType.labelSm.copyWith(letterSpacing: 0)),
                Text(
                  money.rupees(customer.dueAmount),
                  style: AppType.numeralMd.copyWith(color: AppColors.error),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _SoftCard extends StatelessWidget {
  final Widget child;
  const _SoftCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        boxShadow: const [AppShadows.card],
      ),
      child: child,
    );
  }
}

class _DispositionRow extends StatelessWidget {
  final DispositionCode code;
  final bool selected;
  final VoidCallback onTap;

  const _DispositionRow({required this.code, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.ptpContainer : AppColors.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(AppRadius.xl),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: selected ? AppColors.tertiaryContainer : AppColors.surfaceContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  selected ? Icons.event_available : Icons.radio_button_unchecked,
                  size: 18,
                  color: selected ? AppColors.onTertiaryContainer : AppColors.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      code.display,
                      style: selected ? AppType.labelLg.copyWith(color: AppColors.accent) : AppType.bodyMd,
                    ),
                    if (code.category != null)
                      Text(
                        code.category!,
                        style: AppType.labelSm.copyWith(letterSpacing: 0, color: AppColors.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                color: selected ? AppColors.accent : AppColors.outline,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AmountChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _AmountChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primary : AppColors.surfaceContainer,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            label,
            style: AppType.labelMd.copyWith(
              color: selected ? AppColors.onPrimary : AppColors.onSurface,
              letterSpacing: 0,
            ).tabular,
          ),
        ),
      ),
    );
  }
}

class _ModeTile extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _ModeTile({required this.label, required this.selected, required this.onTap});

  IconData get _icon => switch (label) {
        'Cash' => Icons.payments_outlined,
        'UPI' => Icons.qr_code_2,
        'Cheque' || 'DD' => Icons.fact_check_outlined,
        _ => Icons.account_balance_outlined,
      };

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primary : AppColors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(AppRadius.xl),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(_icon, size: 22, color: selected ? AppColors.onPrimary : AppColors.primary),
              const SizedBox(height: 6),
              Text(
                label,
                style: AppType.labelLg.copyWith(color: selected ? AppColors.onPrimary : AppColors.onSurface),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
