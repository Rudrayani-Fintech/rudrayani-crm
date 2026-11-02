import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/ui.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/utils/money.dart' as money;

/// Every agent in the branch manager's branch, today's numbers --
/// `GET /tracking/team-day` is scope-clamped server-side (`scopeFilter()`)
/// to exactly the caller's branch, so no branch id needs to be sent.
final _branchTeamDayProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final api = ref.read(apiClientProvider);
  final res = await api.get<Map<String, dynamic>>('/tracking/team-day');
  return (res.data!['members'] as List).cast<Map<String, dynamic>>();
});

final _branchNameProvider = FutureProvider.autoDispose<String?>((ref) async {
  final branchId = ref.read(authProvider).user?['branch_id'] as String?;
  if (branchId == null) return null;
  final api = ref.read(apiClientProvider);
  final res = await api.get<Map<String, dynamic>>('/branches');
  final branches = (res.data!['branches'] as List).cast<Map<String, dynamic>>();
  for (final b in branches) {
    if (b['id'] == branchId) return b['name'] as String?;
  }
  return null;
});

final _dayHeading = DateFormat('EEEE, d MMM yyyy');
final _clock = DateFormat('h:mm a');

enum _AgentFilter { all, onDuty, offDuty }

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

num _sum(List<Map<String, dynamic>> rows, String key) =>
    rows.fold<num>(0, (sum, r) => sum + ((r[key] as num?) ?? 0));

int _onDutyCount(List<Map<String, dynamic>> rows) =>
    rows.where((r) => r['on_duty'] == true).length;

/// Branch (Q3, branch managers only): per-agent on-duty/contacted/collected/
/// PTPs, tapping through to that agent's day. No target, no percentage.
class BranchScreen extends ConsumerStatefulWidget {
  const BranchScreen({super.key});

  @override
  ConsumerState<BranchScreen> createState() => _BranchScreenState();
}

class _BranchScreenState extends ConsumerState<BranchScreen> {
  _AgentFilter _filter = _AgentFilter.all;

