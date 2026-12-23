import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/models/account.dart';
import '../../core/offline/worklist_filter_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/amounts_strip.dart';
import '../../core/tracking/tracking_service.dart';
import '../../core/ui/ui.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/utils/money.dart' as money;
import '../../core/utils/pick_value.dart';
import '../reminders/today_section.dart';
import '../worklist/worklist_provider.dart';
import 'today_provider.dart';

final _dateHeading = DateFormat('EEEE, d MMM yyyy');
final _shortDate = DateFormat('d MMM');
final _clock = DateFormat('h:mm a');

/// Exact once the first worked-today row has loaded onto the page -- the
/// backend sorts worked rows strictly after unworked ones globally (§4.1:
/// `ORDER BY (worked_today) ASC, ...`), so everything from that row onward
/// (`total - boundaryIndex`) is worked regardless of how many further pages
/// remain unfetched. Returns null before that boundary appears (unless
/// every row has already loaded, in which case zero worked rows is itself
/// the answer) -- the UI shows just the total until then rather than an
/// undercount masquerading as the real figure.
int? workedCountFromLoaded(List<Account> items, int total) {
  final boundary = items.indexWhere((a) => a.workedToday == true);
  if (boundary == -1) return items.length >= total ? 0 : null;
  return total - boundary;
}

/// Sum of `collected_today` across whatever's loaded so far. Exact once
/// every worked row has loaded (see [workedCountFromLoaded]); an
/// undercount-in-progress otherwise, same caveat as the worked count.
double collectedTodaySoFar(List<Account> items) =>
    items.fold(0.0, (sum, a) => sum + (a.collectedToday ?? 0));

String _firstName(String? fullName) {
  final name = (fullName ?? '').trim();
  if (name.isEmpty) return 'Agent';
  return name.split(RegExp(r'\s+')).first;
}

Color _bucketDot(String bucket) {
  final key = bucket.toUpperCase();
  if (key.contains('3') || key.contains('NPA') || key.contains('LOSS')) {
    return AppColors.error;
  }
  if (key.contains('2')) return const Color(0xFFF59E0B);
  if (key.contains('1')) return AppColors.warning;
  return AppColors.secondary;
}

