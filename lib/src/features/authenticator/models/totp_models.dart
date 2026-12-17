import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:rexon_home/src/features/authenticator/services/totp_engine.dart';

class TotpMigrationParseResult {
  final List<TotpAccount> accounts;
  final int batchSize;
  final int batchIndex;
  final int batchId;
  final int skippedHotpCount;

  const TotpMigrationParseResult({
    required this.accounts,
    required this.batchSize,
    required this.batchIndex,
    required this.batchId,
    this.skippedHotpCount = 0,
  });
}

enum TotpAlgorithm {
  sha1,
  sha256,
  sha512;

  String get label => switch (this) {
        TotpAlgorithm.sha1 => 'SHA1',
        TotpAlgorithm.sha256 => 'SHA256',
        TotpAlgorithm.sha512 => 'SHA512',
      };

  static TotpAlgorithm parse(String? raw) {
    final norm = (raw ?? '').trim().toUpperCase().replaceAll('-', '');
    return switch (norm) {
      'SHA256' => TotpAlgorithm.sha256,
      'SHA512' => TotpAlgorithm.sha512,
      _ => TotpAlgorithm.sha1,
    };
  }
}

class TotpAccount {
  final String id;
  final String issuer;
  final String accountName;
  final String secret;
  final TotpAlgorithm algorithm;
  final int digits;
  final int period;
  final DateTime createdAt;
  final DateTime updatedAt;

  const TotpAccount({
    required this.id,
    required this.issuer,
    required this.accountName,
    required this.secret,
    this.algorithm = TotpAlgorithm.sha1,
    this.digits = 6,
    this.period = 30,
    required this.createdAt,
    required this.updatedAt,
  });

  String get displayTitle =>
      issuer.trim().isNotEmpty ? issuer.trim() : accountName.trim();

  String get displaySubtitle =>
      issuer.trim().isNotEmpty ? accountName.trim() : '';

  static String normalizeSecret(String raw) {
    return raw.toUpperCase().replaceAll(RegExp(r'[\s\-]'), '');
  }

