import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/authenticator/services/totp_crypto_service.dart';

class DeviceAuthCapabilities {
  final bool supported;
  final bool hasBiometrics;
  final bool hasDeviceLock;

  const DeviceAuthCapabilities({
    required this.supported,
    required this.hasBiometrics,
    required this.hasDeviceLock,
  });
}

class DeviceAuthResult {
  final bool authenticated;
  final bool needsDeviceSecurity;
  final String? errorMessage;

  const DeviceAuthResult({
    required this.authenticated,
    this.needsDeviceSecurity = false,
    this.errorMessage,
  });
}

class DeviceAuthService {
  DeviceAuthService._();

  static const _channel = MethodChannel('rexon_home/auth');
  static const _storage = FlutterSecureStorage();
  static const _fallbackPinSaltKey = 'rexon_auth_fallback_pin_salt_v1';
  static const _fallbackPinHashKey = 'rexon_auth_fallback_pin_hash_v1';

  static Future<DeviceAuthCapabilities> getCapabilities() async {
    try {
      final res =
          await _channel.invokeMapMethod<String, dynamic>('canAuthenticate');
      if (res == null) {
        return const DeviceAuthCapabilities(
          supported: false,
          hasBiometrics: false,
          hasDeviceLock: false,
        );
      }
      return DeviceAuthCapabilities(
        supported: res['supported'] == true,
        hasBiometrics: res['hasBiometrics'] == true,
        hasDeviceLock: res['hasDeviceLock'] == true,
      );
    } catch (_) {
      return const DeviceAuthCapabilities(
        supported: false,
        hasBiometrics: false,
        hasDeviceLock: false,
      );
    }
  }

  static Future<DeviceAuthResult> authenticate({
    String title = 'Unlock Rexon Authenticator',
    String subtitle = 'Use fingerprint, face, or device PIN/password',
  }) async {
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'authenticate',
        {'title': title, 'subtitle': subtitle},
      );
      if (res == null) {
        return const DeviceAuthResult(
          authenticated: false,
          errorMessage: 'Authentication cancelled',
        );
      }
      return DeviceAuthResult(
        authenticated: res['authenticated'] == true,
        needsDeviceSecurity: res['needsDeviceSecurity'] == true,
        errorMessage: res['errorMessage'] as String?,
      );
    } on PlatformException catch (e) {
      return DeviceAuthResult(
        authenticated: false,
        errorMessage: e.message ?? 'Authentication failed',
      );
    } catch (e) {
      return DeviceAuthResult(
        authenticated: false,
        errorMessage: e.toString(),
      );
    }
  }

  static Future<bool> hasFallbackPasscode() async {
    final hash = await _storage.read(key: _fallbackPinHashKey);
    return hash != null && hash.isNotEmpty;
  }

  static Future<void> setFallbackPasscode(String passcode) async {
    final salt = TotpCryptoService.randomBytes(16);
    final hash = await TotpCryptoService.hashAppPasscode(passcode, salt);
    await _storage.write(key: _fallbackPinSaltKey, value: base64Encode(salt));
    await _storage.write(key: _fallbackPinHashKey, value: hash);
  }

  static int _failedAttempts = 0;
  static DateTime? _lockoutUntil;

  static Duration? remainingLockout() {
    if (_lockoutUntil == null) return null;
    final diff = _lockoutUntil!.difference(DateTime.now());
    return diff.isNegative ? null : diff;
  }

  static Future<bool> verifyFallbackPasscode(String passcode) async {
    if (remainingLockout() != null) return false;
    final saltB64 = await _storage.read(key: _fallbackPinSaltKey);
    final expectedHash = await _storage.read(key: _fallbackPinHashKey);
    if (saltB64 == null || expectedHash == null) return false;
    final hash = await TotpCryptoService.hashAppPasscode(
      passcode,
      base64Decode(saltB64),
    );
    final ok = Formatters.constantTimeEquals(hash, expectedHash);
    if (ok) {
      _failedAttempts = 0;
      _lockoutUntil = null;
    } else {
      _failedAttempts++;
      if (_failedAttempts >= 5) {
        _lockoutUntil = DateTime.now().add(const Duration(seconds: 30));
        _failedAttempts = 0;
      }
    }
    return ok;
  }

  static Future<void> setSecureScreen(bool enabled) async {
    try {
      await _channel.invokeMethod<bool>(
        'setSecureScreen',
        {'enabled': enabled},
      );
    } catch (_) {}
  }

  static Future<void> copySensitive(
    String text, {
    String label = 'TOTP Code',
  }) async {
    try {
      final copied = await _channel.invokeMethod<bool>(
        'copySensitive',
        {'label': label, 'text': text},
      );
      if (copied == true) return;
    } catch (_) {}
    await Clipboard.setData(ClipboardData(text: text));
  }
}

