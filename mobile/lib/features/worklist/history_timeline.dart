import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'customer_detail_provider.dart';
import 'edit_remark_dialog.dart';
import '../../../core/utils/parser.dart';
import '../../core/utils/money.dart' as money;
import '../../core/auth/auth_provider.dart';

String _rupee(num? v) => money.rupees(v);
final _dateTime = DateFormat('dd MMM yyyy, HH:mm');

class _HistoryEntry {
  final DateTime at;
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  // Only set for entries a correction request can be filed against
  // (payment / call_log / ptp / field_visit) — attachments have no
  // correction flow.
  final String? correctableRecordType;
  final String? recordId;
  final Map<String, dynamic>? rawFields;
  final String? agentId;
  final String? directEditText;
  final DateTime? editedAt;
  const _HistoryEntry({
    required this.at,
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.correctableRecordType,
    this.recordId,
    this.rawFields,
    this.agentId,
    this.directEditText,
    this.editedAt,
  });
}

List<_HistoryEntry> _merge(Map<String, dynamic> detail, String? currentUserId) {
  final entries = <_HistoryEntry>[];

  for (final t in (detail['trail'] as List? ?? [])) {
    final m = t as Map<String, dynamic>;
    entries.add(
      _HistoryEntry(
        at: DateTime.parse(m['created_at'] as String),
        icon: Icons.phone_in_talk,
        color: AppColors.info,
        title:
            [
              m['result_code'],
              m['action_code'],
            ].where((v) => v != null).join(' · ').isEmpty
            ? 'Call logged'
            : [
                m['result_code'],
                m['action_code'],
              ].where((v) => v != null).join(' · '),
        subtitle: [
          m['agent_name'],
          m['remark'],
        ].whereType<String>().where((v) => v.isNotEmpty).join(' — '),
        correctableRecordType: 'call_log',
        recordId: m['id'] as String?,
        rawFields: {'remark': m['remark']},
        agentId: m['agent_id'] as String?,
        directEditText: (m['extra_remark'] as String?) ?? '',
        editedAt: m['edited_at'] != null ? DateTime.parse(m['edited_at'] as String) : null,
      ),
    );
  }
  for (final p in (detail['payments'] as List? ?? [])) {
    final m = p as Map<String, dynamic>;
    entries.add(
      _HistoryEntry(
        at: DateTime.parse(m['paid_at'] as String),
        icon: Icons.currency_rupee,
        color: AppColors.success,
        title: 'Payment: ${_rupee(parseDouble(m['amount']) ?? 0.0)}',
        subtitle: m['mode'] as String?,
        correctableRecordType: 'payment',
        recordId: m['id'] as String?,
        rawFields: {
          'amount': m['amount'],
          'mode': m['mode'],
          'paid_at': m['paid_at'],
        },
      ),
    );
  }
  for (final v in (detail['field_visits'] as List? ?? [])) {
    final m = v as Map<String, dynamic>;
    entries.add(
      _HistoryEntry(
        at: DateTime.parse(m['created_at'] as String),
        icon: Icons.location_on,
        color: AppColors.warning,
        title: 'Field visit${m['has_photo'] == true ? ' (photo)' : ''}',
        subtitle: [
          m['agent_name'],
          m['remark'],
        ].whereType<String>().where((v) => v.isNotEmpty).join(' — '),
        correctableRecordType: 'field_visit',
        recordId: m['id'] as String?,
        rawFields: {'remark': m['remark']},
        agentId: m['agent_id'] as String?,
        directEditText: (m['remark'] as String?) ?? '',
        editedAt: m['edited_at'] != null ? DateTime.parse(m['edited_at'] as String) : null,
      ),
    );
  }
  for (final p in (detail['ptps'] as List? ?? [])) {
    final m = p as Map<String, dynamic>;
    entries.add(
      _HistoryEntry(
        at: DateTime.parse(m['created_at'] as String),
        icon: Icons.calendar_today,
        color: AppColors.accent,
        title:
            'PTP: ${_rupee(parseDouble(m['amount']) ?? 0.0)} '
            '(${m['status']})',
        subtitle: m['promised_date'] != null
            ? 'Promised ${DateFormat('dd MMM yyyy').format(DateTime.parse(m['promised_date'] as String))}'
            : null,
        correctableRecordType: 'ptp',
        recordId: m['id'] as String?,
        rawFields: {'amount': m['amount'], 'promised_date': m['promised_date']},
      ),
    );
  }
  for (final a in (detail['attachments'] as List? ?? [])) {
    final m = a as Map<String, dynamic>;
    entries.add(
      _HistoryEntry(
        at: DateTime.parse(m['created_at'] as String),
        icon: m['kind'] == 'document' ? Icons.picture_as_pdf : Icons.image,
        color: AppColors.primary,
        title: 'Document: ${m['file_name']}',
        subtitle: m['uploaded_by_name'] as String?,
      ),
    );
  }

  entries.sort((a, b) => b.at.compareTo(a.at));
  return entries.take(50).toList();
}