  static String generateId() {
    final rng = Random.secure();
    final bytes = List<int>.generate(12, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  TotpAccount copyWith({
    String? id,
    String? issuer,
    String? accountName,
    String? secret,
    TotpAlgorithm? algorithm,
    int? digits,
    int? period,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return TotpAccount(
      id: id ?? this.id,
      issuer: issuer ?? this.issuer,
      accountName: accountName ?? this.accountName,
      secret: secret ?? this.secret,
      algorithm: algorithm ?? this.algorithm,
      digits: digits ?? this.digits,
      period: period ?? this.period,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'issuer': issuer,
        'accountName': accountName,
        'secret': secret,
        'algorithm': algorithm.label,
        'digits': digits,
        'period': period,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory TotpAccount.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().toUtc();
    return TotpAccount(
      id: (json['id'] as String? ?? '').trim(),
      issuer: (json['issuer'] as String? ?? '').trim(),
      accountName: (json['accountName'] as String? ?? '').trim(),
      secret: normalizeSecret(json['secret'] as String? ?? ''),
      algorithm: TotpAlgorithm.parse(json['algorithm'] as String?),
      digits: (json['digits'] as num?)?.toInt().clamp(6, 8) ?? 6,
      period: (json['period'] as num?)?.toInt().clamp(10, 120) ?? 30,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? now,
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? now,
    );
  }

  String toOtpAuthUri() {
    final cleanIssuer = issuer.trim();
    final cleanAccount = accountName.trim();
    final label = cleanIssuer.isNotEmpty && cleanAccount.isNotEmpty
        ? '$cleanIssuer:$cleanAccount'
        : (cleanIssuer.isNotEmpty ? cleanIssuer : cleanAccount);
    final params = <String, String>{
      'secret': secret,
      if (cleanIssuer.isNotEmpty) 'issuer': cleanIssuer,
      'algorithm': algorithm.label,
      'digits': '$digits',
      'period': '$period',
    };
    return Uri(
      scheme: 'otpauth',
      host: 'totp',
      path: '/$label',
      queryParameters: params,
    ).toString();
  }

  static TotpAccount? tryParseOtpAuthUri(String raw) {
    final trimmed = raw.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme.toLowerCase() != 'otpauth') {
      return null;
    }
    if (uri.host.toLowerCase() != 'totp') {
      return null;
    }

    final secret = normalizeSecret(uri.queryParameters['secret'] ?? '');
    if (secret.isEmpty) return null;

    var rawLabel = uri.path;
    if (rawLabel.startsWith('/')) {
      rawLabel = rawLabel.substring(1);
    }
    rawLabel = Uri.decodeComponent(rawLabel).trim();

    var issuer = (uri.queryParameters['issuer'] ?? '').trim();
    var accountName = rawLabel;
    final colonIdx = rawLabel.indexOf(':');
    if (colonIdx > 0) {
      final prefix = rawLabel.substring(0, colonIdx).trim();
      final rest = rawLabel.substring(colonIdx + 1).trim();
      if (issuer.isEmpty) issuer = prefix;
      accountName = rest.isNotEmpty ? rest : prefix;
    }

    if (issuer.isEmpty && accountName.isEmpty) {
      issuer = 'Account';
    }

    final digitsParsed = int.tryParse(uri.queryParameters['digits'] ?? '') ?? 6;
    final periodParsed = int.tryParse(uri.queryParameters['period'] ?? '') ?? 30;
    final digits = digitsParsed == 8 ? 8 : 6;
    final period = periodParsed.clamp(10, 120);
    final algorithm = TotpAlgorithm.parse(uri.queryParameters['algorithm']);
    final now = DateTime.now().toUtc();

    return TotpAccount(
      id: generateId(),
      issuer: issuer,
      accountName: accountName,
      secret: secret,
      algorithm: algorithm,
      digits: digits,
      period: period,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// Parses Google Authenticator `otpauth-migration://offline?data=...` protobuf QR payloads.
  static TotpMigrationParseResult? tryParseMigrationUri(String raw) {
    final trimmed = raw.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme.toLowerCase() != 'otpauth-migration') {
      return null;
    }

    var dataParam = uri.queryParameters['data'];
    if (dataParam == null || dataParam.trim().isEmpty) return null;

    // Normalize spaces (if `+` became ` `), URL-safe Base64, and padding.
    var b64 = dataParam
        .trim()
        .replaceAll(' ', '+')
        .replaceAll('-', '+')
        .replaceAll('_', '/');
    final rem = b64.length % 4;
    if (rem != 0) {
      b64 = b64.padRight(b64.length + (4 - rem), '=');
    }

    Uint8List payload;
    try {
      payload = Uint8List.fromList(base64Decode(b64));
    } catch (_) {
      return null;
    }

    final accounts = <TotpAccount>[];
    var batchSize = 1;
    var batchIndex = 0;
    var batchId = 0;
    var skippedHotp = 0;

    final reader = _ProtoReader(payload);
    while (!reader.isAtEnd) {
      final tag = reader.readVarint();
      if (tag == null) return null;
      final field = tag >> 3;
      final wireType = tag & 0x07;

      if (field == 1 && wireType == 2) {
        final msgBytes = reader.readBytes();
        if (msgBytes == null) return null;
        final parsedParam = _parseMigrationOtpParam(msgBytes);
        if (parsedParam.isHotp) {
          skippedHotp++;
        } else if (parsedParam.account != null) {
          accounts.add(parsedParam.account!);
        }
      } else if (field == 3 && wireType == 0) {
        batchSize = reader.readVarint() ?? 1;
      } else if (field == 4 && wireType == 0) {
        batchIndex = reader.readVarint() ?? 0;
      } else if (field == 5 && wireType == 0) {
        batchId = reader.readVarint() ?? 0;
      } else {
        if (!reader.skipField(wireType)) return null;
      }
    }

    return TotpMigrationParseResult(
      accounts: accounts,
      batchSize: batchSize < 1 ? 1 : batchSize,
      batchIndex: batchIndex < 0 ? 0 : batchIndex,
      batchId: batchId,
      skippedHotpCount: skippedHotp,
    );
  }

  static ({TotpAccount? account, bool isHotp}) _parseMigrationOtpParam(
    Uint8List bytes,
  ) {
    Uint8List? secretBytes;
    var name = '';
    var issuer = '';
    var algCode = 1;
    var digitsCode = 1;
    var otpType = 2;

    final reader = _ProtoReader(bytes);
    while (!reader.isAtEnd) {
      final tag = reader.readVarint();
      if (tag == null) return (account: null, isHotp: false);
      final field = tag >> 3;
      final wireType = tag & 0x07;

      switch (field) {
        case 1 when wireType == 2:
          secretBytes = reader.readBytes();
        case 2 when wireType == 2:
          final raw = reader.readBytes();
          if (raw != null) name = utf8.decode(raw, allowMalformed: true).trim();
        case 3 when wireType == 2:
          final raw = reader.readBytes();
          if (raw != null) issuer = utf8.decode(raw, allowMalformed: true).trim();
        case 4 when wireType == 0:
          algCode = reader.readVarint() ?? 1;
        case 5 when wireType == 0:
          digitsCode = reader.readVarint() ?? 1;
        case 6 when wireType == 0:
          otpType = reader.readVarint() ?? 2;
        default:
          if (!reader.skipField(wireType)) {
            return (account: null, isHotp: false);
          }
      }
    }

    // Migration OtpType: 1 = HOTP, 2 = TOTP (0 = unspecified -> treat as TOTP).
    if (otpType == 1) {
      return (account: null, isHotp: true);
    }

    if (secretBytes == null || secretBytes.isEmpty) {
      return (account: null, isHotp: false);
    }
    final secret = TotpEngine.encodeBase32(secretBytes);
    if (secret.isEmpty) {
      return (account: null, isHotp: false);
    }

    var accountName = name;
    final colonIdx = name.indexOf(':');
    if (colonIdx > 0) {
      final prefix = name.substring(0, colonIdx).trim();
      final rest = name.substring(colonIdx + 1).trim();
      if (issuer.isEmpty) issuer = prefix;
      accountName = rest.isNotEmpty ? rest : prefix;
    }
    if (issuer.isEmpty && accountName.isEmpty) {
      issuer = 'Google Authenticator';
    } else if (issuer.isEmpty) {
      issuer = accountName;
      accountName = '';
    }

    // Algorithm enum: 1 = SHA1, 2 = SHA256, 3 = SHA512.
    final algorithm = switch (algCode) {
      2 => TotpAlgorithm.sha256,
      3 => TotpAlgorithm.sha512,
      _ => TotpAlgorithm.sha1,
    };

    // DigitCount enum: 1 = SIX (6), 2 = EIGHT (8).
    final digits = digitsCode == 2 ? 8 : 6;
    final now = DateTime.now().toUtc();

    return (
      account: TotpAccount(
        id: generateId(),
        issuer: issuer,
        accountName: accountName,
        secret: secret,
        algorithm: algorithm,
        digits: digits,
        period: 30,
        createdAt: now,
        updatedAt: now,
      ),
      isHotp: false,
    );
  }
}

class _ProtoReader {
  final Uint8List _data;
  int _pos = 0;

  _ProtoReader(this._data);

  bool get isAtEnd => _pos >= _data.length;

  int? readVarint() {
    var result = 0;
    var shift = 0;
    while (_pos < _data.length) {
      final byte = _data[_pos++];
      result |= (byte & 0x7f) << shift;
      if ((byte & 0x80) == 0) {
        return result;
      }
      shift += 7;
      if (shift > 63) return null;
    }
    return null;
  }

  Uint8List? readBytes() {
    final len = readVarint();
    if (len == null || len < 0 || _pos + len > _data.length) return null;
    final slice = Uint8List.sublistView(_data, _pos, _pos + len);
    _pos += len;
    return slice;
  }

  bool skipField(int wireType) {
    switch (wireType) {
      case 0:
        return readVarint() != null;
      case 1:
        if (_pos + 8 > _data.length) return false;
        _pos += 8;
        return true;
      case 2:
        return readBytes() != null;
      case 5:
        if (_pos + 4 > _data.length) return false;
        _pos += 4;
        return true;
      default:
        return false;
    }
  }
}

