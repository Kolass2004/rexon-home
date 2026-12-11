import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/sftp/models/connection_config.dart';
import 'package:rexon_home/src/features/sftp/providers/sftp_provider.dart';

class ConnectionDialog extends ConsumerStatefulWidget {
  final String? initialHost;
  final String? initialLabel;
  final VoidCallback onConnected;

  const ConnectionDialog({
    super.key,
    this.initialHost,
    this.initialLabel,
    required this.onConnected,
  });

  @override
  ConsumerState<ConnectionDialog> createState() => _ConnectionDialogState();
}

class _ConnectionDialogState extends ConsumerState<ConnectionDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _hostController;
  final _portController = TextEditingController(text: '22');
  final _userController = TextEditingController(text: 'root');
  final _passController = TextEditingController();
  late final TextEditingController _labelController;
  bool _saveCredential = true;
  bool _isConnecting = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _hostController = TextEditingController(text: widget.initialHost ?? '');
    _labelController = TextEditingController(text: widget.initialLabel ?? '');
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    _userController.dispose();
    _passController.dispose();
    _labelController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isConnecting = true;
      _errorMsg = null;
    });

    final host = _hostController.text.trim();
    final port = int.tryParse(_portController.text.trim()) ?? 22;
    final username = _userController.text.trim();
    final password = _passController.text;
    final label = _labelController.text.trim();

    final res = await ref.read(sftpProvider.notifier).connect(
          host: host,
          port: port,
          username: username,
          password: password,
        );

    if (mounted) {
      setState(() => _isConnecting = false);
      if (res.success) {
        if (_saveCredential) {
          final config = ConnectionConfig(
            id: '${host}_$username',
            label: label.isNotEmpty ? label : '$username@$host',
            host: host,
            port: port,
            username: username,
            password: password,
          );
          await CredentialStorage.saveConnection(config);
        }
        if (mounted && context.mounted) {
          Navigator.of(context).pop();
        }
        widget.onConnected();
      } else {
        setState(() => _errorMsg = res.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return AlertDialog(
      title: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: rx.accentSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.key_rounded, color: rx.accent, size: 20),
          ),
          const SizedBox(width: 12),
          Text('Connect to SFTP',
              style: AppTheme.headerStyle(fontSize: 18, color: rx.textPrimary)),
        ],
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_errorMsg != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: rx.danger.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                    border:
                        Border.all(color: rx.danger.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline_rounded,
                          color: rx.danger, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _errorMsg!,
                          style: TextStyle(color: rx.danger, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              TextFormField(
                controller: _hostController,
                decoration: const InputDecoration(
                  labelText: 'Host / IP address',
                  hintText: '192.168.1.100',
                  prefixIcon: Icon(Icons.dns_rounded),
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Enter IP address or hostname'
                    : null,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      controller: _userController,
                      decoration: const InputDecoration(
                        labelText: 'Username',
                        hintText: 'root',
                        prefixIcon: Icon(Icons.person_rounded),
                      ),
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Required' : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: _portController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Port',
                        hintText: '22',
                        prefixIcon: Icon(Icons.numbers_rounded),
                      ),
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Required' : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _passController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password',
                  hintText: '••••••••',
                  prefixIcon: Icon(Icons.lock_rounded),
                ),
                validator: (v) =>
                    v == null || v.isEmpty ? 'Enter SSH password' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _labelController,
                decoration: const InputDecoration(
                  labelText: 'Label (optional)',
                  hintText: 'Home Server',
                  prefixIcon: Icon(Icons.label_outline_rounded),
                ),
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Save credentials securely',
                    style: TextStyle(fontSize: 13.5, color: rx.textPrimary)),
                value: _saveCredential,
                activeColor: rx.accent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                onChanged: (v) => setState(() => _saveCredential = v ?? true),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isConnecting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _isConnecting ? null : _submit,
          child: _isConnecting
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: rx.onAccent),
                )
              : const Text('Connect'),
        ),
      ],
    );
  }
}
