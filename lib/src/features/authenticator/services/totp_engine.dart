import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:rexon_home/src/features/authenticator/models/totp_models.dart';

class TotpEngine {
  TotpEngine._();

  static const String _base32Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  static bool isValidBase32(String raw) {
    final clean = TotpAccount.normalizeSecret(raw).replaceAll(RegExp(r'=+$'), '');
    if (clean.length < 4) return false;
    for (var i = 0; i < clean.length; i++) {
      if (!_base32Alphabet.contains(clean[i])) {
        return false;
      }
    }
    return true;
  }

  static String encodeBase32(Uint8List bytes) {
    if (bytes.isEmpty) return '';
    final out = StringBuffer();
    var buffer = 0;
    var bitsLeft = 0;
    for (final b in bytes) {
      buffer = (buffer << 8) | (b & 0xff);
      bitsLeft += 8;
      while (bitsLeft >= 5) {
        final idx = (buffer >> (bitsLeft - 5)) & 0x1f;
        out.write(_base32Alphabet[idx]);
        bitsLeft -= 5;
      }
    }
    if (bitsLeft > 0) {
      final idx = (buffer << (5 - bitsLeft)) & 0x1f;
      out.write(_base32Alphabet[idx]);
    }
    return out.toString();
  }

  static Uint8List decodeBase32(String raw) {
    final clean = TotpAccount.normalizeSecret(raw).replaceAll('=', '');
    if (clean.isEmpty) {
      throw const FormatException('Empty Base32 secret');
    }

    final bytes = <int>[];
    var buffer = 0;
    var bitsLeft = 0;

    for (var i = 0; i < clean.length; i++) {
      final idx = _base32Alphabet.indexOf(clean[i]);
      if (idx < 0) {
        throw FormatException('Invalid Base32 character: ${clean[i]}');
      }
      buffer = (buffer << 5) | idx;
      bitsLeft += 5;
      if (bitsLeft >= 8) {
        bytes.add((buffer >> (bitsLeft - 8)) & 0xff);
        bitsLeft -= 8;
      }
    }
    return Uint8List.fromList(bytes);
  }

  static Hash _hashFor(TotpAlgorithm algorithm) => switch (algorithm) {
        TotpAlgorithm.sha1 => sha1,
        TotpAlgorithm.sha256 => sha256,
        TotpAlgorithm.sha512 => sha512,
      };

  static String generateCode(
    TotpAccount account, {
    DateTime? at,
  }) {
    final time = (at ?? DateTime.now()).toUtc();
    final period = account.period <= 0 ? 30 : account.period;
    final epochSeconds = time.millisecondsSinceEpoch ~/ 1000;
    final counter = epochSeconds ~/ period;

    final key = decodeBase32(account.secret);
    final counterBytes = Uint8List(8);
    var value = counter;
    for (var i = 7; i >= 0; i--) {
      counterBytes[i] = value & 0xff;
      value >>= 8;
    }

    final hmac = Hmac(_hashFor(account.algorithm), key);
    final digest = hmac.convert(counterBytes).bytes;
    final offset = digest.last & 0x0f;
    final binary = ((digest[offset] & 0x7f) << 24) |
        ((digest[offset + 1] & 0xff) << 16) |
        ((digest[offset + 2] & 0xff) << 8) |
        (digest[offset + 3] & 0xff);

    final digits = account.digits.clamp(6, 8);
    final mod = pow(10, digits).toInt();
    final otp = binary % mod;
    return otp.toString().padLeft(digits, '0');
  }

  static String formatCode(String code) {
    if (code.length == 6 || code.length == 7) {
      return '${code.substring(0, 3)} ${code.substring(3)}';
    }
    if (code.length == 8) {
      return '${code.substring(0, 4)} ${code.substring(4)}';
    }
    return code;
  }

  static int remainingSeconds(int period, {DateTime? at}) {
    final p = period <= 0 ? 30 : period;
    final sec = (at ?? DateTime.now()).toUtc().millisecondsSinceEpoch ~/ 1000;
    return p - (sec % p);
  }

  static double progressFraction(int period, {DateTime? at}) {
    final p = period <= 0 ? 30 : period;
    final ms = (at ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    final periodMs = p * 1000;
    final elapsedMs = ms % periodMs;
    return 1.0 - (elapsedMs / periodMs);
  }
}

