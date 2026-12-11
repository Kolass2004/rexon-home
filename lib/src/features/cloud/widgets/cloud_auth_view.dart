import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/cloud/providers/cloud_provider.dart';

class CloudAuthView extends ConsumerStatefulWidget {
  const CloudAuthView({super.key});

  @override
  ConsumerState<CloudAuthView> createState() => _CloudAuthViewState();
}

class _CloudAuthViewState extends ConsumerState<CloudAuthView> {
  bool _useApiKey = false;
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _apiKeyCtrl = TextEditingController();
  bool _obscurePass = true;
  String? _error;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _apiKeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _error = null);

    try {
      final notifier = ref.read(cloudProvider.notifier);
      if (_useApiKey) {
        await notifier.signInWithApiKey(_apiKeyCtrl.text);
      } else {
        await notifier.signInWithCredentials(
          email: _emailCtrl.text.trim(),
          password: _passCtrl.text,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cloudState = ref.watch(cloudProvider);
    final settings = ref.watch(settingsProvider);
    final rx = context.rx;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: OneUiCard(
            radius: 26,
            padding: const EdgeInsets.all(22),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: rx.accentSoft,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(Icons.cloud_done_rounded,
                            color: rx.accent, size: 24),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Connect Rexon Cloud',
                              style: AppTheme.headerStyle(
                                fontSize: 19,
                                color: rx.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              settings.normalizedCloudUrl,
                              style: TextStyle(
                                fontSize: 12,
                                color: rx.textSecondary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: rx.card,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _useApiKey = false;
                              _error = null;
                            }),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              decoration: BoxDecoration(
                                color: !_useApiKey
                                    ? rx.accent
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                'Account Login',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: !_useApiKey
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: !_useApiKey
                                      ? rx.onAccent
                                      : rx.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _useApiKey = true;
                              _error = null;
                            }),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              decoration: BoxDecoration(
                                color:
                                    _useApiKey ? rx.accent : Colors.transparent,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                'API Key',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: _useApiKey
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: _useApiKey
                                      ? rx.onAccent
                                      : rx.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  if (_error != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: rx.danger.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                            color: rx.danger.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        _error!,
                        style: TextStyle(color: rx.danger, fontSize: 13),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  if (_useApiKey)
                    TextFormField(
                      controller: _apiKeyCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Rexon Cloud API Key',
                        hintText: 'rc_live_...',
                        prefixIcon: Icon(Icons.vpn_key_rounded),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Enter your rc_live_... API key'
                          : null,
                    )
                  else ...[
                    TextFormField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        hintText: 'you@rexonspace.in',
                        prefixIcon: Icon(Icons.email_outlined),
                      ),
                      validator: (v) => (v == null || !v.contains('@'))
                          ? 'Enter a valid email'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _passCtrl,
                      obscureText: _obscurePass,
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePass
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 20,
                          ),
                          onPressed: () =>
                              setState(() => _obscurePass = !_obscurePass),
                        ),
                      ),
                      validator: (v) => (v == null || v.isEmpty)
                          ? 'Enter your password'
                          : null,
                    ),
                  ],

                  const SizedBox(height: 20),
                  ElevatedButton(
                    onPressed: cloudState.isLoading ? null : _submit,
                    child: cloudState.isLoading
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: rx.onAccent),
                          )
                        : Text(
                            _useApiKey ? 'Connect with API Key' : 'Sign In',
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