/// Full customer-360 timeline (calls, payments, field visits, PTPs,
/// documents) merged and sorted newest-first. Degrades gracefully offline —
/// the caller's other cards (loan details, last disposition, active PTP)
/// read from the worklist payload and keep rendering regardless.
class HistoryTimeline extends ConsumerWidget {
  final String customerId;
  const HistoryTimeline({super.key, required this.customerId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(customerDetailProvider(customerId));
    final currentUserId = ref.watch(authProvider).user?['id'] as String?;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        boxShadow: const [AppShadows.card],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.history_edu, size: 20, color: AppColors.primary),
              const SizedBox(width: AppSpacing.xs),
              Expanded(child: Text('Collection trail', style: AppType.headlineSm)),
              IconButton(
                icon: const Icon(Icons.refresh, size: 18, color: AppColors.onSurfaceVariant),
                onPressed: () => ref.invalidate(customerDetailProvider(customerId)),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          detail.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: LinearProgressIndicator(),
            ),
            error: (e, _) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'History unavailable offline',
                style: AppType.bodyMd.copyWith(color: AppColors.textTertiary),
              ),
            ),
            data: (d) {
              final entries = _merge(d, currentUserId);
              if (entries.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'No history yet',
                    style: AppType.bodyMd.copyWith(color: AppColors.textTertiary),
                  ),
                );
              }
              return Column(
                children: [
                  for (final e in entries)
                    _TrailItem(
                      entry: e,
                      onEdit: e.directEditText != null &&
                              e.agentId != null &&
                              e.agentId == currentUserId &&
                              e.correctableRecordType != null &&
                              e.recordId != null &&
                              DateTime.now().difference(e.at).inHours < 24
                          ? () => showEditRemarkDialog(
                                context,
                                ref,
                                recordType: e.correctableRecordType!,
                                recordId: e.recordId!,
                                currentText: e.directEditText!,
                                onSaved: () => ref.invalidate(customerDetailProvider(customerId)),
                              )
                          : null,
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TrailItem extends StatelessWidget {
  final _HistoryEntry entry;
  final VoidCallback? onEdit;

  const _TrailItem({
    required this.entry,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(color: entry.color, shape: BoxShape.circle),
            child: Icon(entry.icon, size: 16, color: AppColors.onPrimary),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(entry.title, style: AppType.labelMd.copyWith(color: entry.color, letterSpacing: 0).tabular),
                      ),
                      Text(
                        _dateTime.format(entry.at.toLocal()),
                        style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0).tabular,
                      ),
                    ],
                  ),
                  if (entry.subtitle != null && entry.subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(entry.subtitle!, style: AppType.bodyMd),
                  ],
                  if (entry.editedAt != null)
                    Text(
                      'Edited ${_dateTime.format(entry.editedAt!.toLocal())}',
                      style: AppType.labelSm.copyWith(color: AppColors.textTertiary, letterSpacing: 0).tabular,
                    ),
                  if (onEdit != null)
                    Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        tooltip: 'Edit remark',
                        onPressed: onEdit,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
