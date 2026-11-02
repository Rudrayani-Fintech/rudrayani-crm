import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/offline/connectivity_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/ui.dart';
import 'password_reset_request_screen.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _loading = false;
  bool _obscure = true;
  String? _error;
  String? _resetStatus;
  Timer? _statusDebounce;

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _passCtrl.dispose();
    _statusDebounce?.cancel();
    super.dispose();
  }

  void _onPhoneChanged(String value) {
    _statusDebounce?.cancel();
    final phone = value.trim();
    if (!phoneDigitsRegExp.hasMatch(phone)) {
      setState(() => _resetStatus = null);
      return;
    }
    _statusDebounce = Timer(const Duration(milliseconds: 500), () async {
      final status = await fetchResetRequestStatus(ref, phone);
      if (mounted && _phoneCtrl.text.trim() == phone) setState(() => _resetStatus = status);
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).login(_phoneCtrl.text.trim(), _passCtrl.text);
      if (mounted) context.go('/home');
    } catch (e) {
      String msg = 'Could not log in. Check the number and password.';
      if (e is DioException) {
        if (e.response?.statusCode == 401) {
          msg = 'Wrong phone number or password. Try again.';
        } else if (e.response?.statusCode == 423) {
          msg = 'Account locked. Ask your manager to unlock it.';
        } else if (e.type == DioExceptionType.connectionError ||
            e.type == DioExceptionType.connectionTimeout) {
          msg = 'No internet. Check your connection and try again.';
        } else if (e.response?.data is Map &&
            (e.response!.data['error'] as String?) != null) {
          msg = e.response!.data['error'] as String;
        }
      }
      setState(() => _error = msg);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _statusLine(String status) => switch (status) {
        'pending' => 'Reset request sent — waiting on your manager.',
        'resolved' => 'Your manager reset the password. Try logging in.',
        'rejected' => 'Your reset request was not approved.',
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    final offline = ref.watch(isOfflineProvider).valueOrNull ?? false;

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: offline ? AppColors.warning : AppColors.success,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    offline ? 'Offline' : 'Online',
                    style: AppType.labelSm.copyWith(
                      color: AppColors.onSurfaceVariant,
                      letterSpacing: 0.2,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.xl),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: AppSpacing.sm),
                      Center(
                        child: Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(AppRadius.xl),
                            boxShadow: const [AppShadows.card],
                          ),
                          child: const Icon(Icons.shield_outlined, color: AppColors.onPrimary, size: 28),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'RUDRAYANI CRM',
                        textAlign: TextAlign.center,
                        style: AppType.headlineMd.copyWith(letterSpacing: -0.4),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Field collection',
                        textAlign: TextAlign.center,
                        style: AppType.labelSm.copyWith(color: AppColors.outline, letterSpacing: 0.4),
                      ),
                      const SizedBox(height: AppSpacing.xl),
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceContainerLowest,
                          borderRadius: BorderRadius.circular(AppRadius.xl),
                          boxShadow: const [AppShadows.card],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _FilledField(
                              label: 'PHONE NUMBER',
                              hint: '9820144819',
                              controller: _phoneCtrl,
                              keyboardType: TextInputType.phone,
                              prefix: Icons.badge_outlined,
                              onChanged: _onPhoneChanged,
                              validator: (v) {
                                final value = v?.trim() ?? '';
                                if (value.isEmpty) return 'Required';
                                if (!phoneDigitsRegExp.hasMatch(value)) {
                                  return 'Enter a valid phone number';
                                }
                                return null;
                              },
                            ),
                            if (_resetStatus != null) ...[
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                _statusLine(_resetStatus!),
                                style: AppType.bodyMd.copyWith(color: AppColors.warningStrong),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.lg),
                            _FilledField(
                              label: 'PASSWORD',
                              controller: _passCtrl,
                              obscureText: _obscure,
                              prefix: Icons.dialpad_outlined,
                              suffix: IconButton(
                                icon: Icon(
                                  _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                  color: AppColors.outline,
                                ),
                                onPressed: () => setState(() => _obscure = !_obscure),
                              ),
                              validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: AppSpacing.md),
                              Text(
                                _error!,
                                style: AppType.bodyMd.copyWith(color: AppColors.error),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.lg),
                            AppPrimaryButton(
                              label: 'Log in',
                              icon: Icons.login,
                              loading: _loading,
                              onPressed: _loading ? null : _submit,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton(
                                onPressed: () => context.push('/password-reset-request'),
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.outline,
                                  padding: EdgeInsets.zero,
                                  minimumSize: const Size(0, 40),
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(
                                  'Forgot password?',
                                  style: AppType.labelSm.copyWith(
                                    color: AppColors.outline,
                                    letterSpacing: 0,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// HTML mock filled input: label above, 48px field, wash fill, no outline.
class _FilledField extends StatelessWidget {
  final String label;
  final String? hint;
  final TextEditingController controller;
  final TextInputType? keyboardType;
  final bool obscureText;
  final IconData prefix;
  final Widget? suffix;
  final void Function(String)? onChanged;
  final String? Function(String?)? validator;

  const _FilledField({
    required this.label,
    required this.controller,
    required this.prefix,
    this.hint,
    this.keyboardType,
    this.obscureText = false,
    this.suffix,
    this.onChanged,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppType.labelMd.copyWith(color: AppColors.onSurfaceVariant),
        ),
        const SizedBox(height: AppSpacing.xs),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          obscureText: obscureText,
          onChanged: onChanged,
          validator: validator,
          style: AppType.bodyLg,
          decoration: InputDecoration(
            hintText: hint,
            filled: true,
            fillColor: AppColors.surfaceContainerLow,
            prefixIcon: Icon(prefix, color: AppColors.outline, size: 20),
            suffixIcon: suffix,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              borderSide: const BorderSide(color: AppColors.brand, width: 2),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              borderSide: const BorderSide(color: AppColors.error),
            ),
          ),
        ),
      ],
    );
  }
}
