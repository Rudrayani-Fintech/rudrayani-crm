import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/models/customer.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/ui.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/utils/messaging.dart';
import '../../core/utils/money.dart' as money;
import '../../core/utils/parser.dart';
import '../../core/widgets/state_views.dart';
import '../attachments/attachments_provider.dart';
import '../attachments/attachments_section.dart';
import '../ptps/ptps_screen.dart';
import '../reminders/reminder_sheet.dart';
import 'customer_detail_provider.dart';
import 'history_timeline.dart';
import 'worklist_provider.dart';

String _rupee(num? v) => money.rupees(v);
final _ptpDate = DateFormat('dd MMM yyyy');
final _when = DateFormat('dd MMM yyyy HH:mm');

/// Import column headers arrive as raw keys (e.g. "customer_dob",
/// "PAN-number") — turn them into a readable label instead of showing the
/// source spreadsheet's column name verbatim.
String _formatFieldLabel(String key) {
  final words = key.split(RegExp(r'[_\-\s]+')).where((w) => w.isNotEmpty);
  return words
      .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
      .join(' ');
}

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

/// Resolves the customer by id before rendering — the screen navigates by
/// id only (not the whole Customer object) so it survives an app restart or
/// a cold deep link into `/customer/:id`.
class CustomerDetailScreen extends ConsumerWidget {
  final String customerId;

