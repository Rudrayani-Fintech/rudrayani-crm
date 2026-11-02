import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/tracking/tracking_service.dart';
import '../../core/ui/ui.dart';

/// `GET /branches` is deliberately open to any authenticated user (see its
/// own comment in branches.ts -- every role needs the full list for
/// pickers), so resolving the signed-in user's own `branch_id` to a
/// readable name doesn't need a new endpoint or a wider permission.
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

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

String _roleLabel(String? designation, String? agentType) {
  final raw = (designation ?? agentType ?? '').trim();
  return switch (raw) {
    'field_agent' => 'Field executive',
    'telecaller' => 'Telecaller',
    'branch_manager' => 'Branch manager',
    'agency_admin' => 'Agency admin',
    'operations_manager' => 'Operations manager',
    '' => 'Agent',
    _ => raw.replaceAll('_', ' '),
  };
}

/// Phase 13 (S6): Account keeps name, phone, branch, and Log out -- nothing
/// else. The six admin lists, the Punch Out card (now the duty bar's job,
/// reachable from every tab since Phase 10), and every management/admin
/// section are gone.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceContainerLowest,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.xxl)),
        icon: Container(
          width: 48,
          height: 48,
          decoration: const BoxDecoration(
            color: AppColors.errorContainer,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.logout, color: AppColors.error),
        ),
        title: Text('Log out?', style: AppType.headlineSm, textAlign: TextAlign.center),
        content: Text(
          'You will need to sign in again to continue.',
          style: AppType.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: AppDimens.tapTarget,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Go back'),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: SizedBox(
                  height: AppDimens.tapTarget,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.error,
                      foregroundColor: AppColors.onError,
                    ),
                    child: Text(
                      'Log out',
                      style: AppType.labelLg.copyWith(color: AppColors.onError),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    if (ok == true) {
      // Shift stays open server-side, but the service must not outlive the
      // session's tokens -- punch out properly to close the shift.
      await TrackingService.stop();
      await ref.read(authProvider.notifier).logout();
      // ignore: use_build_context_synchronously
      if (context.mounted) context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).user;
    final branchName = ref.watch(_branchNameProvider);
    final name = (user?['full_name'] as String?)?.trim();
    final displayName = (name == null || name.isEmpty) ? 'Agent' : name;
    final phone = (user?['phone'] as String?)?.trim();
    final role = _roleLabel(
      user?['designation'] as String?,
      user?['agent_type'] as String?,
    );

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xl),
        children: [
          Text(
            'RUDRAYANI CRM',
            style: AppType.labelSm.copyWith(
              color: AppColors.secondary,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text('Account', style: AppType.headlineSm),
          const SizedBox(height: AppSpacing.lg),
          AppCard(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(AppRadius.xl),
                      ),
                      child: Text(
                        _initials(displayName),
                        style: AppType.headlineSm.copyWith(color: AppColors.onPrimary),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayName,
                            style: AppType.headlineSm,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            role,
                            style: AppType.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Row(
                            children: [
                              const Icon(Icons.apartment, size: 16, color: AppColors.primary),
                              const SizedBox(width: 4),
                              Expanded(
                                child: branchName.when(
                                  data: (name) => Text(
                                    name ?? '—',
                                    style: AppType.labelSm.copyWith(
                                      color: AppColors.onSurfaceVariant,
                                      letterSpacing: 0,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  loading: () => Text(
                                    'Loading…',
                                    style: AppType.labelSm.copyWith(
                                      color: AppColors.onSurfaceVariant,
                                      letterSpacing: 0,
                                    ),
                                  ),
                                  error: (_, _) => Text(
                                    '—',
                                    style: AppType.labelSm.copyWith(
                                      color: AppColors.onSurfaceVariant,
                                      letterSpacing: 0,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                _InfoRow(
                  icon: Icons.phone_outlined,
                  label: 'Phone',
                  value: (phone == null || phone.isEmpty) ? '—' : phone,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          SizedBox(
            height: AppDimens.tapTarget,
            width: double.infinity,
            child: FilledButton(
              onPressed: () => _confirmLogout(context, ref),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.surfaceContainer,
                foregroundColor: AppColors.error,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.logout, size: AppDimens.icon),
                  const SizedBox(width: AppSpacing.sm),
                  Text('Log out', style: AppType.labelLg.copyWith(color: AppColors.error)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: AppDimens.listRow),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppColors.primary),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: AppType.labelSm.copyWith(
                    color: AppColors.onSurfaceVariant,
                    letterSpacing: 0,
                  ),
                ),
                Text(
                  value,
                  style: AppType.labelLg,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
