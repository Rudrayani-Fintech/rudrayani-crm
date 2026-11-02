import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Pill for bucket / PTP / SMA labels. Micro-type is the one place 11–12px
/// is allowed; everything else stays at 14px+.
class AppStatusChip extends StatelessWidget {
  final String label;
  final Color background;
  final Color foreground;

  const AppStatusChip({
    super.key,
    required this.label,
    required this.background,
    required this.foreground,
  });

  factory AppStatusChip.bucket(String? bucket) {
    final raw = (bucket ?? '').trim();
    final key = raw.toUpperCase();
    if (key.contains('3') || key.contains('NPA') || key.contains('LOSS')) {
      return AppStatusChip(label: raw.isEmpty ? 'Bucket' : raw, background: AppColors.bucket3Fill, foreground: AppColors.bucket3Text);
    }
    if (key.contains('2')) {
      return AppStatusChip(label: raw.isEmpty ? 'Bucket 2' : raw, background: AppColors.bucket2Fill, foreground: AppColors.bucket2Text);
    }
    if (key.contains('1') || key.contains('SMA-1') || key.contains('SMA1')) {
      return AppStatusChip(label: raw.isEmpty ? 'Bucket 1' : raw, background: AppColors.bucket1Fill, foreground: AppColors.bucket1Text);
    }
    return AppStatusChip(
      label: raw.isEmpty ? 'SMA-0' : raw,
      background: AppColors.bucketSmaFill,
      foreground: AppColors.bucketSmaText,
    );
  }

  factory AppStatusChip.ptp(String label) => AppStatusChip(
        label: label,
        background: AppColors.ptpContainer,
        foreground: AppColors.accent,
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      child: Text(
        label,
        style: AppType.labelSm.copyWith(
          color: foreground,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}