  const CustomerDetailScreen({super.key, required this.customerId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customerAsync = ref.watch(customerByIdProvider(customerId));
    return customerAsync.when(
      data: (customer) => _CustomerDetailBody(customer: customer),
      loading: () => Scaffold(
        appBar: AppBar(title: const Text('Borrower file')),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (err, _) => Scaffold(
        appBar: AppBar(title: const Text('Borrower file')),
        body: ErrorState(
          message: 'Could not load this customer.\n${friendlyError(err)}',
          onRetry: () => ref.invalidate(customerByIdProvider(customerId)),
        ),
      ),
    );
  }
}

class _CustomerDetailBody extends ConsumerWidget {
  final Customer customer;

  const _CustomerDetailBody({required this.customer});

  Future<void> _dial(BuildContext context) async {
    final uri = Uri(scheme: 'tel', path: customer.mobileNumber);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cannot open dialer')),
        );
      }
    }
  }

  Future<void> _navigate(BuildContext context) async {
    // Phase 11 (§5.1): reads the real `customers.address` column (Phase 5)
    // now that it exists, instead of fuzzy-scanning custom_fields for a
    // column whose name merely looks address-like.
    final address = customer.address?.trim();
    if (address == null || address.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No address on file for this customer')),
      );
      return;
    }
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

  /// Composes a payment-reminder message from whatever's on hand (active
  /// PTP first, else the plain due amount) and lets the agent send it
  /// straight to the customer -- WhatsApp is the primary channel in Indian
  /// collections and was entirely absent from the app until now.
  Future<void> _sendPaymentReminder(BuildContext context, bool viaWhatsApp) async {
    final greeting = 'Hi ${customer.customerName},';
    final String body;
    if (customer.ptpDate != null) {
      final due = DateFormat('dd MMM yyyy').format(customer.ptpDate!.toLocal());
      body = customer.ptpAmount != null
          ? 'this is a reminder of your promised payment of ${_rupee(customer.ptpAmount)} by $due.'
          : 'this is a reminder of your promised payment by $due.';
    } else if (customer.dueAmount != null && customer.dueAmount! > 0) {
      body = 'this is a reminder that ${_rupee(customer.dueAmount)} is due on your loan '
          '${customer.loanNumber}. Please arrange payment at the earliest.';
    } else {
      body = 'this is a reminder regarding your loan ${customer.loanNumber}. Please get in touch at your earliest convenience.';
    }
    await shareMessage(
      context,
      mobileNumber: customer.mobileNumber,
      viaWhatsApp: viaWhatsApp,
      message: '$greeting $body\nThank you — Rudrayani Fintech',
    );
  }

  Future<void> _refresh(WidgetRef ref) async {
    // X4 fix: this used to invalidate only customerDetailProvider (the
    // History timeline's customer-360 fetch), while the header/loan
    // details/PTP cards above render from customerByIdProvider -- pull
    // to refresh looked like it worked (the spinner ran) but the header
    // never actually updated. Invalidate both, so refresh does what it
    // visibly promises.
    ref.invalidate(customerByIdProvider(customer.id));
    ref.invalidate(customerDetailProvider(customer.id));
    ref.invalidate(ptpListProvider(customer.id));
    ref.invalidate(attachmentsProvider(customer.id));
  }

  void _openActions(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceContainerLowest,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppSheetHandle(),
              const SizedBox(height: AppSpacing.md),
              Text('More actions', style: AppType.headlineSm),
              const SizedBox(height: AppSpacing.md),
              _SheetAction(
                icon: Icons.notifications_active_outlined,
                label: 'Set reminder',
                onTap: () {
                  Navigator.pop(ctx);
                  showReminderSheet(context, ref, customer: customer);
                },
              ),
              if (customer.mobileNumber.isNotEmpty)
                _SheetAction(
                  icon: Icons.sms_outlined,
                  label: 'Send reminder via SMS',
                  onTap: () {
                    Navigator.pop(ctx);
                    _sendPaymentReminder(context, false);
                  },
                ),
              _SheetAction(
                icon: Icons.directions_outlined,
                label: 'Navigate to address',
                onTap: () {
                  Navigator.pop(ctx);
                  _navigate(context);
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ptpCount = ref.watch(ptpListProvider(customer.id)).valueOrNull?.length ?? 0;

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        backgroundColor: AppColors.surface,
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Borrower file', style: AppType.headlineSm),
              Text(
                customer.loanNumber,
                style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
              ),
            ],
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
              child: _ProfileCard(customer: customer),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.sm),
              child: _SegmentedTabs(ptpCount: ptpCount),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _OverviewTab(
                    customer: customer,
                    onRefresh: () => _refresh(ref),
                    onCall: () => _dial(context),
                    onWhatsApp: customer.mobileNumber.isNotEmpty
                        ? () => _sendPaymentReminder(context, true)
                        : null,
                    onPtp: () => showPtpFormSheet(context, ref, customerId: customer.id),
                    onActions: () => _openActions(context, ref),
                    onNavigate: () => _navigate(context),
                  ),
                  _RefreshWrap(
                    onRefresh: () => _refresh(ref),
                    child: HistoryTimeline(customerId: customer.id),
                  ),
                  _PtpTab(customerId: customer.id),
                  _RefreshWrap(
                    onRefresh: () => _refresh(ref),
                    child: AttachmentsSection(customerId: customer.id),
                  ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.sm),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: AppDimens.tapTarget,
                  child: FilledButton.icon(
                    onPressed: () => showPtpFormSheet(context, ref, customerId: customer.id),
                    icon: const Icon(Icons.event_available, size: 20),
                    label: const Text('PTP'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.ptpContainer,
                      foregroundColor: AppColors.accent,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: SizedBox(
                  height: AppDimens.tapTarget,
                  child: ElevatedButton.icon(
                    onPressed: () => context.push('/customer/${customer.id}/field-visit'),
                    icon: const Icon(Icons.add_location_alt_outlined, size: 20),
                    label: const Text('Log visit'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.onPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SegmentedTabs extends StatelessWidget {
  final int ptpCount;
  const _SegmentedTabs({required this.ptpCount});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: TabBar(
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.tab,
        indicator: BoxDecoration(
          color: AppColors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          boxShadow: const [AppShadows.card],
        ),
        labelColor: AppColors.primary,
        unselectedLabelColor: AppColors.onSurfaceVariant,
        labelStyle: AppType.labelMd.copyWith(letterSpacing: 0),
        unselectedLabelStyle: AppType.labelMd.copyWith(letterSpacing: 0),
        tabs: [
          const Tab(text: 'Overview'),
          const Tab(text: 'Trail'),
          Tab(
            child: Row(
              children: [
                const Text('PTPs'),
                if (ptpCount > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: AppColors.ptpContainer,
                      borderRadius: BorderRadius.circular(AppRadius.full),
                    ),
                    child: Text(
                      '$ptpCount',
                      style: AppType.labelSm.copyWith(
                        color: AppColors.accent,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Tab(text: 'Documents'),
        ],
      ),
    );
  }
}

class _RefreshWrap extends StatelessWidget {
  final Future<void> Function() onRefresh;
  final Widget child;
  const _RefreshWrap({required this.onRefresh, required this.child});

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
        children: [child],
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  final Customer customer;
  const _ProfileCard({required this.customer});

  @override
  Widget build(BuildContext context) {
    final bucketLabel = [
      if ((customer.bucket ?? '').isNotEmpty) customer.bucket!,
      if (customer.dpd != null) '${customer.dpd} DPD',
    ].join(' · ');

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        boxShadow: const [AppShadows.card],
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: AppColors.surfaceContainer,
            child: Text(
              _initials(customer.customerName),
              style: AppType.titleMd.copyWith(color: AppColors.primary),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(customer.customerName, style: AppType.headlineSm, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(
                  [
                    customer.loanNumber,
                    if (customer.companyName.isNotEmpty) customer.companyName,
                  ].join(' · '),
                  style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (customer.status.toLowerCase() == 'active')
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.secondaryContainer,
                    borderRadius: BorderRadius.circular(AppRadius.full),
                  ),
                  child: Text(
                    'Active',
                    style: AppType.labelSm.copyWith(
                      color: AppColors.onSecondaryContainer,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0,
                    ),
                  ),
                ),
              if (bucketLabel.isNotEmpty) ...[
                const SizedBox(height: 4),
                AppStatusChip.bucket(bucketLabel),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _OverviewTab extends StatelessWidget {
  final Customer customer;
  final Future<void> Function() onRefresh;
  final VoidCallback onCall;
  final VoidCallback? onWhatsApp;
  final VoidCallback onPtp;
  final VoidCallback onActions;
  final VoidCallback onNavigate;

  const _OverviewTab({
    required this.customer,
    required this.onRefresh,
    required this.onCall,
    required this.onWhatsApp,
    required this.onPtp,
    required this.onActions,
    required this.onNavigate,
  });

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
        children: [
          _OverdueTile(customer: customer),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _QuickAction(
                  icon: Icons.call_outlined,
                  label: 'Call',
                  color: AppColors.primary,
                  onTap: customer.mobileNumber.isNotEmpty ? onCall : null,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: _QuickAction(
                  icon: Icons.chat,
                  label: 'WhatsApp',
                  color: AppColors.secondary,
                  onTap: onWhatsApp,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: _QuickAction(
                  icon: Icons.event_available_outlined,
                  label: 'PTP',
                  color: AppColors.accent,
                  onTap: onPtp,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: _QuickAction(
                  icon: Icons.more_horiz,
                  label: 'More',
                  color: AppColors.onSurface,
                  onTap: onActions,
                ),
              ),
            ],
          ),
          if (customer.normalizedPending) ...[
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.info.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(color: AppColors.info.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline, size: 16, color: AppColors.info),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Normalized this month, pending lender confirmation. The lender\'s bucket stays authoritative until their next file confirms it.',
                      style: AppType.bodyMd.copyWith(color: AppColors.info),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (customer.ptpDate != null) ...[
            const SizedBox(height: AppSpacing.md),
            _ActivePtpCard(customer: customer, onReschedule: onPtp),
          ],
          const SizedBox(height: AppSpacing.md),
          _DossierCard(customer: customer, onCall: onCall, onWhatsApp: onWhatsApp, onNavigate: onNavigate),
          if (customer.lastRemark != null) ...[
            const SizedBox(height: AppSpacing.md),
            _LastDispositionCard(customer: customer),
          ],
        ],
      ),
    );
  }
}

class _OverdueTile extends StatelessWidget {
  final Customer customer;
  const _OverdueTile({required this.customer});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                'TOTAL OVERDUE',
                style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0.8),
              ),
              const Spacer(),
              if (customer.dpd != null)
                Text(
                  'Overdue by ${customer.dpd} days',
                  style: AppType.labelSm.copyWith(color: AppColors.error, fontWeight: FontWeight.w600, letterSpacing: 0),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(_rupee(customer.dueAmount), style: AppType.numeralLg.copyWith(color: AppColors.primary)),
              const Spacer(),
              if (customer.product != null)
                Text(
                  customer.product!,
                  style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
                ),
            ],
          ),
          if (customer.pos != null || customer.emi != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  if (customer.pos != null)
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          text: 'POS: ',
                          style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
                          children: [
                            TextSpan(
                              text: money.lakh(customer.pos),
                              style: AppType.labelSm.copyWith(color: AppColors.onSurface, fontWeight: FontWeight.w700, letterSpacing: 0),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (customer.emi != null)
                    Text.rich(
                      TextSpan(
                        text: 'EMI: ',
                        style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
                        children: [
                          TextSpan(
                            text: _rupee(customer.emi),
                            style: AppType.labelSm.copyWith(color: AppColors.onSurface, fontWeight: FontWeight.w700, letterSpacing: 0),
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
    );
  }
}

class _QuickAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const _QuickAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: SizedBox(
          height: AppDimens.tapTarget,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: onTap == null ? AppColors.textTertiary : color),
              Text(
                label,
                style: AppType.labelSm.copyWith(
                  color: onTap == null ? AppColors.textTertiary : color,
                  letterSpacing: 0,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActivePtpCard extends StatelessWidget {
  final Customer customer;
  final VoidCallback onReschedule;
  const _ActivePtpCard({required this.customer, required this.onReschedule});

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    final onRoute = !customer.ptpDate!.isBefore(todayDate) &&
        customer.ptpDate!.isBefore(todayDate.add(const Duration(days: 1)));

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        boxShadow: const [AppShadows.card],
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.event_available, size: 20, color: AppColors.accent),
              const SizedBox(width: AppSpacing.xs),
              Expanded(child: Text('Active PTP', style: AppType.headlineSm)),
              if (onRoute)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.ptpContainer,
                    borderRadius: BorderRadius.circular(AppRadius.full),
                  ),
                  child: Text(
                    "Today's route",
                    style: AppType.labelSm.copyWith(color: AppColors.accent, letterSpacing: 0),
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
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Promised amount', style: AppType.labelSm.copyWith(letterSpacing: 0)),
                      Text(_rupee(customer.ptpAmount), style: AppType.numeralMd.copyWith(color: AppColors.primary)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('Promised date', style: AppType.labelSm.copyWith(letterSpacing: 0)),
                    Text(_ptpDate.format(customer.ptpDate!.toLocal()), style: AppType.labelLg),
                  ],
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onReschedule,
              child: Text('Reschedule', style: AppType.labelSm.copyWith(color: AppColors.accent, letterSpacing: 0)),
            ),
          ),
        ],
      ),
    );
  }
}

class _DossierCard extends StatelessWidget {
  final Customer customer;
  final VoidCallback onCall;
  final VoidCallback? onWhatsApp;
  final VoidCallback onNavigate;

  const _DossierCard({
    required this.customer,
    required this.onCall,
    required this.onWhatsApp,
    required this.onNavigate,
  });

  @override
  Widget build(BuildContext context) {
    final address = customer.address?.trim();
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
              const Icon(Icons.badge_outlined, size: 20, color: AppColors.primary),
              const SizedBox(width: AppSpacing.xs),
              Text('Borrower dossier', style: AppType.headlineSm),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.surfaceContainer,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Registered contact', style: AppType.labelSm.copyWith(letterSpacing: 0)),
                      Text(
                        customer.mobileNumber.isNotEmpty ? customer.mobileNumber : 'No number on file',
                        style: AppType.bodyMd.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                if (customer.mobileNumber.isNotEmpty) ...[
                  _RoundIcon(icon: Icons.call_outlined, onTap: onCall),
                  if (onWhatsApp != null) ...[
                    const SizedBox(width: AppSpacing.xs),
                    _RoundIcon(icon: Icons.chat, onTap: onWhatsApp!, tint: AppColors.secondaryContainer, iconColor: AppColors.onSecondaryContainer),
                  ],
                ],
              ],
            ),
          ),
          if (address != null && address.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.surfaceContainer,
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.home_outlined, size: 14, color: AppColors.primary),
                      const SizedBox(width: 4),
                      Text('Field residence', style: AppType.labelSm.copyWith(letterSpacing: 0)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(address, style: AppType.bodyMd),
                  const SizedBox(height: AppSpacing.sm),
                  SizedBox(
                    width: double.infinity,
                    height: AppDimens.tapTarget,
                    child: ElevatedButton.icon(
                      onPressed: onNavigate,
                      icon: const Icon(Icons.directions, size: 18),
                      label: const Text('Start navigation'),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (customer.customFields.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            for (final e in customer.customFields.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 120,
                      child: Text(
                        _formatFieldLabel(e.key),
                        style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
                      ),
                    ),
                    Expanded(
                      child: Text(e.value?.toString() ?? '—', style: AppType.bodyMd),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _LastDispositionCard extends StatelessWidget {
  final Customer customer;
  const _LastDispositionCard({required this.customer});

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
              const Icon(Icons.history_edu, size: 20, color: AppColors.primary),
              const SizedBox(width: AppSpacing.xs),
              Text('Last disposition', style: AppType.headlineSm),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (customer.lastResultCode != null || customer.lastCallAt != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                [
                  if (customer.lastResultCode != null) customer.lastResultCode!,
                  if (customer.lastCallAt != null) _when.format(customer.lastCallAt!.toLocal()),
                ].join(' · '),
                style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
              ),
            ),
          Text(customer.lastRemark!, style: AppType.bodyMd),
        ],
      ),
    );
  }
}

class _PtpTab extends ConsumerWidget {
  final String customerId;
  const _PtpTab({required this.customerId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ptps = ref.watch(ptpListProvider(customerId));
    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(ptpListProvider(customerId)),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => showPtpFormSheet(context, ref, customerId: customerId),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('New PTP'),
            ),
          ),
          ptps.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => AppInlineErrorNote(
              message: 'Could not load PTPs: ${friendlyError(e)}',
              onRetry: () => ref.invalidate(ptpListProvider(customerId)),
            ),
            data: (list) {
              if (list.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text('No PTPs for this customer yet.', textAlign: TextAlign.center),
                );
              }
              return Column(
                children: [
                  for (final ptp in list) ...[
                    _PtpRow(ptp: ptp, customerId: customerId),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PtpRow extends ConsumerWidget {
  final Map<String, dynamic> ptp;
  final String customerId;
  const _PtpRow({required this.ptp, required this.customerId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ptp['status'] as String? ?? 'pending';
    final amount = parseDouble(ptp['amount']);
    final promised = ptp['promised_date'] != null ? DateTime.tryParse(ptp['promised_date'] as String) : null;
    final color = switch (status) {
      'kept' => AppColors.success,
      'broken' => AppColors.error,
      _ => AppColors.accent,
    };
    return Material(
      color: AppColors.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(AppRadius.xl),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        onTap: status == 'pending'
            ? () => showPtpFormSheet(context, ref, customerId: customerId, existing: ptp)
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
                  style: AppType.labelSm.copyWith(color: color, fontWeight: FontWeight.w700, letterSpacing: 0.4),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_rupee(amount), style: AppType.numeralMd),
                    if (promised != null)
                      Text(
                        _ptpDate.format(promised),
                        style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
                      ),
                    if (ptp['mode'] != null)
                      Text('Mode: ${ptp['mode']}', style: AppType.labelSm.copyWith(letterSpacing: 0)),
                  ],
                ),
              ),
              if (status == 'pending') const Icon(Icons.chevron_right, color: AppColors.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final Color? tint;
  final Color? iconColor;

  const _RoundIcon({required this.icon, required this.onTap, this.tint, this.iconColor});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: tint ?? AppColors.surfaceContainerLowest,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, size: 20, color: iconColor ?? AppColors.primary),
        ),
      ),
    );
  }
}

class _SheetAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _SheetAction({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Material(
        color: AppColors.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: SizedBox(
            height: AppDimens.tapTarget,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: AppColors.primary),
                  const SizedBox(width: AppSpacing.md),
                  Text(label, style: AppType.labelMd.copyWith(color: AppColors.primary, letterSpacing: 0)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
