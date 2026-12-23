import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/money.dart' as money;

/// EMI, POS and TOS: the three figures an agent needs first about a borrower,
/// so they get the largest type on every customer surface.
class AmountsStrip extends StatelessWidget {
  final double? emi;
  final double? pos;
  final double? tos;

  const AmountsStrip({super.key, required this.emi, required this.pos, required this.tos});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _tile('EMI', emi),
        const SizedBox(width: AppSpacing.sm),
        _tile('POS', pos),
        const SizedBox(width: AppSpacing.sm),
        _tile('TOS', tos),
      ],
    );
  }

  Widget _tile(String label, double? value) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.surfaceContainer,
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppType.labelMd.copyWith(color: AppColors.onSurfaceVariant, fontWeight: FontWeight.w700),
              ),
              // Scales down rather than truncating a large figure.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  money.rupees(value),
                  maxLines: 1,
                  style: AppType.numeralLg.copyWith(color: AppColors.primary, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
      );
}