/// Phase 10 (§5.1, P7, P8): the field-agent home screen -- PTPs due
/// (collapsible, highlighted) above a lazily-paginated, server-searched and
/// server-filtered assigned list, worked rows greyed and sunk to the
/// bottom. Replaces WorklistScreen as the Today tab's content.
class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key});

  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen> with WidgetsBindingObserver {
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  Timer? _debounce;
  // Re-syncs the assigned list while the screen is open, so a manager's
  // new allocation reaches the agent without a manual pull-to-refresh.
  Timer? _autoRefreshTimer;

  // Same branch/bucket-filter hydration gate WorklistScreen used (see its
  // comment for the full race explanation) -- carried over unchanged since
  // the underlying auth-vs-attendance startup race is unrelated to this
  // phase.
  bool _filtersHydrated = false;
  String? _hydratingForUserId;
  Timer? _hydrationTimeoutTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 60), (_) => _syncAssignments());
    _scrollCtrl.addListener(_onScroll);
    final userId = ref.read(authProvider).user?['id'] as String?;
    if (userId != null) _hydrateFilters(userId);
    _hydrationTimeoutTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && !_filtersHydrated) setState(() => _filtersHydrated = true);
    });
  }

  void _hydrateFilters(String userId) {
    if (_hydratingForUserId == userId) return;
    _hydratingForUserId = userId;
    WorklistFilterStore.load(userId).then((selection) {
      if (!mounted) return;
      ref.read(worklistFiltersProvider.notifier).state = selection;
      _hydrationTimeoutTimer?.cancel();
      setState(() => _filtersHydrated = true);
    });
  }

  void _updateFilters(WorklistFilterSelection selection) {
    ref.read(worklistFiltersProvider.notifier).state = selection;
    final userId = ref.read(authProvider).user?['id'] as String?;
    if (userId != null) WorklistFilterStore.save(userId, selection);
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    if (_scrollCtrl.position.pixels > _scrollCtrl.position.maxScrollExtent - 400) {
      ref.read(todayWorklistProvider.notifier).loadMore();
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) ref.read(todaySearchQueryProvider.notifier).state = value.trim();
    });
  }

  void _syncAssignments() {
    if (!mounted || !_filtersHydrated) return;
    ref.read(todayWorklistProvider.notifier).refreshSilently();
    ref.invalidate(worklistFilterOptionsProvider);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _syncAssignments();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoRefreshTimer?.cancel();
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    _debounce?.cancel();
    _hydrationTimeoutTimer?.cancel();
    super.dispose();
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Log out')),
        ],
      ),
    );
    if (ok == true && mounted) {
      await TrackingService.stop();
      await ref.read(authProvider.notifier).logout();
      // ignore: use_build_context_synchronously
      if (mounted) context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authProvider, (prev, next) {
      final userId = next.user?['id'] as String?;
      if (userId != null) _hydrateFilters(userId);
    });

    if (!_filtersHydrated) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final auth = ref.watch(authProvider);
    final state = ref.watch(todayWorklistProvider);
    final userName = auth.user?['full_name'] as String? ?? 'Agent';
    final isBranchManager = auth.capabilities.contains('branch_manager');
    final scope = ref.watch(worklistScopeProvider);
    final filters = ref.watch(worklistFiltersProvider);
    final options = ref.watch(worklistFilterOptionsProvider);
    final cluster = filters.branches.length == 1
        ? filters.branches.first
        : options.valueOrNull?.branches.length == 1
            ? options.valueOrNull!.branches.first
            : null;

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: Column(
        children: [
          if (ref.watch(worklistIsStaleProvider))
            Container(
              width: double.infinity,
              color: AppColors.warningContainer,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: const Text(
                'Offline — showing your last saved worklist',
                style: TextStyle(fontSize: 14, color: AppColors.warningStrong),
                textAlign: TextAlign.center,
              ),
            ),
          if (!state.loading && state.error == null && state.assignedTotal > state.total)
            Container(
              width: double.infinity,
              color: AppColors.warningContainer,
              padding: const EdgeInsets.only(left: 12, right: 4, top: 2, bottom: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${state.assignedTotal - state.total} of your ${state.assignedTotal} assigned customers are hidden by your search or filters',
                      style: const TextStyle(fontSize: 14, color: AppColors.warningStrong),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      _searchCtrl.clear();
                      ref.read(todaySearchQueryProvider.notifier).state = '';
                      _updateFilters(const WorklistFilterSelection());
                    },
                    child: const Text('Clear'),
                  ),
                ],
              ),
            ),
          Expanded(child: _buildScroll(state, filters, options, userName, cluster, isBranchManager, scope)),
        ],
      ),
    );
  }

  Widget _buildScroll(
    TodayWorklistState state,
    WorklistFilterSelection filters,
    AsyncValue<({List<String> branches, List<String> buckets, List<({String id, String name})> companies})> options,
    String userName,
    String? cluster,
    bool isBranchManager,
    String scope,
  ) {
    return RefreshIndicator(
      onRefresh: () => ref.read(todayWorklistProvider.notifier).refresh(),
      child: CustomScrollView(
        controller: _scrollCtrl,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
              child: _Greeting(
                name: _firstName(userName),
                cluster: cluster,
                onRefresh: () => ref.read(todayWorklistProvider.notifier).refresh(),
                onLogout: () => _confirmLogout(context),
              ),
            ),
          ),
          if (isBranchManager)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
                child: Row(
                  children: [
                    _ScopeChip(
                      label: 'Personal',
                      selected: scope == 'personal',
                      onTap: () => ref.read(worklistScopeProvider.notifier).state = 'personal',
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    _ScopeChip(
                      label: 'Team',
                      selected: scope == 'team',
                      onTap: () => ref.read(worklistScopeProvider.notifier).state = 'team',
                    ),
                  ],
                ),
              ),
            ),
          const SliverToBoxAdapter(child: TodaySection(heroMode: true)),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
              child: _SearchField(controller: _searchCtrl, onChanged: _onSearchChanged),
            ),
          ),
          SliverToBoxAdapter(
            child: options.when(
              data: (opts) => WorklistFilterPills(
                branches: opts.branches,
                buckets: opts.buckets,
                companies: opts.companies,
                filters: filters,
                total: state.total,
                onChanged: _updateFilters,
              ),
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
            ),
          ),
          ..._listSlivers(state, filters),
        ],
      ),
    );
  }

  List<Widget> _listSlivers(TodayWorklistState state, WorklistFilterSelection filters) {
    if (state.loading && state.items.isEmpty) {
      return [
        const SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (state.error != null && state.items.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: AppErrorState(
            message: 'Could not load your worklist.\n${friendlyError(state.error!)}',
            onRetry: () => ref.read(todayWorklistProvider.notifier).refresh(),
          ),
        ),
      ];
    }
    if (state.items.isEmpty) {
      final hasFilter =
          filters.branches.isNotEmpty || filters.buckets.isNotEmpty || filters.companies.isNotEmpty;
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: AppEmptyState(
            icon: Icons.people_outline,
            message: 'No customers assigned today.',
            hint: 'Pull down to refresh once new accounts land.',
            action: hasFilter
                ? TextButton(
                    onPressed: () => _updateFilters(const WorklistFilterSelection()),
                    child: const Text('Clear filters'),
                  )
                : null,
          ),
        ),
      ];
    }

    final workedCount = workedCountFromLoaded(state.items, state.total);
    final pending = workedCount != null ? state.total - workedCount : null;
    final collected = collectedTodaySoFar(state.items);

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.sm),
          child: Row(
            children: [
              Text('Route priority', style: AppType.titleMd.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(width: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(AppRadius.full),
                ),
                child: Text(
                  pending != null ? '$pending pending' : '${state.total} assigned',
                  style: AppType.labelSm.copyWith(
                    color: AppColors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0,
                  ),
                ),
              ),
              const Spacer(),
              if (collected > 0)
                Text(
                  '${money.rupees(collected)} collected',
                  style: AppType.labelSm.copyWith(
                    color: AppColors.successStrong,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0,
                  ),
                ),
            ],
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
        sliver: SliverList.separated(
          itemCount: state.items.length + (state.hasMore ? 1 : 0),
          separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
          itemBuilder: (ctx, i) {
            if (i >= state.items.length) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return _TodayRow(account: state.items[i]);
          },
        ),
      ),
    ];
  }
}

