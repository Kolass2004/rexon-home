import 'dart:convert';
import 'dart:math';
import 'package:cryptography/cryptography.dart';
import 'package:rexon_home/src/features/authenticator/models/totp_models.dart';

class EncryptedTotpEntry {
  final String id;
  final String iv;
  final String ct;
  final String mac;
  final String updatedAt;

  const EncryptedTotpEntry({
    required this.id,
    required this.iv,
    required this.ct,
    required this.mac,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'iv': iv,
        'ct': ct,
        'mac': mac,
        'updatedAt': updatedAt,
      };

  factory EncryptedTotpEntry.fromJson(Map<String, dynamic> json) {
    return EncryptedTotpEntry(
      id: (json['id'] as String? ?? '').trim(),
      iv: json['iv'] as String? ?? '',
      ct: json['ct'] as String? ?? '',
      mac: json['mac'] as String? ?? '',
      updatedAt: json['updatedAt'] as String? ?? '',
    );
  }
}

class WrappedVaultKey {
  final String kdf;
  final int iterations;
  final String salt;
  final String iv;
  final String ct;
  final String mac;

  const WrappedVaultKey({
    required this.kdf,
    required this.iterations,
    required this.salt,
    required this.iv,
    required this.ct,
    required this.mac,
  });

  Map<String, dynamic> toJson() => {
        'kdf': kdf,
        'iterations': iterations,
        'salt': salt,
        'iv': iv,
        'ct': ct,
        'mac': mac,
      };

  factory WrappedVaultKey.fromJson(Map<String, dynamic> json) {
    final kdf = json['kdf'] as String? ?? 'pbkdf2-sha256';
    if (kdf != 'pbkdf2-sha256') {
      throw FormatException('Unsupported key-wrapping KDF: $kdf');
    }
    final rawIters = (json['iterations'] as num?)?.toInt() ?? 120000;
    final clampedIters = rawIters.clamp(100000, 1000000);
    return WrappedVaultKey(
      kdf: kdf,
      iterations: clampedIters,
      salt: json['salt'] as String? ?? '',
      iv: json['iv'] as String? ?? '',
      ct: json['ct'] as String? ?? '',
      mac: json['mac'] as String? ?? '',
    );
  }
}

class TotpCryptoService {
  TotpCryptoService._();

  static final AesGcm _aesGcm = AesGcm.with256bits();
  static const int pbkdf2Iterations = 120000;

  static List<int> randomBytes(int length) {
    final rng = Random.secure();
    return List<int>.generate(length, (_) => rng.nextInt(256));
  }

  static String generateVaultKeyBase64() => base64Encode(randomBytes(32));

  static SecretKey _keyFromBase64(String keyBase64) {
    final raw = base64Decode(keyBase64.trim());
    if (raw.length != 32) {
      throw const FormatException('Invalid AES-256 vault key length');
    }
    return SecretKey(raw);
  }

  static Future<SecretKey> _deriveKek(
    String passphrase,
    List<int> salt, {
    int iterations = pbkdf2Iterations,
  }) async {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    return pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(passphrase)),
      nonce: salt,
    );
  }

  static Future<WrappedVaultKey> wrapVaultKey({
    required String vaultKeyBase64,
    required String passphrase,
  }) async {
    final salt = randomBytes(16);
    final iv = randomBytes(12);
    final kek = await _deriveKek(passphrase, salt);
    final box = await _aesGcm.encrypt(
      base64Decode(vaultKeyBase64.trim()),
      secretKey: kek,
      nonce: iv,
      aad: utf8.encode('rexon-totp-dek-v1'),
    );
    return WrappedVaultKey(
      kdf: 'pbkdf2-sha256',
      iterations: pbkdf2Iterations,
      salt: base64Encode(salt),
      iv: base64Encode(box.nonce),
      ct: base64Encode(box.cipherText),
      mac: base64Encode(box.mac.bytes),
    );
  }

  static Future<String> unwrapVaultKey({
    required WrappedVaultKey wrapped,
    required String passphrase,
  }) async {
    if (wrapped.kdf != 'pbkdf2-sha256') {
      throw FormatException('Unsupported KDF: ${wrapped.kdf}');
    }
    final safeIterations = wrapped.iterations.clamp(100000, 1000000);
    final salt = base64Decode(wrapped.salt);
    final iv = base64Decode(wrapped.iv);
    final ct = base64Decode(wrapped.ct);
    final mac = Mac(base64Decode(wrapped.mac));
    final kek = await _deriveKek(
      passphrase,
      salt,
      iterations: safeIterations,
    );
    final plain = await _aesGcm.decrypt(
      SecretBox(ct, nonce: iv, mac: mac),
      secretKey: kek,
      aad: utf8.encode('rexon-totp-dek-v1'),
    );
    return base64Encode(plain);
  }

  static Future<EncryptedTotpEntry> encryptAccount({
    required TotpAccount account,
    required String vaultKeyBase64,
  }) async {
    final key = _keyFromBase64(vaultKeyBase64);
    final iv = randomBytes(12);
    final payload = utf8.encode(jsonEncode(account.toJson()));
    final box = await _aesGcm.encrypt(
      payload,
      secretKey: key,
      nonce: iv,
      aad: utf8.encode('rexon-totp-entry:${account.id}'),
    );
    return EncryptedTotpEntry(
      id: account.id,
      iv: base64Encode(box.nonce),
      ct: base64Encode(box.cipherText),
      mac: base64Encode(box.mac.bytes),
      updatedAt: account.updatedAt.toIso8601String(),
    );
  }

  static Future<TotpAccount> decryptAccount({
    required EncryptedTotpEntry encrypted,
    required String vaultKeyBase64,
  }) async {
    final key = _keyFromBase64(vaultKeyBase64);
    final box = SecretBox(
      base64Decode(encrypted.ct),
      nonce: base64Decode(encrypted.iv),
      mac: Mac(base64Decode(encrypted.mac)),
    );
    final plain = await _aesGcm.decrypt(
      box,
      secretKey: key,
      aad: utf8.encode('rexon-totp-entry:${encrypted.id}'),
    );
    final decoded = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
    return TotpAccount.fromJson(decoded);
  }

  static Future<String> hashAppPasscode(
    String passcode,
    List<int> salt,
  ) async {
    final key = await _deriveKek(passcode, salt, iterations: 60000);
    final bytes = await key.extractBytes();
    return base64Encode(bytes);
  }
}

