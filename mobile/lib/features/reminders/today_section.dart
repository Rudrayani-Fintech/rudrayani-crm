import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/theme/app_theme.dart';
import 'reminders_provider.dart';
import '../../core/utils/parser.dart';
import '../../core/utils/money.dart' as money;

String _rupee(num? v) => money.rupees(v);
final _time = DateFormat('HH:mm');

/// Collapsible strip of everything due today: manual reminders (swipe/tap to
/// mark done) plus PTPs due or overdue (read-only here — PTPs are actioned by
/// logging a new call, not marked done directly).
///
/// When [heroMode] is true (used in HomeShell above all tabs) the card uses a
/// stronger accent and a count badge on the header to make it feel like the
/// primary call-to-action rather than a secondary strip.
class TodaySection extends ConsumerStatefulWidget {
  final bool heroMode;
  const TodaySection({super.key, this.heroMode = false});

  @override
  ConsumerState<TodaySection> createState() => _TodaySectionState();
}

class _TodaySectionState extends ConsumerState<TodaySection> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final reminders = ref.watch(remindersTodayProvider);
    final ptps = ref.watch(ptpsDueTodayProvider);

    final reminderCount = reminders.valueOrNull?.length ?? 0;
    final ptpCount = ptps.valueOrNull?.length ?? 0;
    final total = reminderCount + ptpCount;

    if (total == 0 && !reminders.isLoading && !ptps.isLoading) {
      return const SizedBox.shrink();
    }

    final ptpList = ptps.valueOrNull ?? const <Map<String, dynamic>>[];
    final ptpTotal = ptpList.fold<double>(
      0,
      (sum, p) => sum + (parseDouble(p['amount']) ?? 0),
    );
    final nextPtp = _nextPtpTime(ptpList);

    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Row(
              children: [
                Text('Due today', style: AppType.titleMd),
                const Spacer(),
                Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  color: AppColors.textSecondary,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              if (ptpCount > 0)
                Expanded(
                  child: _DueTile(
                    label: 'PTPs scheduled',
                    value: '$ptpCount PTP${ptpCount == 1 ? '' : 's'}'
                        '${ptpTotal > 0 ? ' · ${_rupee(ptpTotal)}' : ''}',
                    caption: nextPtp != null ? 'Next at ${_time.format(nextPtp)}' : null,
                    tint: AppColors.secondaryContainer,
                    onTint: AppColors.onSecondaryContainer,
                    onTap: () => setState(() => _expanded = !_expanded),
                  ),
                ),
              if (ptpCount > 0 && reminderCount > 0) const SizedBox(width: AppSpacing.sm),
              if (reminderCount > 0)
                Expanded(
                  child: _DueTile(
                    label: 'High priority',
                    value: '$reminderCount reminder${reminderCount == 1 ? '' : 's'}',
                    caption: 'Follow-ups flagged',
                    tint: AppColors.surfaceContainerHigh,
                    onTint: AppColors.onSurface,
                    alert: true,
                    onTap: () => setState(() => _expanded = !_expanded),
                  ),
                ),
            ],
          ),
          if (_expanded) ...[
            const SizedBox(height: AppSpacing.sm),
            Container(
              decoration: BoxDecoration(
                color: AppColors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(AppRadius.xl),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  for (final r in reminders.valueOrNull ?? const [])
                    _ReminderTile(reminder: r),
                  for (final p in ptps.valueOrNull ?? const [])
                    _PtpTile(ptp: p),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

DateTime? _nextPtpTime(List<Map<String, dynamic>> ptps) {
  DateTime? next;
  for (final ptp in ptps) {
    final raw = ptp['promised_date'];
    if (raw is! String) continue;
    final promised = DateTime.tryParse(raw)?.toLocal();
    if (promised == null) continue;
    final utc = promised.toUtc();
    final dateOnly = (promised.hour == 0 && promised.minute == 0 && promised.second == 0) ||
        (utc.hour == 0 && utc.minute == 0 && utc.second == 0);
    if (dateOnly) continue;
    if (next == null || promised.isBefore(next)) next = promised;
  }
  return next;
}

class _DueTile extends StatelessWidget {
  final String label;
  final String value;
  final String? caption;
  final Color tint;
  final Color onTint;
  final bool alert;
  final VoidCallback onTap;

  const _DueTile({
    required this.label,
    required this.value,
    required this.tint,
    required this.onTint,
    required this.onTap,
    this.caption,
    this.alert = false,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.xl);
    return Material(
      color: tint,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (alert) ...[
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: AppColors.error,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        label.toUpperCase(),
                        style: AppType.labelSm.copyWith(
                          color: alert ? AppColors.error : onTint,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                    Icon(Icons.arrow_forward, size: 16, color: onTint.withValues(alpha: 0.7)),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  value,
                  style: AppType.numeralMd.copyWith(
                    color: onTint,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (caption != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    caption!,
                    style: AppType.labelSm.copyWith(
                      color: onTint.withValues(alpha: 0.8),
                      letterSpacing: 0,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReminderTile extends ConsumerWidget {
  final Map<String, dynamic> reminder;
  const _ReminderTile({required this.reminder});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remindAt = DateTime.parse(reminder['remind_at'] as String).toLocal();
    final customerName = reminder['customer_name'] as String?;
    final note = reminder['note'] as String?;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppDimens.listRow),
      child: ListTile(
        dense: true,
        leading: const Icon(Icons.notifications_active_outlined, size: 20, color: AppColors.warning),
        title: Text(
          customerName ?? (note?.isNotEmpty == true ? note! : 'Reminder'),
          style: AppType.bodyMd,
        ),
        subtitle: Text(
          [
            _time.format(remindAt),
            if (customerName != null && note?.isNotEmpty == true) note,
          ].join(' · '),
          style: AppType.bodyMd.copyWith(color: AppColors.textSecondary),
        ),
        trailing: IconButton(
          icon: const Icon(Icons.check_circle_outline, size: 20, color: AppColors.success),
          tooltip: 'Mark done',
          onPressed: () async {
            try {
              await ref
                  .read(remindersControllerProvider)
                  .markDone(reminder['id'] as String);
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Could not update — try again when online'),
                  ),
                );
              }
            }
          },
        ),
      ),
    );
  }
}

class _PtpTile extends StatelessWidget {
  final Map<String, dynamic> ptp;
  const _PtpTile({required this.ptp});

  @override
  Widget build(BuildContext context) {
    final promised = DateTime.parse(ptp['promised_date'] as String);
    // Date-only comparison -- comparing against DateTime.now() directly
    // (which carries a time-of-day) marked a PTP due *today* as overdue
    // from 00:00 onward.
    final today = DateTime.now();
    final overdue = promised.isBefore(DateTime(today.year, today.month, today.day));
    final amount = parseDouble(ptp['amount']);

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppDimens.listRow),
      child: ListTile(
        dense: true,
        leading: Icon(
          Icons.event_outlined,
          size: 20,
          color: overdue ? AppColors.error : AppColors.accent,
        ),
        title: Text(
          ptp['customer_name'] as String? ?? '',
          style: AppType.bodyMd,
        ),
        subtitle: Text(
          'PTP${amount != null ? ': ${_rupee(amount)}' : ''}'
          '${overdue ? ' · Overdue' : ''}',
          style: AppType.bodyMd
              .copyWith(color: overdue ? AppColors.error : AppColors.textSecondary)
              .tabular,
        ),
      ),
    );
  }
}