class _Greeting extends StatelessWidget {
  final String name;
  final String? cluster;
  final VoidCallback onRefresh;
  final VoidCallback onLogout;

  const _Greeting({
    required this.name,
    required this.cluster,
    required this.onRefresh,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _dateHeading.format(DateTime.now()).toUpperCase(),
                style: AppType.labelSm.copyWith(
                  color: AppColors.onSurfaceVariant,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.refresh, color: AppColors.onSurfaceVariant),
              tooltip: 'Refresh',
              visualDensity: VisualDensity.compact,
              onPressed: onRefresh,
            ),
            IconButton(
              icon: const Icon(Icons.logout, color: AppColors.onSurfaceVariant),
              tooltip: 'Log out',
              visualDensity: VisualDensity.compact,
              onPressed: onLogout,
            ),
          ],
        ),
        Row(
          children: [
            Expanded(child: Text('Namaste, $name 👋', style: AppType.headlineMd)),
            if (cluster != null)
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceContainer,
                      borderRadius: BorderRadius.circular(AppRadius.full),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.my_location, size: 16, color: AppColors.secondary),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            cluster!,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.labelSm.copyWith(
                              color: AppColors.onSurface,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _ScopeChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ScopeChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primary : AppColors.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(AppRadius.full),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.full),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              label,
              style: AppType.labelMd.copyWith(
                color: selected ? AppColors.onPrimary : AppColors.onSurface,
                letterSpacing: 0,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  const _SearchField({required this.controller, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      style: AppType.bodyMd,
      onChanged: onChanged,
      decoration: InputDecoration(
        hintText: 'Search borrower, mobile, or loan no.',
        hintStyle: AppType.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
        prefixIcon: const Icon(Icons.search, color: AppColors.onSurfaceVariant, size: 22),
        filled: true,
        fillColor: AppColors.surfaceContainerLowest,
        contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          borderSide: const BorderSide(color: AppColors.brand, width: 2),
        ),
      ),
    );
  }
}

