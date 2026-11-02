import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Standard text input. Label sits above the field (not a floating
/// placeholder) so it stays readable outdoors at 14px.
class AppFormField extends StatelessWidget {
  final String label;
  final String? hint;
  final String? helper;
  final TextEditingController? controller;
  final String? initialValue;
  final String? Function(String?)? validator;
  final void Function(String?)? onChanged;
  final TextInputType? keyboardType;
  final bool obscureText;
  final int maxLines;
  final bool enabled;
  final Widget? suffixIcon;
  final Widget? prefixIcon;

  const AppFormField({
    super.key,
    required this.label,
    this.hint,
    this.helper,
    this.controller,
    this.initialValue,
    this.validator,
    this.onChanged,
    this.keyboardType,
    this.obscureText = false,
    this.maxLines = 1,
    this.enabled = true,
    this.suffixIcon,
    this.prefixIcon,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppType.labelLg),
        const SizedBox(height: AppSpacing.xs),
        TextFormField(
          controller: controller,
          initialValue: controller == null ? initialValue : null,
          validator: validator,
          onChanged: onChanged,
          keyboardType: keyboardType,
          obscureText: obscureText,
          maxLines: obscureText ? 1 : maxLines,
          enabled: enabled,
          style: AppType.bodyLg,
          decoration: InputDecoration(
            hintText: hint,
            helperText: helper,
            helperStyle: AppType.bodyMd.copyWith(color: AppColors.textSecondary),
            filled: true,
            fillColor: AppColors.surfaceContainerLow,
            suffixIcon: suffixIcon,
            prefixIcon: prefixIcon,
          ),
        ),
      ],
    );
  }
}
