import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/ui.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/utils/money.dart' as money;

/// One agent's row from `GET /tracking/team-day` -- self-scoped for a plain
/// field agent/telecaller (`scopeFilter()` clamps it to exactly one row:
/// their own), so no client-side filtering by id is needed here. The same
/// endpoint backs the Branch screen's per-agent list.
Map<String, dynamic>? findSelfRow(List<Map<String, dynamic>> members, String? userId) {
  if (members.isEmpty) return null;
  if (userId == null) return members.first;
  for (final m in members) {
    if (m['user_id'] == userId) return m;
  }
  return members.first;
}

final _todayProvider = FutureProvider.autoDispose<Map<String, dynamic>?>((ref) async {
  final api = ref.read(apiClientProvider);
  final userId = ref.read(authProvider).user?['id'] as String?;
  final res = await api.get<Map<String, dynamic>>('/tracking/team-day');
  final members = (res.data!['members'] as List).cast<Map<String, dynamic>>();
  return findSelfRow(members, userId);
});

/// "This month" figures (P4, P5, ledger not KPIs). `/tracking/team-day` only
/// takes a single `date`, and `/reports/agent-activity` has no date-range
/// filter (confirmed while researching Phase 10's progress line) -- so the
/// month view composes two range-capable, already-kept endpoints instead:
/// `/reports/trail` for contacted/PTPs-set counts, `/reports/overview` for
/// the collected total. Both are self-scoped automatically by the same
/// `resolveReportScope()`/`scopeFilter()` machinery as every other report.
final _monthProvider =
    FutureProvider.autoDispose<({int contacted, int ptpsSet, double collected})>((ref) async {
  final api = ref.read(apiClientProvider);
  final now = DateTime.now();
  final from = DateFormat('yyyy-MM-01').format(now);
  final to = DateFormat('yyyy-MM-dd').format(now);
  final results = await Future.wait([
    api.get<Map<String, dynamic>>('/reports/trail', query: {'from': from, 'to': to}),
    api.get<Map<String, dynamic>>('/reports/overview', query: {'months': 1}),
  ]);
  final trail = results[0].data!;
  final overview = results[1].data!;
  return (
    contacted: (trail['total_trails'] as num?)?.toInt() ?? 0,
    ptpsSet: (trail['ptps_created'] as num?)?.toInt() ?? 0,
    collected: (overview['total'] as num?)?.toDouble() ?? 0.0,
  );
});

final _dayHeading = DateFormat('EEEE');
final _dayDate = DateFormat('d MMM yyyy');
final _clock = DateFormat('h:mm a');

