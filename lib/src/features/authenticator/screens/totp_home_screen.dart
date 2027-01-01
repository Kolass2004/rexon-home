import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/authenticator/models/totp_models.dart';
import 'package:rexon_home/src/features/authenticator/providers/totp_provider.dart';
import 'package:rexon_home/src/features/authenticator/screens/totp_qr_scanner_screen.dart';
import 'package:rexon_home/src/features/authenticator/services/device_auth_service.dart';
import 'package:rexon_home/src/features/authenticator/services/totp_engine.dart';
import 'package:rexon_home/src/features/authenticator/widgets/service_logo_avatar.dart';

class TotpHomeScreen extends ConsumerStatefulWidget {
  final bool alreadyAuthenticated;

  const TotpHomeScreen({
    super.key,
    this.alreadyAuthenticated = false,
  });

  /// Prompts device biometric / PIN / password authentication before opening
  /// [TotpHomeScreen]. Returns true if unlocked and pushed.
  static Future<bool> authenticateAndOpen(BuildContext context) async {
    final caps = await DeviceAuthService.getCapabilities();
    if (!context.mounted) return false;

    bool authenticated = false;
    if (caps.supported) {
      final result = await DeviceAuthService.authenticate(
        title: 'Rexon Authenticator',
        subtitle: 'Verify your identity to view TOTP codes',
      );
      authenticated = result.authenticated;
      if (!authenticated &&
          result.needsDeviceSecurity == false &&
          context.mounted &&
          result.errorMessage != null &&
          !result.errorMessage!.toLowerCase().contains('cancel')) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result.errorMessage!)),
        );
      }
    } else {
      authenticated = await _promptAppPasscodeFallback(context);
    }

    if (!authenticated || !context.mounted) return false;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const TotpHomeScreen(alreadyAuthenticated: true),
      ),
    );
    return true;
  }

  static Future<bool> _promptAppPasscodeFallback(BuildContext context) async {
    final hasPin = await DeviceAuthService.hasFallbackPasscode();
    if (!context.mounted) return false;
    final ctrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? error;

    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final rx = ctx.rx;
          return AlertDialog(
            title: Text(
              hasPin ? 'Enter Authenticator PIN' : 'Set Authenticator PIN',
              style: AppTheme.headerStyle(fontSize: 18, color: rx.textPrimary),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasPin
                      ? 'Your device has no system lock screen enabled. Enter your Rexon Authenticator PIN.'
                      : 'Your device has no lock screen configured. Set a local PIN to protect your TOTP vault.',
                  style: TextStyle(fontSize: 13, color: rx.textSecondary),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'PIN (min 4 digits)'),
                ),
                if (!hasPin) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: confirmCtrl,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Confirm PIN'),
                  ),
                ],
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    error!,
                    style: TextStyle(fontSize: 12, color: rx.danger),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  final pin = ctrl.text.trim();
                  if (pin.length < 4) {
                    setModalState(
                        () => error = 'Enter at least 4 characters');
                    return;
                  }
                  if (!hasPin) {
                    if (pin != confirmCtrl.text.trim()) {
                      setModalState(() => error = 'PINs do not match');
                      return;
                    }
                    await DeviceAuthService.setFallbackPasscode(pin);
                    if (ctx.mounted) Navigator.of(ctx).pop(true);
                  } else {
                    final lockedBefore = DeviceAuthService.remainingLockout();
                    if (lockedBefore != null) {
                      setModalState(() => error =
                          'Too many attempts. Try again in ${lockedBefore.inSeconds + 1}s');
                      return;
                    }
                    final valid =
                        await DeviceAuthService.verifyFallbackPasscode(pin);
                    if (valid) {
                      if (ctx.mounted) Navigator.of(ctx).pop(true);
                    } else {
                      final lockedAfter = DeviceAuthService.remainingLockout();
                      setModalState(() => error = lockedAfter != null
                          ? 'Too many attempts. Try again in ${lockedAfter.inSeconds + 1}s'
                          : 'Incorrect PIN');
                    }
                  }
                },
                child: Text(hasPin ? 'Unlock' : 'Save & Unlock'),
              ),
            ],
          );
        },
      ),
    );
    ctrl.dispose();
    confirmCtrl.dispose();
    return ok == true;
  }

  @override
  ConsumerState<TotpHomeScreen> createState() => _TotpHomeScreenState();
}

enum _TotpCategory {
  all('All'),
  cloud('Cloud & Dev'),
  gaming('Gaming'),
  social('Social'),
  finance('Finance'),
  other('Other');

  final String label;
  const _TotpCategory(this.label);