class WorklistFilterPills extends StatelessWidget {
  final List<String> branches;
  final List<String> buckets;
  final List<({String id, String name})> companies;
  final WorklistFilterSelection filters;
  final int total;
  final ValueChanged<WorklistFilterSelection> onChanged;

  const WorklistFilterPills({
    super.key,
    required this.branches,
    required this.buckets,
    required this.companies,
    required this.filters,
    required this.total,
    required this.onChanged,
  });

  WorklistFilterSelection _with({List<String>? branches, List<String>? buckets, List<String>? companies}) =>
      WorklistFilterSelection(
        branches: branches ?? filters.branches,
        buckets: buckets ?? filters.buckets,
        companies: companies ?? filters.companies,
      );

  /// A dropdown pill: opens a tick list for one dimension.
  Widget _menu(
    BuildContext context,
    String title,
    IconData icon,
    List<({String id, String name})> items,
    List<String> selected,
    ValueChanged<List<String>> onDone,
  ) {
    return _Pill(
      selected: selected.isNotEmpty,
      onTap: () async {
        final next = await showModalBottomSheet<List<String>>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (_) => _FilterSheet(title: title, items: items, selected: selected),
        );
        if (next != null) onDone(next);
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16),
          const SizedBox(width: 4),
          Text(selected.isEmpty ? title : '$title (${selected.length})'),
          const Icon(Icons.arrow_drop_down, size: 18),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (branches.isEmpty && buckets.isEmpty && companies.isEmpty) return const SizedBox.shrink();
    final allSelected = filters.branches.isEmpty && filters.buckets.isEmpty && filters.companies.isEmpty;

    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
        children: [
          _Pill(
            selected: allSelected,
            onTap: () => onChanged(const WorklistFilterSelection()),
            child: Text(total > 0 ? 'All  $total' : 'All'),
          ),
          if (companies.isNotEmpty) ...[
            const SizedBox(width: AppSpacing.sm),
            _menu(context, 'Company', Icons.business_outlined, companies, filters.companies,
                (v) => onChanged(_with(companies: v))),
          ],
          if (branches.isNotEmpty) ...[
            const SizedBox(width: AppSpacing.sm),
            _menu(context, 'Branch', Icons.near_me, [for (final b in branches) (id: b, name: b)], filters.branches,
                (v) => onChanged(_with(branches: v))),
          ],
          for (final bucket in buckets) ...[
            const SizedBox(width: AppSpacing.sm),
            _Pill(
              selected: filters.buckets.contains(bucket),
              onTap: () {
                final next = List<String>.from(filters.buckets);
                next.contains(bucket) ? next.remove(bucket) : next.add(bucket);
                onChanged(_with(buckets: next));
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(color: _bucketDot(bucket), shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  Text(bucket),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterSheet extends StatefulWidget {
  final String title;
  final List<({String id, String name})> items;
  final List<String> selected;
  const _FilterSheet({required this.title, required this.items, required this.selected});

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late final Set<String> _picked = widget.selected.toSet();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          title: Text(widget.title, style: AppType.headlineSm),
          trailing: TextButton(onPressed: () => setState(_picked.clear), child: const Text('Clear')),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final item in widget.items)
                CheckboxListTile(
                  title: Text(item.name),
                  value: _picked.contains(item.id),
                  onChanged: (on) => setState(() => on == true ? _picked.add(item.id) : _picked.remove(item.id)),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.pop(context, _picked.toList()),
              child: const Text('Apply'),
            ),
          ),
        ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  const _Pill({required this.selected, required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primary : AppColors.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(AppRadius.full),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.full),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: DefaultTextStyle(
              style: AppType.labelMd.copyWith(
                color: selected ? AppColors.onPrimary : AppColors.onSurface,
                letterSpacing: 0,
              ),
              child: IconTheme(
                data: IconThemeData(
                  size: 16,
                  color: selected ? AppColors.onPrimary : AppColors.onSurfaceVariant,
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TodayRow extends StatelessWidget {
  final Account account;
  const _TodayRow({required this.account});

  Future<void> _dial(BuildContext context) async {
    final number = await pickValue(context, 'Call which number?', account.phones);
    if (number == null || !context.mounted) return;
    final uri = Uri(scheme: 'tel', path: number);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cannot open dialer')));
    }
  }

  Future<void> _navigate(BuildContext context) async {
    if (account.addresses.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No address on file for this customer')),
      );
      return;
    }
    final address = await pickValue(context, 'Visit which address?', account.addresses);
    if (address == null) return;
    final uri = Uri.parse('geo:0,0?q=${Uri.encodeComponent(address)}');
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No maps app available')),
        );
      }
    }
  }

  bool get _worked => account.workedToday == true;
  bool get _collected => (account.collectedToday ?? 0) > 0;

  bool get _ptpDueToday {
    if (account.ptpDate == null) return false;
    final today = DateTime.now();
    final todayDateOnly = DateTime(today.year, today.month, today.day);
    // Includes overdue PTPs so they stay visible on the route, matching
    // the worklist's original "PTP today" chip.
    return account.ptpDate!.isBefore(todayDateOnly.add(const Duration(days: 1)));
  }

  @override
  Widget build(BuildContext context) {
    if (_worked) return _workedCard(context);
    return _activeCard(context);
  }

  Widget _activeCard(BuildContext context) {
    final meta = [
      if (account.companyName.isNotEmpty) account.companyName,
      if ((account.product ?? '').isNotEmpty) account.product!,
    ].join(' · ');
    final bucketLabel = [
      if ((account.bucket ?? '').isNotEmpty) account.bucket!,
      if (account.dpd != null) '${account.dpd} DPD',
    ].join(' · ');
    final address = account.address?.trim();
    final remark = account.lastRemark?.trim();

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(AppRadius.xxl),
        boxShadow: const [AppShadows.card],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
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
                        Text(account.customerName, style: AppType.headlineSm.copyWith(fontWeight: FontWeight.w700)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceContainer,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                          ),
                          child: Text(
                            account.loanNumber,
                            style: AppType.labelSm.copyWith(
                              color: AppColors.onSurfaceVariant,
                              fontFamily: 'monospace',
                              letterSpacing: 0,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (meta.isNotEmpty || bucketLabel.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (meta.isNotEmpty)
                            Text(meta, style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0)),
                          if (bucketLabel.isNotEmpty) AppStatusChip.bucket(bucketLabel),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (account.dueAmount != null)
                    Text(
                      'Due ${money.rupees(account.dueAmount)}',
                      style: AppType.labelMd.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          AmountsStrip(emi: account.emi, pos: account.pos, tos: account.tos),
          if (_ptpDueToday) ...[
            const SizedBox(height: AppSpacing.md),
            _PtpBanner(account: account),
          ],
          if (remark != null && remark.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            _RemarkNote(remark: remark, at: account.lastCallAt),
          ],
          if (address != null && address.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Icon(
                  account.product?.toLowerCase().contains('shop') == true
                      ? Icons.storefront_outlined
                      : Icons.location_on_outlined,
                  size: 16,
                  color: AppColors.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    address,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              if (account.phones.isNotEmpty)
                Expanded(
                  child: _CardAction(
                    icon: Icons.call_outlined,
                    label: 'Call',
                    onTap: () => _dial(context),
                  ),
                ),
              if (account.phones.isNotEmpty) const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _CardAction(
                  icon: Icons.directions_outlined,
                  label: 'Visit',
                  onTap: () => _navigate(context),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _CardAction(
                  icon: Icons.payments_outlined,
                  label: 'Collect',
                  filled: true,
                  onTap: () => context.push('/customer/${account.id}/field-visit'),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _CardAction(
                  icon: Icons.more_horiz,
                  label: 'Details',
                  onTap: () => context.push('/customer/${account.id}'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _workedCard(BuildContext context) {
    return Material(
      color: AppColors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(AppRadius.xxl),
      child: InkWell(
        onTap: () => context.push('/customer/${account.id}'),
        borderRadius: BorderRadius.circular(AppRadius.xxl),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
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
                            Text(
                              account.customerName,
                              style: AppType.headlineSm.copyWith(fontWeight: FontWeight.w600),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceContainer,
                                borderRadius: BorderRadius.circular(AppRadius.sm),
                              ),
                              child: Text(
                                account.loanNumber,
                                style: AppType.labelSm.copyWith(
                                  color: AppColors.onSurfaceVariant,
                                  fontFamily: 'monospace',
                                  letterSpacing: 0,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (account.companyName.isNotEmpty || (account.product ?? '').isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              [
                                if (account.companyName.isNotEmpty) account.companyName,
                                if ((account.product ?? '').isNotEmpty) account.product!,
                              ].join(' · '),
                              style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (account.dueAmount != null)
                        Text(
                          money.rupees(account.dueAmount),
                          style: AppType.numeralMd.copyWith(
                            decoration: _collected ? TextDecoration.lineThrough : null,
                            color: AppColors.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.secondaryContainer,
                          borderRadius: BorderRadius.circular(AppRadius.full),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.check_circle, size: 14, color: AppColors.onSecondaryContainer),
                            const SizedBox(width: 4),
                            Text(
                              _collected ? 'Settled' : 'Worked today',
                              style: AppType.labelSm.copyWith(
                                color: AppColors.onSecondaryContainer,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              AmountsStrip(emi: account.emi, pos: account.pos, tos: account.tos),
              if (_collected) ...[
                const SizedBox(height: AppSpacing.md),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(AppRadius.xl),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.verified, size: 20, color: AppColors.secondary),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              account.lastCallAt != null
                                  ? 'Collected ${money.rupees(account.collectedToday)} at ${_clock.format(account.lastCallAt!.toLocal())}'
                                  : 'Collected ${money.rupees(account.collectedToday)}',
                              style: AppType.bodyMd.copyWith(fontWeight: FontWeight.w500),
                            ),
                            if ((account.lastRemark ?? '').trim().isNotEmpty)
                              Text(
                                account.lastRemark!.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PtpBanner extends StatelessWidget {
  final Account account;
  const _PtpBanner({required this.account});

  @override
  Widget build(BuildContext context) {
    final time = account.ptpDate!;
    final today = DateTime.now();
    final overdue = time.isBefore(DateTime(today.year, today.month, today.day));
    final hasClock = time.hour != 0 || time.minute != 0;
    final amount = account.ptpAmount;
    final detail = [
      if (amount != null) money.rupees(amount),
      overdue ? 'promised earlier — still pending' : 'promised today',
      if (hasClock) 'at ${_clock.format(time.toLocal())}',
    ].join(' ');

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.ptpContainer,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Row(
        children: [
          const Icon(Icons.alarm_on, size: 18, color: AppColors.accent),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'PROMISE TO PAY CONFIRMED',
                  style: AppType.labelSm.copyWith(
                    color: AppColors.accent,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                Text(
                  detail,
                  style: AppType.bodyMd.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RemarkNote extends StatelessWidget {
  final String remark;
  final DateTime? at;
  const _RemarkNote({required this.remark, this.at});

  @override
  Widget build(BuildContext context) {
    final prefix = at != null ? 'Visited ${_shortDate.format(at!.toLocal())}: ' : '';
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.history_edu, size: 18, color: AppColors.secondary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  if (prefix.isNotEmpty)
                    TextSpan(
                      text: prefix,
                      style: AppType.bodyMd.copyWith(fontWeight: FontWeight.w600),
                    ),
                  TextSpan(text: remark, style: AppType.bodyMd),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CardAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool filled;

  const _CardAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: filled ? AppColors.secondary : AppColors.surfaceContainer,
      borderRadius: BorderRadius.circular(AppRadius.xl),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppDimens.tapTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: filled ? AppColors.onSecondary : AppColors.onSurface),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: AppType.labelSm.copyWith(
                    color: filled ? AppColors.onSecondary : AppColors.onSurface,
                    fontWeight: filled ? FontWeight.w700 : FontWeight.w500,
                    letterSpacing: 0,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