  @override
  Widget build(BuildContext context) {
    final members = ref.watch(_branchTeamDayProvider);
    final branchName = ref.watch(_branchNameProvider);

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(_branchTeamDayProvider);
          ref.invalidate(_branchNameProvider);
        },
        child: members.when(
          loading: () => const AppLoadingState(),
          error: (e, _) => AppErrorState(
            message: 'Could not load your branch.\n${friendlyError(e)}',
            onRetry: () => ref.invalidate(_branchTeamDayProvider),
          ),
          data: (rows) {
            if (rows.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 80),
                  AppEmptyState(message: 'No agents in your branch yet.'),
                ],
              );
            }
            final visible = rows.where((r) {
              final onDuty = r['on_duty'] == true;
              return switch (_filter) {
                _AgentFilter.all => true,
                _AgentFilter.onDuty => onDuty,
                _AgentFilter.offDuty => !onDuty,
              };
            }).toList();
            final onDuty = _onDutyCount(rows);

            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xl),
              children: [
                _HubStrip(
                  branchName: branchName.valueOrNull,
                  date: _dayHeading.format(DateTime.now()),
                ),
                const SizedBox(height: AppSpacing.md),
                _CollectedBanner(
                  collected: _sum(rows, 'payments_total'),
                  cash: _sum(rows, 'cash_total'),
                  online: _sum(rows, 'online_total'),
                  receipts: _sum(rows, 'payments_count').toInt(),
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: _KpiTile(
                        icon: Icons.badge_outlined,
                        value: '$onDuty / ${rows.length}',
                        label: 'On duty',
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: _KpiTile(
                        icon: Icons.route_outlined,
                        value: '${_sum(rows, 'field_visits').toInt()}',
                        label: 'Visits',
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: _KpiTile(
                        icon: Icons.event_available_outlined,
                        value: '${_sum(rows, 'ptps').toInt()}',
                        label: 'PTPs set',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    Expanded(child: Text('Field team', style: AppType.headlineSm)),
                    Text(
                      '${visible.length} shown',
                      style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _FilterPill(
                        label: 'All (${rows.length})',
                        selected: _filter == _AgentFilter.all,
                        onTap: () => setState(() => _filter = _AgentFilter.all),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      _FilterPill(
                        label: 'On duty ($onDuty)',
                        selected: _filter == _AgentFilter.onDuty,
                        onTap: () => setState(() => _filter = _AgentFilter.onDuty),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      _FilterPill(
                        label: 'Off duty (${rows.length - onDuty})',
                        selected: _filter == _AgentFilter.offDuty,
                        onTap: () => setState(() => _filter = _AgentFilter.offDuty),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                for (final row in visible) ...[
                  _AgentCard(row: row),
                  const SizedBox(height: AppSpacing.md),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _HubStrip extends StatelessWidget {
  final String? branchName;
  final String date;
  const _HubStrip({required this.branchName, required this.date});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.domain, size: 18, color: AppColors.primary),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  branchName ?? 'Your branch',
                  style: AppType.labelLg,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Icon(Icons.calendar_today, size: 14, color: AppColors.onSurfaceVariant),
              const SizedBox(width: 4),
              Text(
                date,
                style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CollectedBanner extends StatelessWidget {
  final num collected;
  final num cash;
  final num online;
  final int receipts;

  const _CollectedBanner({
    required this.collected,
    required this.cash,
    required this.online,
    required this.receipts,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'COLLECTED TODAY',
            style: AppType.labelMd.copyWith(color: AppColors.inversePrimary, letterSpacing: 0.8),
          ),
          const SizedBox(height: 4),
          Text(
            money.rupees(collected),
            style: AppType.headlineLg.copyWith(color: AppColors.onPrimary),
          ),
          if (receipts > 0)
            Text(
              '$receipts receipts across the branch',
              style: AppType.labelSm.copyWith(color: AppColors.onPrimaryContainer, letterSpacing: 0),
            ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: AppColors.primaryContainer.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.payments_outlined, size: 14, color: AppColors.inversePrimary),
                          const SizedBox(width: 4),
                          Text('Cash', style: AppType.labelSm.copyWith(color: AppColors.inversePrimary, letterSpacing: 0)),
                        ],
                      ),
                      Text(money.rupees(cash), style: AppType.numeralMd.copyWith(color: AppColors.onPrimary)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: AppColors.primaryContainer.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.qr_code_2, size: 14, color: AppColors.secondaryContainer),
                          const SizedBox(width: 4),
                          Text('Digital', style: AppType.labelSm.copyWith(color: AppColors.secondaryContainer, letterSpacing: 0)),
                        ],
                      ),
                      Text(money.rupees(online), style: AppType.numeralMd.copyWith(color: AppColors.onPrimary)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  const _KpiTile({required this.icon, required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        boxShadow: const [AppShadows.card],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColors.secondary),
          const SizedBox(height: AppSpacing.sm),
          Text(value, style: AppType.numeralMd),
          Text(label, style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0)),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _FilterPill({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primary : AppColors.surfaceContainer,
      borderRadius: BorderRadius.circular(AppRadius.full),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.full),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(
            label,
            style: AppType.labelSm.copyWith(
              color: selected ? AppColors.onPrimary : AppColors.onSurfaceVariant,
              letterSpacing: 0,
            ),
          ),
        ),
      ),
    );
  }
}

class _AgentCard extends StatelessWidget {
  final Map<String, dynamic> row;
  const _AgentCard({required this.row});

  @override
  Widget build(BuildContext context) {
    final name = row['full_name'] as String? ?? 'Agent';
    final onDuty = row['on_duty'] == true;
    final isField = row['is_field_agent'] == true;
    final isTele = row['is_telecaller'] == true;
    final team = row['team_name'] as String?;
    DateTime? firstIn;
    final rawIn = row['first_in'];
    if (rawIn is String) firstIn = DateTime.tryParse(rawIn);

    return Material(
      color: AppColors.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(AppRadius.xl),
      child: InkWell(
        onTap: () => _showAgentDaySheet(context, row),
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: onDuty ? AppColors.secondaryContainer : AppColors.surfaceContainer,
                    child: Text(
                      _initials(name),
                      style: AppType.labelLg.copyWith(
                        color: onDuty ? AppColors.onSecondaryContainer : AppColors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: AppType.titleMd, maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(
                          [
                            if (isField) 'Field',
                            if (isTele) 'Telecaller',
                            if (team != null && team.isNotEmpty) team,
                          ].join(' · '),
                          style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: onDuty ? AppColors.secondaryContainer.withValues(alpha: 0.5) : AppColors.surfaceContainer,
                      borderRadius: BorderRadius.circular(AppRadius.full),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: onDuty ? AppColors.secondary : AppColors.textTertiary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          onDuty ? 'On duty' : 'Off duty',
                          style: AppType.labelSm.copyWith(
                            color: onDuty ? AppColors.onSecondaryContainer : AppColors.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Row(
                  children: [
                    _MiniStat(label: 'Collected', value: money.rupees(row['payments_total'] as num?)),
                    _MiniStat(label: 'Contacted', value: '${row['calls'] ?? 0}'),
                    _MiniStat(label: 'PTPs', value: '${row['ptps'] ?? 0}'),
                    _MiniStat(label: 'Visits', value: '${row['field_visits'] ?? 0}'),
                  ],
                ),
              ),
              if (onDuty && firstIn != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Punched in ${_clock.format(firstIn.toLocal())}'
                  '${row['minutes_worked'] != null ? ' · ${row['minutes_worked']} min' : ''}',
                  style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final String value;
  const _MiniStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0)),
          Text(value, style: AppType.numeralMd, maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}

/// "Tapping through to that agent's day" (§5.1) -- the row already carries
/// everything a day view would show, so this surfaces it larger rather than
/// firing a second network request for data already in hand.
void _showAgentDaySheet(BuildContext context, Map<String, dynamic> row) {
  final onDuty = row['on_duty'] == true;
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AppSheetHandle(),
            const SizedBox(height: AppSpacing.md),
            Text(row['full_name'] as String? ?? 'Agent', style: AppType.headlineSm),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                _SheetChip(
                  label: onDuty ? 'On duty' : 'Off duty',
                  color: onDuty ? AppColors.secondary : AppColors.onSurfaceVariant,
                ),
                if (row['is_field_agent'] == true) const _SheetChip(label: 'Field', color: AppColors.primary),
                if (row['is_telecaller'] == true) const _SheetChip(label: 'Telecaller', color: AppColors.accent),
                if ((row['team_name'] as String?)?.isNotEmpty == true)
                  _SheetChip(label: row['team_name'] as String, color: AppColors.onSurfaceVariant),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: AppSpacing.sm,
              crossAxisSpacing: AppSpacing.sm,
              childAspectRatio: 1.6,
              children: [
                AppStatTile(label: 'Contacted', value: Text('${row['calls'] ?? 0}')),
                AppStatTile(
                  label: 'Collected',
                  value: AppMoney(row['payments_total'] as num?),
                  accentColor: AppColors.success,
                ),
                AppStatTile(label: 'PTPs set', value: Text('${row['ptps'] ?? 0}')),
                AppStatTile(label: 'Visits', value: Text('${row['field_visits'] ?? 0}')),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Cash ${money.rupees(row['cash_total'] as num?)} · Digital ${money.rupees(row['online_total'] as num?)}',
              style: AppType.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
        ),
      ),
    ),
  );
}

class _SheetChip extends StatelessWidget {
  final String label;
  final Color color;
  const _SheetChip({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      child: Text(label, style: AppType.labelSm.copyWith(color: color, fontWeight: FontWeight.w600, letterSpacing: 0)),
    );
  }
}
