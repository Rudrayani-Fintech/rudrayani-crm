import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Grabber at the top of every bottom sheet.
class AppSheetHandle extends StatelessWidget {
  const AppSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: AppColors.outlineVariant,
          borderRadius: BorderRadius.circular(AppRadius.full),
        ),
      ),
    );
  }
}
