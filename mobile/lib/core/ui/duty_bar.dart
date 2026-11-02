import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Persistent duty-status bar shown at the top of every tab (§5.1):
/// on/off-duty state, the running shift timer, a punch button, the offline
/// queue's sync count, and an offline-connectivity alert.
class DutyBar extends StatelessWidget {
  final bool onDuty;
  final Duration shiftDuration;
  final DateTime? punchInAt;
  final int pendingSyncCount;
  final bool offline;
  final bool gpsOn;
  final VoidCallback onPunchPressed;

  const DutyBar({
    super.key,
    required this.onDuty,
    required this.shiftDuration,
    required this.onPunchPressed,
    this.punchInAt,
    this.pendingSyncCount = 0,
    this.offline = false,
    this.gpsOn = false,
  });

  String _since() {
    final at = punchInAt?.toLocal();
    if (at == null) {
      final h = shiftDuration.inHours;
      final m = shiftDuration.inMinutes.remainder(60);
      return '${h}h ${m}m';
    }
    final hh = at.hour.toString().padLeft(2, '0');
    final mm = at.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final parts = <String>[
      if (onDuty) 'On duty since ${_since()}' else 'Off duty',
      if (onDuty && gpsOn) 'GPS on',
      if (offline) 'Offline',
      if (pendingSyncCount > 0) '$pendingSyncCount queued',
    ];

    return ColoredBox(
      color: AppColors.primaryDark,
      child: SafeArea(
        bottom: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppDimens.dutyBar),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: onDuty ? AppColors.success : AppColors.textTertiary,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    parts.join('  ·  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.labelMd.copyWith(
                      color: AppColors.primarySurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      letterSpacing: 0,
                    ),
                  ),
                ),
                if (offline)
                  const Padding(
                    padding: EdgeInsets.only(right: AppSpacing.sm),
                    child: Icon(Icons.cloud_off, size: 16, color: AppColors.warning),
                  ),
                TextButton(
                  onPressed: onPunchPressed,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.onPrimary,
                    minimumSize: const Size(0, AppDimens.dutyBar),
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    onDuty ? 'Punch Out' : 'Punch In',
                    style: AppType.labelMd.copyWith(
                      color: AppColors.onPrimary,
                      letterSpacing: 0,
                    ),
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
