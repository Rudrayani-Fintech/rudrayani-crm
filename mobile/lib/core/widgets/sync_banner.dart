import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../offline/offline_queue.dart';
import '../theme/app_theme.dart';
import '../ui/ui.dart';

const Map<String, String> _typeLabels = {
  'call_log': 'Call log',
  'payment': 'Payment',
  'field_visit': 'Field visit',
  'reminder': 'Reminder',
  'attachment': 'Document',
  'contact': 'New number/address',
};

/// Offline-queue state: how many actions are waiting to sync, and the last
/// permanent rejection if the server refused one (brief §8 offline mode).
///
/// Previously mounted only inside WorklistScreen, so an agent on any other
/// tab (customer detail, dashboards, account) had no idea payments were
/// sitting unsynced. Lives in the app shell now so it's visible everywhere,
/// and is tappable through to a list of exactly what's pending.
class SyncBanner extends ConsumerWidget {
  const SyncBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = ref.watch(offlineQueueProvider);
    if (q.pending == 0 && q.lastError == null) return const SizedBox.shrink();

    final failed = q.lastError != null;
    return Material(
      color: failed ? AppColors.errorContainer : AppColors.warningContainer,
      child: InkWell(
        onTap: () => _showPendingSheet(context, ref),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          child: Row(
            children: [
              Icon(
                failed ? Icons.error_outline : Icons.cloud_upload_outlined,
                size: 18,
                color: failed ? AppColors.errorStrong : AppColors.warningStrong,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  q.lastError ??
                      (q.syncing
                          ? 'Syncing ${q.pending} offline action(s)…'
                          : '${q.pending} action(s) waiting to sync — tap to view'),
                  style: AppType.bodyMd.copyWith(
                    color: failed ? AppColors.errorStrong : AppColors.warningStrong,
                  ),
                ),
              ),
              if (failed)
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, AppDimens.tapTarget)),
                  onPressed: () => ref.read(offlineQueueProvider.notifier).clearError(),
                  child: Text('Dismiss', style: AppType.labelLg.copyWith(color: AppColors.errorStrong)),
                )
              else if (!q.syncing)
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, AppDimens.tapTarget)),
                  onPressed: () => ref.read(offlineQueueProvider.notifier).flush(),
                  child: Text('Sync now', style: AppType.labelLg.copyWith(color: AppColors.warningStrong)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showPendingSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceContainerLowest,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (_) => const _PendingSyncSheet(),
    );
  }
}

class _PendingSyncSheet extends ConsumerWidget {
  const _PendingSyncSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = ref.watch(offlineQueueProvider);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppSheetHandle(),
            const SizedBox(height: AppSpacing.md),
            Text('Pending sync', style: AppType.headlineSm),
            Text(
              '${q.items.length} waiting',
              style: AppType.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0),
            ),
            const SizedBox(height: AppSpacing.md),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.5),
              child: q.items.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                      child: Text(
                        'Nothing pending — everything is synced.',
                        style: AppType.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: q.items.length,
                      separatorBuilder: (context, i) => const SizedBox(height: AppSpacing.sm),
                      itemBuilder: (ctx, i) {
                        final item = q.items[i];
                        return Container(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(AppRadius.lg),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                item.deadLetter ? Icons.error_outline : Icons.schedule,
                                color: item.deadLetter ? AppColors.error : AppColors.warning,
                                size: 20,
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(_typeLabels[item.type] ?? item.type, style: AppType.labelLg),
                                    Text(
                                      '${DateFormat('dd MMM, HH:mm').format(item.createdAt.toLocal())}'
                                      '${item.deadLetter ? ' · failed after ${item.retryCount} attempts' : item.retryCount > 0 ? ' · retried ${item.retryCount}x' : ''}',
                                      style: AppType.labelSm.copyWith(
                                        color: AppColors.onSurfaceVariant,
                                        letterSpacing: 0,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (item.deadLetter)
                                TextButton(
                                  style: TextButton.styleFrom(minimumSize: const Size(0, AppDimens.tapTarget)),
                                  onPressed: () => ref.read(offlineQueueProvider.notifier).discard(item.clientKey),
                                  child: Text('Discard', style: AppType.labelLg.copyWith(color: AppColors.error)),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: AppSpacing.md),
            AppPrimaryButton(
              label: q.syncing ? 'Syncing…' : 'Sync now',
              icon: Icons.sync,
              onPressed: q.syncing ? null : () => ref.read(offlineQueueProvider.notifier).flush(),
            ),
          ],
        ),
      ),
    );
  }
}
