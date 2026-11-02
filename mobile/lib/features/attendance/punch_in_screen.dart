import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/tracking/attendance_provider.dart';
import '../../core/tracking/tracking_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/ui.dart';

final _clock = DateFormat('h:mm a');
final _day = DateFormat('EEEE, d MMM');

class PunchInScreen extends ConsumerStatefulWidget {
  const PunchInScreen({super.key});

  @override
  ConsumerState<PunchInScreen> createState() => _PunchInScreenState();
}

class _PunchInScreenState extends ConsumerState<PunchInScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(attendanceProvider.notifier).init());
  }

  @override
  Widget build(BuildContext context) {
    final att = ref.watch(attendanceProvider);
    final notifier = ref.read(attendanceProvider.notifier);
    final now = DateTime.now();

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xl),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'RUDRAYANI CRM',
                  style: AppType.labelSm.copyWith(
                    color: AppColors.secondary,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Start your day', style: AppType.headlineMd),
              ),
              const Spacer(),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.xl),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(AppRadius.xxl),
                  boxShadow: const [AppShadows.card],
                ),
                child: Column(
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: AppColors.secondary.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.location_on, size: 36, color: AppColors.secondaryContainer),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      _clock.format(now),
                      style: AppType.headlineLg.copyWith(color: AppColors.onPrimary),
                    ),
                    Text(
                      _day.format(now),
                      style: AppType.labelMd.copyWith(color: AppColors.inversePrimary, letterSpacing: 0.4),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'Punch in to start your shift. Location stays on while you are on duty so your manager can see you are in the field.',
                      textAlign: TextAlign.center,
                      style: AppType.bodyMd.copyWith(color: AppColors.onPrimaryContainer),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (att.error != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.errorContainer,
                    borderRadius: BorderRadius.circular(AppRadius.xl),
                  ),
                  child: Text(
                    att.error!,
                    style: AppType.bodyMd.copyWith(color: AppColors.onErrorContainer),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                if (att.needsAppSettings) ...[
                  Text(
                    'On the next screen: Permissions → Location → Allow all the time.',
                    style: AppType.bodyMd.copyWith(color: AppColors.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  AppSecondaryButton(
                    label: 'Open Settings',
                    icon: Icons.settings_outlined,
                    onPressed: TrackingService.openAppSettings,
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (att.needsBatteryAction) ...[
                  AppSecondaryButton(
                    label: 'Disable Battery Optimization',
                    icon: Icons.battery_saver_outlined,
                    onPressed: () async {
                      await TrackingService.requestIgnoreBatteryOptimization();
                      if (context.mounted) notifier.punchIn();
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
              ],
              AppPrimaryButton(
                label: 'Punch In',
                icon: Icons.login,
                loading: att.busy,
                onPressed: att.busy ? null : () => notifier.punchIn(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
