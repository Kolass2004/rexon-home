import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/cloud/models/cloud_models.dart';
import 'package:rexon_home/src/features/cloud/providers/cloud_provider.dart';

class ApiKeysSheet extends ConsumerStatefulWidget {
  const ApiKeysSheet({super.key});

  @override
  ConsumerState<ApiKeysSheet> createState() => _ApiKeysSheetState();
}

class _ApiKeysSheetState extends ConsumerState<ApiKeysSheet> {
  final _nameCtrl = TextEditingController();
  final _daysCtrl = TextEditingController();
  List<CloudApiKeyItem> _keys = [];
  bool _loading = true;
  bool _creating = false;
  String? _newRawKey;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadKeys();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _daysCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadKeys() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await ref.read(cloudProvider.notifier).listApiKeys();
      if (mounted) {
        setState(() {
          _keys = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _createKey() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;

    setState(() {
      _creating = true;
      _error = null;
      _newRawKey = null;
    });

    try {
      final days = int.tryParse(_daysCtrl.text.trim());
      final created = await ref.read(cloudProvider.notifier).createApiKey(
            name: name,
            expiresInDays: (days != null && days > 0) ? days : null,
          );
      if (mounted) {
        setState(() {
          _newRawKey = created.rawKey;
          _keys = [created.key, ..._keys];
          _nameCtrl.clear();
          _daysCtrl.clear();
          _creating = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _creating = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Container(
      height: MediaQuery.of(context).size.height * 0.80,
      decoration: BoxDecoration(
        color: rx.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: rx.border)),
      ),
      child: Column(
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 12),
              decoration: BoxDecoration(
                color: rx.textMuted.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: rx.accentSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.vpn_key_rounded, color: rx.accent, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Rexon Cloud API Keys',
                    style: AppTheme.headerStyle(
                      fontSize: 18,
                      color: rx.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: rx.textSecondary),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: rx.border),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Key name (e.g. Android)',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _daysCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(hintText: 'Days (opt)'),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _creating ? null : _createKey,
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(0, 46),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  child: _creating
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: rx.onAccent),
                        )
                      : const Text('Add'),
                ),
              ],
            ),
          ),
          if (_newRawKey != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: rx.success.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: rx.success.withValues(alpha: 0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Copy this key now — it will not be shown again:',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: rx.success,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            _newRawKey!,
                            style: TextStyle(
                              fontFamily: AppTheme.monoFont,
                              fontSize: 12,
                              color: rx.textPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.copy_rounded,
                              size: 19, color: rx.success),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: _newRawKey!));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('API key copied')),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(_error!,
                  style: TextStyle(color: rx.danger, fontSize: 12.5)),
            ),
          Expanded(
            child: _loading
                ? Center(child: CircularProgressIndicator(color: rx.accent))
                : _keys.isEmpty
                    ? Center(
                        child: Text(
                          'No API keys created yet.',
                          style: TextStyle(color: rx.textMuted, fontSize: 13.5),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                        itemCount: _keys.length,
                        itemBuilder: (context, index) {
                          final k = _keys[index];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: OneUiCard(
                              radius: 20,
                              color: rx.card,
                              child: ListTile(
                                title: Text(
                                  k.name,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14.5,
                                    color: rx.textPrimary,
                                  ),
                                ),
                                subtitle: Text(
                                  '${k.keyPrefix}••• • Created ${Formatters.formatIsoDate(k.createdAt)}',
                                  style: TextStyle(
                                      fontSize: 12, color: rx.textSecondary),
                                ),
                                trailing: IconButton(
                                  icon: Icon(Icons.delete_outline_rounded,
                                      color: rx.danger, size: 20),
                                  onPressed: () async {
                                    await ref
                                        .read(cloudProvider.notifier)
                                        .revokeApiKey(k.id);
                                    setState(() =>
                                        _keys.removeWhere((e) => e.id == k.id));
                                  },
                                ),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