  static _TotpCategory classify(TotpAccount account) {
    final text = '${account.issuer} ${account.accountName}'.toLowerCase();
    if (text.contains('aws') ||
        text.contains('amazon web') ||
        text.contains('google cloud') ||
        text.contains('cloudflare') ||
        text.contains('github') ||
        text.contains('gitlab') ||
        text.contains('bitbucket') ||
        text.contains('azure') ||
        text.contains('docker') ||
        text.contains('heroku') ||
        text.contains('vercel') ||
        text.contains('supabase') ||
        text.contains('digitalocean') ||
        text.contains('firebase') ||
        text.contains('oracle') ||
        text.contains('npm')) {
      return _TotpCategory.cloud;
    }
    if (text.contains('epic') ||
        text.contains('fortnite') ||
        text.contains('steam') ||
        text.contains('riot') ||
        text.contains('valorant') ||
        text.contains('ubisoft') ||
        text.contains('playstation') ||
        text.contains('xbox') ||
        text.contains('nintendo') ||
        text.contains('roblox') ||
        text.contains('rockstar') ||
        text.contains('battle.net') ||
        text.contains('blizzard') ||
        text.contains('gog') ||
        text.contains('twitch') ||
        text.contains('nvidia')) {
      return _TotpCategory.gaming;
    }
    if (text.contains('discord') ||
        text.contains('twitter') ||
        text.contains('x.com') ||
        text.contains('instagram') ||
        text.contains('facebook') ||
        text.contains('linkedin') ||
        text.contains('reddit') ||
        text.contains('telegram') ||
        text.contains('whatsapp') ||
        text.contains('tiktok') ||
        text.contains('snapchat') ||
        text.contains('pinterest')) {
      return _TotpCategory.social;
    }
    if (text.contains('binance') ||
        text.contains('coinbase') ||
        text.contains('kraken') ||
        text.contains('bybit') ||
        text.contains('paypal') ||
        text.contains('stripe') ||
        text.contains('zerodha') ||
        text.contains('groww') ||
        text.contains('amazon')) {
      return _TotpCategory.finance;
    }
    return _TotpCategory.other;
  }
}