/// My Day (P4, P5, N6): replaces My Performance. The ledger view -- contacted,
/// collected, PTPs set, visits -- with no target, no percentage, no gauge
/// anywhere on the screen.
class MyDayScreen extends ConsumerWidget {
  const MyDayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(_todayProvider);
    final month = ref.watch(_monthProvider);
    final user = ref.watch(authProvider).user;
    final now = DateTime.now();

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(_todayProvider);
          ref.invalidate(_monthProvider);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xl),
          children: [
            _ContextBar(
              name: user?['full_name'] as String? ?? 'Agent',
              team: today.valueOrNull?['team_name'] as String?,
              weekday: _dayHeading.format(now),
              date: _dayDate.format(now),
            ),
            const SizedBox(height: AppSpacing.md),
            today.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => AppInlineErrorNote(
                message: 'Could not load today\'s numbers: ${friendlyError(e)}',
                onRetry: () => ref.invalidate(_todayProvider),
              ),
              data: (row) {
                if (row == null) {
                  return const AppEmptyState(message: 'No activity recorded yet today.');
                }
                return Column(
                  children: [
                    _CollectedHero(
                      collected: row['payments_total'] as num?,
                      cash: row['cash_total'] as num?,
                      online: row['online_total'] as num?,
                      punches: row['first_in'] as String?,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: AppSpacing.sm,
                      crossAxisSpacing: AppSpacing.sm,
                      childAspectRatio: 1.15,
                      children: [
                        _MetricTile(
                          label: 'Visits done',
                          value: '${row['field_visits'] ?? 0}',
                          caption: 'Field visits today',
                          icon: Icons.route_outlined,
                        ),
                        _MetricTile(
                          label: 'PTPs set',
                          value: '${row['ptps'] ?? 0}',
                          caption: 'Promises logged today',
                          icon: Icons.verified_outlined,
                          valueColor: AppColors.secondary,
                        ),
                        _MetricTile(
                          label: 'Contacted',
                          value: '${row['calls'] ?? 0}',
                          caption: 'Trails logged today',
                          icon: Icons.phone_in_talk_outlined,
                        ),
                        _MetricTile(
                          label: 'Cash collected',
                          value: money.rupees(row['cash_total'] as num?),
                          caption: '${row['payments_count'] ?? 0} receipts',
                          icon: Icons.payments_outlined,
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.xl),
            Text('This month', style: AppType.titleMd.copyWith(color: AppColors.primary)),
            const SizedBox(height: AppSpacing.sm),
            month.when(
              loading: () => const AppLoadingState(),
              error: (e, _) => AppInlineErrorNote(
                message: 'Could not load this month\'s numbers: ${friendlyError(e)}',
                onRetry: () => ref.invalidate(_monthProvider),
              ),
              data: (m) => GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: AppSpacing.sm,
                crossAxisSpacing: AppSpacing.sm,
                childAspectRatio: 1.35,
                children: [
                  _MetricTile(
                    label: 'Contacted',
                    value: '${m.contacted}',
                    icon: Icons.phone_in_talk_outlined,
                  ),
                  _MetricTile(
                    label: 'Collected',
                    value: money.lakh(m.collected),
                    icon: Icons.currency_rupee,
                    valueColor: AppColors.success,
                  ),
                  _MetricTile(
                    label: 'PTPs set',
                    value: '${m.ptpsSet}',
                    icon: Icons.event_available_outlined,
                    valueColor: AppColors.accent,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContextBar extends StatelessWidget {
  final String name;
  final String? team;
  final String weekday;
  final String date;

  const _ContextBar({
    required this.name,
    required this.team,
    required this.weekday,
    required this.date,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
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
                Row(
                  children: [
                    Text(
                      'FIELD EXECUTIVE',
                      style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0.8),
                    ),
                    if (team != null && team!.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Container(width: 6, height: 6, decoration: const BoxDecoration(color: AppColors.secondary, shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          team!,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.labelSm.copyWith(color: AppColors.secondary, fontWeight: FontWeight.w600, letterSpacing: 0),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(name, style: AppType.headlineSm.copyWith(color: AppColors.primary), maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(weekday, style: AppType.labelMd.copyWith(color: AppColors.onSurfaceVariant)),
              Text(date, style: AppType.labelSm.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700, letterSpacing: 0)),
            ],
          ),
        ],
      ),
    );
  }
}

class _CollectedHero extends StatelessWidget {
  final num? collected;
  final num? cash;
  final num? online;
  final String? punches;

  const _CollectedHero({
    required this.collected,
    required this.cash,
    required this.online,
    required this.punches,
  });

  @override
  Widget build(BuildContext context) {
    DateTime? firstIn;
    if (punches != null) firstIn = DateTime.tryParse(punches!);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        boxShadow: const [AppShadows.card],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'COLLECTED TODAY',
            style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0.8),
          ),
          const SizedBox(height: 4),
          Text(money.rupees(collected), style: AppType.numeralLg.copyWith(color: AppColors.primary)),
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Cash ${money.rupees(cash)} · Online ${money.rupees(online)}',
                    style: AppType.labelSm.copyWith(color: AppColors.onSurface, letterSpacing: 0),
                  ),
                ),
                if (firstIn != null)
                  Text(
                    'In ${_clock.format(firstIn.toLocal())}',
                    style: AppType.labelSm.copyWith(color: AppColors.secondary, fontWeight: FontWeight.w600, letterSpacing: 0),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  final String label;
  final String value;
  final String? caption;
  final IconData icon;
  final Color? valueColor;

  const _MetricTile({
    required this.label,
    required this.value,
    required this.icon,
    this.caption,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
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
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0.6),
                ),
              ),
              Icon(icon, size: 18, color: valueColor ?? AppColors.primary),
            ],
          ),
          const Spacer(),
          Text(value, style: AppType.numeralLg.copyWith(color: valueColor ?? AppColors.primary)),
          if (caption != null)
            Text(
              caption!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
            ),
        ],
      ),
    );
  }
}
