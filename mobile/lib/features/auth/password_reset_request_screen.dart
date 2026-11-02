import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/ui.dart';
import '../../core/utils/friendly_error.dart';

/// Same 8-15 digit range the backend accepts (X6: mobile previously demanded
/// exactly 10). Shared with login_screen.dart's own phone field.
final phoneDigitsRegExp = RegExp(r'^\d{8,15}$');

/// Status check (S2) -- unauthenticated by design (A4: this exists precisely
/// because the user cannot log in), so it goes through `apiClientProvider`'s
/// plain Dio directly, same as login itself.
Future<String?> fetchResetRequestStatus(WidgetRef ref, String phone) async {
  try {
    final res = await ref
        .read(apiClientProvider)
        .get<Map<String, dynamic>>('/auth/password-reset-request', query: {'phone': phone});
    return res.data?['status'] as String?;
  } catch (_) {
    return null;
  }
}

/// Mobile password recovery (A4): a free-text request to an admin/manager,
/// not a self-service reset -- there's no SMS gateway (A2). Deliberately
/// gives an identical response regardless of whether the phone exists
/// server-side, so this screen can never be used to enumerate accounts.
class PasswordResetRequestScreen extends ConsumerStatefulWidget {
  const PasswordResetRequestScreen({super.key});

  @override
  ConsumerState<PasswordResetRequestScreen> createState() => _PasswordResetRequestScreenState();
}

class _PasswordResetRequestScreenState extends ConsumerState<PasswordResetRequestScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneCtrl = TextEditingController();
  final _messageCtrl = TextEditingController();
  bool _loading = false;
  bool _submitted = false;
  String? _status;
  String? _error;

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _messageCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(apiClientProvider).post(
        '/auth/password-reset-request',
        data: {'phone': _phoneCtrl.text.trim(), 'message': _messageCtrl.text.trim()},
      );
      final status = await fetchResetRequestStatus(ref, _phoneCtrl.text.trim());
      if (mounted) setState(() { _submitted = true; _status = status ?? 'pending'; });
    } on DioException catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _statusLine(String status) => switch (status) {
        'pending' => 'Request sent — waiting on your manager.',
        'resolved' => 'Your manager has reset your password — try logging in.',
        'rejected' => 'Your request was not approved. Contact your manager directly.',
        _ => 'Request sent.',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xs, AppSpacing.lg, 0),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    tooltip: 'Back',
                    onPressed: () => context.go('/login'),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'RUDRAYANI CRM',
                          style: AppType.labelSm.copyWith(
                            color: AppColors.secondary,
                            letterSpacing: 1.2,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text('Forgot Password', style: AppType.headlineSm),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(AppRadius.xl),
                          boxShadow: const [AppShadows.card],
                        ),
                        child: const Icon(Icons.lock_reset, color: AppColors.onPrimary, size: 28),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'Ask your manager to reset it',
                      textAlign: TextAlign.center,
                      style: AppType.titleMd,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Enter your phone number and a short note. Your branch manager (or agency admin) will reset your password and let you know.',
                      textAlign: TextAlign.center,
                      style: AppType.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    if (_submitted)
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              decoration: BoxDecoration(
                                color: AppColors.successContainer,
                                borderRadius: BorderRadius.circular(AppRadius.lg),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.check_circle, color: AppColors.successStrong, size: 20),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(
                                    child: Text(
                                      _statusLine(_status ?? 'pending'),
                                      style: AppType.bodyMd.copyWith(color: AppColors.successStrong),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            AppPrimaryButton(
                              label: 'Back to log in',
                              icon: Icons.login,
                              onPressed: () => context.go('/login'),
                            ),
                          ],
                        ),
                      )
                    else
                      AppCard(
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              AppFormField(
                                label: 'Phone number',
                                hint: '9820144819',
                                controller: _phoneCtrl,
                                keyboardType: TextInputType.phone,
                                prefixIcon: const Icon(Icons.phone_outlined),
                                validator: (v) {
                                  final value = v?.trim() ?? '';
                                  if (value.isEmpty) return 'Required';
                                  if (!phoneDigitsRegExp.hasMatch(value)) return 'Enter a valid phone number';
                                  return null;
                                },
                              ),
                              const SizedBox(height: AppSpacing.md),
                              AppFormField(
                                label: 'Message',
                                hint: 'Forgot my password, please reset it',
                                controller: _messageCtrl,
                                maxLines: 3,
                                validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                              ),
                              if (_error != null) ...[
                                const SizedBox(height: AppSpacing.md),
                                Text(_error!, style: AppType.bodyMd.copyWith(color: AppColors.error)),
                              ],
                              const SizedBox(height: AppSpacing.lg),
                              AppPrimaryButton(
                                label: 'Send request',
                                icon: Icons.send,
                                loading: _loading,
                                onPressed: _loading ? null : _submit,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