class _TotpHomeScreenState extends ConsumerState<TotpHomeScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _tickTimer;
  DateTime _now = DateTime.now().toUtc();
  bool _unlocked = false;
  bool _showSearch = false;
  _TotpCategory _selectedCategory = _TotpCategory.all;
  String _searchQuery = '';
  String? _copiedAccountId;
  Timer? _copiedResetTimer;
  Timer? _clipboardClearTimer;

  @override
  void initState() {
    super.initState();
    _unlocked = widget.alreadyAuthenticated;
    unawaited(DeviceAuthService.setSecureScreen(true));
    _tickTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (mounted) {
        setState(() => _now = DateTime.now().toUtc());
      }
    });
    Future.microtask(() async {
      if (!_unlocked) {
        await _runAuthGate();
      } else {
        await ref.read(totpProvider.notifier).unlockAndSync();
      }
    });
  }

  @override
  void dispose() {
    unawaited(DeviceAuthService.setSecureScreen(false));
    _tickTimer?.cancel();
    _copiedResetTimer?.cancel();
    _clipboardClearTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _runAuthGate() async {
    final caps = await DeviceAuthService.getCapabilities();
    if (!mounted) return;
    bool ok = false;
    if (caps.supported) {
      final res = await DeviceAuthService.authenticate();
      ok = res.authenticated;
    } else {
      ok = await TotpHomeScreen._promptAppPasscodeFallback(context);
    }
    if (!mounted) return;
    setState(() => _unlocked = ok);
    if (ok) {
      await ref.read(totpProvider.notifier).unlockAndSync();
    }
  }

  Future<void> _copyCode(TotpAccount account) async {
    final code = TotpEngine.generateCode(account, at: _now);
    await DeviceAuthService.copySensitive(code, label: account.displayTitle);
    await HapticFeedback.lightImpact();
    _copiedResetTimer?.cancel();
    _clipboardClearTimer?.cancel();
    if (!mounted) return;
    setState(() => _copiedAccountId = account.id);
    _copiedResetTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copiedAccountId = null);
    });
    _clipboardClearTimer = Timer(const Duration(seconds: 30), () async {
      try {
        final current = await Clipboard.getData(Clipboard.kTextPlain);
        if (current?.text == code) {
          await Clipboard.setData(const ClipboardData(text: ''));
        }
      } catch (_) {}
    });
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Copied ${TotpEngine.formatCode(code)} for ${account.displayTitle} (auto-clears in 30s)',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _showAccountActionsSheet(TotpAccount account) async {
    final rx = context.rx;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: rx.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: rx.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  ServiceLogoAvatar(
                    issuer: account.issuer,
                    accountName: account.accountName,
                    fallbackTitle: account.displayTitle,
                    size: 42,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          account.displayTitle,
                          style: AppTheme.headerStyle(
                            fontSize: 17,
                            color: rx.textPrimary,
                          ),
                        ),
                        if (account.displaySubtitle.isNotEmpty)
                          Text(
                            account.displaySubtitle,
                            style: TextStyle(fontSize: 12.5, color: rx.textMuted),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _SheetActionTile(
                icon: Icons.copy_rounded,
                title: 'Copy verification code',
                onTap: () => Navigator.of(ctx).pop('copy'),
              ),
              const SizedBox(height: 8),
              _SheetActionTile(
                icon: Icons.edit_outlined,
                title: 'Edit label',
                onTap: () => Navigator.of(ctx).pop('edit'),
              ),
              const SizedBox(height: 8),
              _SheetActionTile(
                icon: Icons.delete_outline_rounded,
                title: 'Remove account',
                destructive: true,
                onTap: () => Navigator.of(ctx).pop('delete'),
              ),
            ],
          ),
        ),
      ),
    );

    if (!mounted || action == null) return;
    if (action == 'copy') {
      await _copyCode(account);
    } else if (action == 'edit') {
      await _showManualEntrySheet(existing: account);
    } else if (action == 'delete') {
      await _confirmDelete(account);
    }
  }

  Future<void> _showAddMethodSheet() async {
    final rx = context.rx;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: rx.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: rx.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Add 2FA Account',
                style: AppTheme.headerStyle(fontSize: 19, color: rx.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                'Supports standard QR codes & Google Authenticator exports.',
                style: TextStyle(fontSize: 12.5, color: rx.textMuted),
              ),
              const SizedBox(height: 16),
              _AddOptionTile(
                icon: Icons.qr_code_scanner_rounded,
                title: 'Scan a QR code',
                subtitle: 'Scan 2FA QR or Google Authenticator export',
                onTap: () => Navigator.of(ctx).pop('qr'),
              ),
              const SizedBox(height: 10),
              _AddOptionTile(
                icon: Icons.keyboard_rounded,
                title: 'Enter a setup key',
                subtitle: 'Type or paste a Base32 secret key manually',
                onTap: () => Navigator.of(ctx).pop('manual'),
              ),
            ],
          ),
        ),
      ),
    );

    if (!mounted || choice == null) return;
    if (choice == 'qr') {
      await _startQrScan();
    } else if (choice == 'manual') {
      await _showManualEntrySheet();
    }
  }

  Future<void> _startQrScan() async {
    var status = await Permission.camera.status;
    if (!status.isGranted) {
      status = await Permission.camera.request();
    }
    if (!mounted) return;

    if (status.isPermanentlyDenied || status.isRestricted) {
      final openSettings = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Camera permission needed'),
          content: const Text(
            'Rexon Authenticator needs camera access to scan 2FA QR codes. Enable Camera in Android settings.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Open Settings'),
            ),
          ],
        ),
      );
      if (openSettings == true) {
        await openAppSettings();
      }
      return;
    }

    if (!status.isGranted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Camera permission is required to scan QR codes'),
        ),
      );
      return;
    }

    final result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute<Object?>(
        builder: (_) => const TotpQrScannerScreen(),
      ),
    );

    if (!mounted) return;
    if (result is TotpAccount) {
      await _saveAccountAndPromptBackup(result);
    } else if (result is TotpMigrationParseResult) {
      await _handleMigrationImport(result);
    } else if (result == 'manual') {
      await _showManualEntrySheet();
    }
  }

  Future<void> _handleMigrationImport(TotpMigrationParseResult migration) async {
    if (migration.accounts.isEmpty) {
      final msg = migration.skippedHotpCount > 0
          ? 'Export contained only counter-based (HOTP) keys; only time-based (TOTP) keys are supported.'
          : 'No valid accounts found in Google Authenticator export QR.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      return;
    }

    final rx = context.rx;
    final selected = List<bool>.filled(migration.accounts.length, true);
    final toImport = await showModalBottomSheet<List<TotpAccount>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: rx.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final checkedCount = selected.where((v) => v).length;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.78,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: rx.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Google Authenticator Import',
                      style: AppTheme.headerStyle(
                        fontSize: 19,
                        color: rx.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      migration.batchSize > 1
                          ? '${migration.accounts.length} TOTP account(s) in batch ${migration.batchIndex + 1} of ${migration.batchSize}'
                          : '${migration.accounts.length} TOTP account(s) detected · AES-256 encrypted',
                      style: TextStyle(fontSize: 12.5, color: rx.textMuted),
                    ),
                    if (migration.skippedHotpCount > 0) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${migration.skippedHotpCount} HOTP account(s) skipped (TOTP only).',
                        style: TextStyle(fontSize: 12, color: rx.warning),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: migration.accounts.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final acc = migration.accounts[i];
                          return Material(
                            color: rx.card,
                            borderRadius: BorderRadius.circular(18),
                            child: CheckboxListTile(
                              value: selected[i],
                              onChanged: (v) => setModalState(
                                () => selected[i] = v ?? false,
                              ),
                              secondary: ServiceLogoAvatar(
                                issuer: acc.issuer,
                                accountName: acc.accountName,
                                fallbackTitle: acc.displayTitle,
                                size: 38,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                              title: Text(
                                acc.displayTitle,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                  color: rx.textPrimary,
                                ),
                              ),
                              subtitle: acc.displaySubtitle.isNotEmpty
                                  ? Text(
                                      acc.displaySubtitle,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: rx.textMuted,
                                      ),
                                    )
                                  : null,
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: checkedCount == 0
                            ? null
                            : () {
                                final out = <TotpAccount>[];
                                for (var i = 0;
                                    i < migration.accounts.length;
                                    i++) {
                                  if (selected[i]) {
                                    out.add(migration.accounts[i]);
                                  }
                                }
                                Navigator.of(ctx).pop(out);
                              },
                        child: Text(
                          'Import $checkedCount Account${checkedCount == 1 ? '' : 's'}',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (!mounted || toImport == null || toImport.isEmpty) return;
    final hadNone = ref.read(totpProvider).accounts.isEmpty;
    final res = await ref.read(totpProvider.notifier).importAccounts(toImport);
    if (!mounted) return;

    final hasMoreBatches = migration.batchSize > 1 &&
        migration.batchIndex + 1 < migration.batchSize;
    final dupNote = res.skippedDuplicates > 0
        ? ' (${res.skippedDuplicates} duplicate${res.skippedDuplicates == 1 ? '' : 's'} skipped)'
        : '';

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          hasMoreBatches
              ? 'Imported ${res.added} account(s)$dupNote · Scan next export QR (${migration.batchIndex + 2}/${migration.batchSize})'
              : 'Imported ${res.added} account(s)$dupNote',
        ),
        action: hasMoreBatches
            ? SnackBarAction(
                label: 'Scan Next',
                onPressed: _startQrScan,
              )
            : null,
      ),
    );

    final stateAfter = ref.read(totpProvider);
    if (hadNone &&
        res.added > 0 &&
        stateAfter.cloudConnected &&
        !stateAfter.hasBackupPassphrase) {
      await _showSetBackupPassphraseDialog();
    }
  }

  Future<void> _showManualEntrySheet({TotpAccount? existing}) async {
    final rx = context.rx;
    final issuerCtrl = TextEditingController(text: existing?.issuer ?? '');
    final accountCtrl =
        TextEditingController(text: existing?.accountName ?? '');
    final secretCtrl = TextEditingController(text: existing?.secret ?? '');
    var algorithm = existing?.algorithm ?? TotpAlgorithm.sha1;
    var digits = existing?.digits ?? 6;
    var period = existing?.period ?? 30;
    var showAdvanced = false;
    String? error;

    final saved = await showModalBottomSheet<TotpAccount>(
      context: context,
      isScrollControlled: true,
      backgroundColor: rx.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            16,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: rx.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  existing != null ? 'Edit Account' : 'Enter Setup Key',
                  style:
                      AppTheme.headerStyle(fontSize: 19, color: rx.textPrimary),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: issuerCtrl,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Service / Issuer',
                    hintText: 'GitHub, Google, Epic Games...',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: accountCtrl,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Account (optional)',
                    hintText: 'you@example.com',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: secretCtrl,
                  readOnly: existing != null,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.characters,
                  style: const TextStyle(fontFamily: AppTheme.monoFont),
                  decoration: InputDecoration(
                    labelText: 'Your setup key (Base32)',
                    hintText: 'JBSW Y3DP EHPK 3PXP',
                    helperText: existing != null
                        ? 'Secret key locked when editing labels'
                        : null,
                  ),
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () =>
                      setModalState(() => showAdvanced = !showAdvanced),
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Text(
                          'Advanced settings',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: rx.accent,
                          ),
                        ),
                        Icon(
                          showAdvanced
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 18,
                          color: rx.accent,
                        ),
                      ],
                    ),
                  ),
                ),
                if (showAdvanced) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: digits,
                          decoration: const InputDecoration(labelText: 'Digits'),
                          items: const [
                            DropdownMenuItem(value: 6, child: Text('6 digits')),
                            DropdownMenuItem(value: 8, child: Text('8 digits')),
                          ],
                          onChanged: existing != null
                              ? null
                              : (v) => setModalState(() => digits = v ?? 6),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: period,
                          decoration: const InputDecoration(labelText: 'Period'),
                          items: const [
                            DropdownMenuItem(value: 30, child: Text('30 sec')),
                            DropdownMenuItem(value: 60, child: Text('60 sec')),
                          ],
                          onChanged: existing != null
                              ? null
                              : (v) => setModalState(() => period = v ?? 30),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<TotpAlgorithm>(
                    initialValue: algorithm,
                    decoration: const InputDecoration(labelText: 'Algorithm'),
                    items: const [
                      DropdownMenuItem(
                        value: TotpAlgorithm.sha1,
                        child: Text('SHA-1 (Default)'),
                      ),
                      DropdownMenuItem(
                        value: TotpAlgorithm.sha256,
                        child: Text('SHA-256'),
                      ),
                      DropdownMenuItem(
                        value: TotpAlgorithm.sha512,
                        child: Text('SHA-512'),
                      ),
                    ],
                    onChanged: existing != null
                        ? null
                        : (v) => setModalState(
                            () => algorithm = v ?? TotpAlgorithm.sha1),
                  ),
                ],
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(error!,
                      style: TextStyle(fontSize: 12.5, color: rx.danger)),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      final issuer = issuerCtrl.text.trim();
                      final accountName = accountCtrl.text.trim();
                      final normalizedSecret =
                          TotpAccount.normalizeSecret(secretCtrl.text);

                      if (issuer.isEmpty && accountName.isEmpty) {
                        setModalState(
                          () => error = 'Enter a service name or account label',
                        );
                        return;
                      }
                      if (!TotpEngine.isValidBase32(normalizedSecret)) {
                        setModalState(
                          () => error =
                              'Enter a valid Base32 secret key (letters A–Z and digits 2–7)',
                        );
                        return;
                      }

                      final now = DateTime.now().toUtc();
                      Navigator.of(ctx).pop(
                        TotpAccount(
                          id: existing?.id ?? TotpAccount.generateId(),
                          issuer: issuer.isNotEmpty ? issuer : accountName,
                          accountName: issuer.isNotEmpty ? accountName : '',
                          secret: normalizedSecret,
                          algorithm: algorithm,
                          digits: digits,
                          period: period,
                          createdAt: existing?.createdAt ?? now,
                          updatedAt: now,
                        ),
                      );
                    },
                    child:
                        Text(existing != null ? 'Save Changes' : 'Add Account'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    issuerCtrl.dispose();
    accountCtrl.dispose();
    secretCtrl.dispose();

    if (saved != null && mounted) {
      await _saveAccountAndPromptBackup(saved, isEdit: existing != null);
    }
  }

  Future<void> _saveAccountAndPromptBackup(
    TotpAccount account, {
    bool isEdit = false,
  }) async {
    final beforeCount = ref.read(totpProvider).accounts.length;
    await ref.read(totpProvider.notifier).addOrUpdateAccount(account);
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isEdit
              ? 'Updated ${account.displayTitle}'
              : 'Added ${account.displayTitle} (AES-256 encrypted)',
        ),
      ),
    );

    final stateAfter = ref.read(totpProvider);
    if (!isEdit &&
        beforeCount == 0 &&
        stateAfter.cloudConnected &&
        !stateAfter.hasBackupPassphrase) {
      await _showSetBackupPassphraseDialog();
    }
  }

  Future<void> _showSetBackupPassphraseDialog() async {
    final passCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final rx = ctx.rx;
          return AlertDialog(
            title: Text(
              'Cloud Backup Passphrase',
              style: AppTheme.headerStyle(fontSize: 18, color: rx.textPrimary),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your TOTP keys are stored encrypted in Firestore (rexon_home_totp_vault). Set a recovery passphrase so you can decrypt them if you reinstall or switch phones.',
                  style: TextStyle(fontSize: 13, color: rx.textSecondary),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Backup passphrase (min 6 chars)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: confirmCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Confirm passphrase',
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!,
                      style: TextStyle(fontSize: 12, color: rx.danger)),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Later'),
              ),
              FilledButton(
                onPressed: () async {
                  final p = passCtrl.text;
                  if (p.length < 6) {
                    setModalState(
                      () => error = 'Use at least 6 characters',
                    );
                    return;
                  }
                  if (p != confirmCtrl.text) {
                    setModalState(() => error = 'Passphrases do not match');
                    return;
                  }
                  await ref.read(totpProvider.notifier).setBackupPassphrase(p);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Protect Vault'),
              ),
            ],
          );
        },
      ),
    );
    passCtrl.dispose();
    confirmCtrl.dispose();
  }

  Future<void> _confirmDelete(TotpAccount account) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${account.displayTitle}?'),
        content: const Text(
          'This removes the encrypted TOTP key from this device and Firestore. Make sure you still have access to your account or backup codes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ctx.rx.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(totpProvider.notifier).deleteAccount(account.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final state = ref.watch(totpProvider);
    final query = _searchQuery.trim().toLowerCase();

    final availableCategories = <_TotpCategory>[_TotpCategory.all];
    for (final cat in _TotpCategory.values) {
      if (cat == _TotpCategory.all) continue;
      if (state.accounts.any((a) => _TotpCategory.classify(a) == cat)) {
        availableCategories.add(cat);
      }
    }
    final activeCategory = availableCategories.contains(_selectedCategory)
        ? _selectedCategory
        : _TotpCategory.all;

    final filtered = state.accounts.where((a) {
      if (activeCategory != _TotpCategory.all &&
          _TotpCategory.classify(a) != activeCategory) {
        return false;
      }
      if (query.isEmpty) return true;
      return a.issuer.toLowerCase().contains(query) ||
          a.accountName.toLowerCase().contains(query);
    }).toList();

    final globalRemaining = TotpEngine.remainingSeconds(30, at: _now);
    final globalProgress = TotpEngine.progressFraction(30, at: _now);
    final globalExpiring = globalRemaining <= 5;

    return Scaffold(
      backgroundColor: rx.bg,
      floatingActionButton: _unlocked
          ? Padding(
              padding: const EdgeInsets.only(bottom: 4, right: 2),
              child: FloatingActionButton(
                onPressed: _showAddMethodSheet,
                backgroundColor: rx.accent,
                foregroundColor: rx.onAccent,
                elevation: 2,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                tooltip: 'Add authenticator code',
                child: const Icon(Icons.add_rounded, size: 28),
              ),
            )
          : null,
      body: SafeArea(
        child: !_unlocked
            ? _LockedVaultView(onUnlock: _runAuthGate)
            : RefreshIndicator(
                onRefresh: () => ref.read(totpProvider.notifier).unlockAndSync(),
                color: rx.accent,
                backgroundColor: rx.surface,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    // Clean One UI Top Header with Authenticator title near back arrow & 30s counter
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                _AuthCircleBtn(
                                  icon: Icons.arrow_back_rounded,
                                  tooltip: 'Back',
                                  onTap: () => Navigator.of(context).pop(),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Authenticator',
                                        style: AppTheme.headerStyle(
                                          fontSize: 21,
                                          color: rx.textPrimary,
                                          letterSpacing: -0.4,
                                        ),
                                      ),
                                      // Text(
                                      //   state.syncing
                                      //       ? 'Syncing vault...'
                                      //       : '${state.accounts.length} key${state.accounts.length == 1 ? '' : 's'} · ${state.cloudConnected ? 'AES-256-GCM' : 'Local vault'}',
                                      //   style: TextStyle(
                                      //     fontSize: 11.5,
                                      //     fontWeight: FontWeight.w500,
                                      //     color: rx.textMuted,
                                      //   ),
                                      // ),
                                    ],
                                  ),
                                ),
                                if (state.accounts.isNotEmpty) ...[
                                  _AuthCircleBtn(
                                    icon: _showSearch
                                        ? Icons.close_rounded
                                        : Icons.search_rounded,
                                    tooltip: _showSearch
                                        ? 'Close search'
                                        : 'Search accounts',
                                    active:
                                        _showSearch || _searchQuery.isNotEmpty,
                                    onTap: () {
                                      setState(() {
                                        _showSearch = !_showSearch;
                                        if (!_showSearch) {
                                          _searchCtrl.clear();
                                          _searchQuery = '';
                                        }
                                      });
                                    },
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                _AuthCircleBtn(
                                  icon: state.hasBackupPassphrase
                                      ? Icons.verified_user_rounded
                                      : Icons.key_rounded,
                                  tooltip: state.hasBackupPassphrase
                                      ? 'Backup passphrase configured'
                                      : 'Set backup passphrase',
                                  iconColor: state.hasBackupPassphrase
                                      ? rx.success
                                      : rx.warning,
                                  onTap: _showSetBackupPassphraseDialog,
                                ),
                                const SizedBox(width: 8),
                                Tooltip(
                                  message:
                                      'Refreshes every 30s · Pull down to sync',
                                  child: Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: rx.surface,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: rx.border,
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        SizedBox(
                                          width: 28,
                                          height: 28,
                                          child: CircularProgressIndicator(
                                            value:
                                                globalProgress.clamp(0.0, 1.0),
                                            strokeWidth: 2.4,
                                            backgroundColor: rx.border,
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                              globalExpiring
                                                  ? rx.danger
                                                  : rx.accent,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          '$globalRemaining',
                                          style: TextStyle(
                                            fontFamily: AppTheme.monoFont,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: globalExpiring
                                                ? rx.danger
                                                : rx.textPrimary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            AnimatedSize(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              child: _showSearch
                                  ? Padding(
                                      padding: const EdgeInsets.only(top: 14),
                                      child: TextField(
                                        controller: _searchCtrl,
                                        autofocus: true,
                                        onChanged: (v) =>
                                            setState(() => _searchQuery = v),
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: rx.textPrimary,
                                        ),
                                        decoration: InputDecoration(
                                          hintText:
                                              'Search services, emails, or tags...',
                                          prefixIcon: const Icon(
                                            Icons.search_rounded,
                                            size: 19,
                                          ),
                                          suffixIcon: _searchQuery.isNotEmpty
                                              ? IconButton(
                                                  icon: const Icon(
                                                    Icons.clear_rounded,
                                                    size: 17,
                                                  ),
                                                  onPressed: () {
                                                    _searchCtrl.clear();
                                                    setState(() =>
                                                        _searchQuery = '');
                                                  },
                                                )
                                              : null,
                                        ),
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // One UI Category Filter Pills (matches BlogsScreen)
                    if (availableCategories.length > 2)
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: 46,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                            itemCount: availableCategories.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemBuilder: (_, idx) {
                              final cat = availableCategories[idx];
                              final selected = activeCategory == cat;
                              return GestureDetector(
                                onTap: () =>
                                    setState(() => _selectedCategory = cat),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  curve: Curves.easeOutCubic,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: selected ? rx.accent : rx.surface,
                                    borderRadius: BorderRadius.circular(999),
                                    border: selected
                                        ? null
                                        : Border.all(
                                            color: rx.border,
                                            width: 0.8,
                                          ),
                                  ),
                                  child: Text(
                                    cat.label,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: selected
                                          ? rx.onAccent
                                          : rx.textSecondary,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),

                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 108),
                      sliver: SliverList(
                        delegate: SliverChildListDelegate([
                          if (state.needsPassphraseUnlock) ...[
                            _CloudUnlockCard(
                              syncing: state.syncing,
                              error: state.error,
                              onUnlock: (p) => ref
                                  .read(totpProvider.notifier)
                                  .unlockCloudWithPassphrase(p),
                            ),
                            const SizedBox(height: 14),
                          ] else if (state.error != null) ...[
                            OneUiCard(
                              color: rx.danger.withValues(alpha: 0.12),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.info_outline_rounded,
                                      size: 18, color: rx.danger),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      state.error!,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: rx.danger,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                          ],

                          if (state.loading && state.accounts.isEmpty)
                            const Padding(
                              padding: EdgeInsets.only(top: 72),
                              child: Center(child: CircularProgressIndicator()),
                            )
                          else if (filtered.isEmpty)
                            _EmptyTotpView(
                              hasFilter: query.isNotEmpty ||
                                  activeCategory != _TotpCategory.all,
                              onScanQr: _startQrScan,
                              onEnterKey: () => _showManualEntrySheet(),
                            )
                          else
                            for (var i = 0; i < filtered.length; i++) ...[
                              _OneUiCodeCard(
                                account: filtered[i],
                                now: _now,
                                copied: _copiedAccountId == filtered[i].id,
                                onTapCopy: () => _copyCode(filtered[i]),
                                onMore: () =>
                                    _showAccountActionsSheet(filtered[i]),
                              ),
                              if (i < filtered.length - 1)
                                const SizedBox(height: 10),
                            ],
                        ]),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _AuthCircleBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  final Color? iconColor;

  const _AuthCircleBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? rx.accentSoft : rx.surface,
        shape: CircleBorder(
          side: BorderSide(
            color: active ? rx.accent.withValues(alpha: 0.45) : rx.border,
            width: 0.8,
          ),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Center(
              child: Icon(
                icon,
                size: 19,
                color: iconColor ?? (active ? rx.accent : rx.textPrimary),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LockedVaultView extends StatelessWidget {
  final VoidCallback onUnlock;

  const _LockedVaultView({required this.onUnlock});

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: OneUiCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: rx.accentSoft,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(Icons.lock_rounded, size: 30, color: rx.accent),
              ),
              const SizedBox(height: 16),
              Text(
                'Vault Locked',
                style: AppTheme.headerStyle(fontSize: 20, color: rx.textPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                'Verify with fingerprint, face, or device password to access your 2FA codes.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: rx.textSecondary),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: onUnlock,
                icon: const Icon(Icons.fingerprint_rounded),
                label: const Text('Unlock Vault'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CloudUnlockCard extends StatefulWidget {
  final bool syncing;
  final String? error;
  final Future<bool> Function(String passphrase) onUnlock;

  const _CloudUnlockCard({
    required this.syncing,
    required this.error,
    required this.onUnlock,
  });

  @override
  State<_CloudUnlockCard> createState() => _CloudUnlockCardState();
}

class _CloudUnlockCardState extends State<_CloudUnlockCard> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return OneUiCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.cloud_sync_rounded, color: rx.accent, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Restore Encrypted Firestore Vault',
                  style: AppTheme.headerStyle(
                    fontSize: 16,
                    color: rx.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Enter your backup passphrase to decrypt your synced TOTP secrets on this device.',
            style: TextStyle(fontSize: 13, color: rx.textSecondary),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Backup passphrase',
            ),
          ),
          if (widget.error != null) ...[
            const SizedBox(height: 8),
            Text(
              widget.error!,
              style: TextStyle(fontSize: 12.5, color: rx.danger),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed:
                  widget.syncing ? null : () => widget.onUnlock(_ctrl.text),
              child: Text(widget.syncing ? 'Decrypting...' : 'Decrypt & Sync'),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyTotpView extends StatelessWidget {
  final bool hasFilter;
  final VoidCallback onScanQr;
  final VoidCallback onEnterKey;

  const _EmptyTotpView({
    required this.hasFilter,
    required this.onScanQr,
    required this.onEnterKey,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: OneUiCard(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: rx.accentSoft,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(
                Icons.verified_user_rounded,
                size: 28,
                color: rx.accent,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              hasFilter ? 'No matching accounts' : 'No authenticator codes yet',
              style: AppTheme.headerStyle(fontSize: 18, color: rx.textPrimary),
            ),
            const SizedBox(height: 6),
            Text(
              hasFilter
                  ? 'Try another search keyword or filter.'
                  : 'Tap + in the bottom-right corner to scan a QR code or enter a setup key.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: rx.textSecondary),
            ),
            if (!hasFilter) ...[
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: onEnterKey,
                      icon: const Icon(Icons.keyboard_rounded, size: 18),
                      label: const Text('Setup Key'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: onScanQr,
                      icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                      label: const Text('Scan QR'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AddOptionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _AddOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Material(
      color: rx.card,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: rx.accentSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: rx.accent, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: rx.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12.5, color: rx.textMuted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: rx.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool destructive;
  final VoidCallback onTap;

  const _SheetActionTile({
    required this.icon,
    required this.title,
    this.destructive = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final fg = destructive ? rx.danger : rx.textPrimary;
    return Material(
      color: rx.card,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(icon, color: fg, size: 20),
              const SizedBox(width: 12),
              Text(
                title,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OneUiCodeCard extends StatelessWidget {
  final TotpAccount account;
  final DateTime now;
  final bool copied;
  final VoidCallback onTapCopy;
  final VoidCallback onMore;

  const _OneUiCodeCard({
    required this.account,
    required this.now,
    required this.copied,
    required this.onTapCopy,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final code = TotpEngine.generateCode(account, at: now);
    final formatted = TotpEngine.formatCode(code);
    final remaining = TotpEngine.remainingSeconds(account.period, at: now);
    final expiring = remaining <= 5;
    final codeColor = copied
        ? rx.success
        : (expiring ? rx.danger : rx.textPrimary);

    return OneUiCard(
      onTap: onTapCopy,
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ServiceLogoAvatar(
                issuer: account.issuer,
                accountName: account.accountName,
                fallbackTitle: account.displayTitle,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.headerStyle(
                        fontSize: 15.5,
                        color: rx.textPrimary,
                      ),
                    ),
                    if (account.displaySubtitle.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        account.displaySubtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: rx.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onMore,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(
                      Icons.more_horiz_rounded,
                      size: 20,
                      color: rx.textMuted,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Tactile One UI Nested Code Pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: copied
                  ? rx.success.withValues(alpha: 0.10)
                  : rx.card,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Text(
                  formatted,
                  style: TextStyle(
                    fontFamily: AppTheme.monoFont,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.8,
                    color: codeColor,
                  ),
                ),
                const Spacer(),
                if (account.period != 30) ...[
                  Text(
                    '${remaining}s',
                    style: TextStyle(
                      fontFamily: AppTheme.monoFont,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: expiring ? rx.danger : rx.textMuted,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: copied
                      ? Row(
                          key: const ValueKey('copied'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: rx.success,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Copied',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: rx.success,
                              ),
                            ),
                          ],
                        )
                      : Icon(
                          Icons.content_copy_rounded,
                          key: const ValueKey('copy'),
                          size: 16,
                          color: rx.textMuted,
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
