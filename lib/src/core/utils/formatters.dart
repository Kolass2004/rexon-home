import 'dart:io';

import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

class Formatters {
  /// Constant-time string comparison to avoid timing side-channels on MAC/hash checks.
  static bool constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  /// Sanitizes an untrusted filename or single path segment to prevent path traversal (`../`).
  static String sanitizePathSegment(
    String raw, {
    String fallback = 'file',
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed == '.' || trimmed == '..') {
      return fallback;
    }
    var clean = trimmed
        .replaceAll(RegExp(r'[\x00-\x1f\x7f\\/:*?"<>|]+'), '_')
        .replaceAll('..', '_')
        .trim();
    while (clean.startsWith('.')) {
      clean = clean.substring(1).trim();
    }
    if (clean.isEmpty || clean == '.' || clean == '..') {
      return fallback;
    }
    return clean;
  }

  /// Verifies [childPath] stays cleanly contained under [parentPath] after normalization.
  static bool isPathWithin(String parentPath, String childPath) {
    final parentNorm = Directory(parentPath).absolute.uri.normalizePath().path;
    final childNorm = File(childPath).absolute.uri.normalizePath().path;
    final prefix = parentNorm.endsWith('/') ? parentNorm : '$parentNorm/';
    return childNorm.startsWith(prefix);
  }

  /// Allowlist check for external URL launches (`http`, `https`, `mailto`, `tel`).
  static bool isSafeExternalUri(Uri? uri) {
    if (uri == null || !uri.hasScheme) return false;
    final scheme = uri.scheme.toLowerCase();
    return scheme == 'https' ||
        scheme == 'http' ||
        scheme == 'mailto' ||
        scheme == 'tel';
  }

  /// Safely launches an external URL only if its scheme passes [isSafeExternalUri].
  static Future<bool> safeLaunchExternalUrl(
    String rawUrl, {
    LaunchMode mode = LaunchMode.externalApplication,
  }) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (!isSafeExternalUri(uri)) return false;
    try {
      return await launchUrl(uri!, mode: mode);
    } catch (_) {
      return false;
    }
  }
  /// Format byte counts to human readable strings (e.g. 1.2 MB, 45.6 KB).
  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const suffixes = ['B', 'KB', 'MB', 'GB', 'TB'];
    var i = (bytes.toString().length - 1) ~/ 3;
    if (i >= suffixes.length) i = suffixes.length - 1;
    var num = bytes / (1 << (i * 10));
    if (num >= 1000 && i < suffixes.length - 1) {
      num /= 1024;
      i++;
    }
    return '${num.toStringAsFixed(num >= 10 || i == 0 ? 0 : 1)} ${suffixes[i]}';
  }

  /// Format transfer speed (e.g. 3.4 MB/s).
  static String formatSpeed(double bytesPerSec) {
    if (bytesPerSec <= 0) return '0 B/s';
    return '${formatBytes(bytesPerSec.toInt())}/s';
  }

  /// Format estimated time remaining in human readable format.
  static String formatEta(double seconds) {
    if (seconds.isInfinite || seconds.isNaN || seconds <= 0) return '--:--';
    final secs = seconds.toInt();
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    final s = secs % 60;

    if (h > 0) {
      return '${h}h ${m}m';
    } else if (m > 0) {
      return '${m}m ${s}s';
    } else {
      return '${s}s';
    }
  }

  /// Format Unix epoch timestamp (seconds) to localized date string.
  static String formatDate(int timestampSeconds) {
    if (timestampSeconds <= 0) return 'Unknown';
    final dt = DateTime.fromMillisecondsSinceEpoch(timestampSeconds * 1000);
    return DateFormat('MMM d, y • HH:mm').format(dt);
  }

  /// Format ISO-8601 date string to readable local format.
  static String formatIsoDate(String? iso) {
    if (iso == null || iso.isEmpty) return 'Unknown';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso;
    return DateFormat('MMM d, y • HH:mm').format(dt);
  }

  /// Format time as HH:mm:ss.
  static String formatClockTime(DateTime dt) {
    return DateFormat('HH:mm:ss').format(dt.toLocal());
  }
}

