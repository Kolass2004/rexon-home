import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:mime/mime.dart';
import 'package:rexon_home/src/features/home/models/home_models.dart';

enum EmailFolder {
  inbox('Inbox', 'in:inbox'),
  unread('Unread', 'in:inbox is:unread'),
  starred('Starred', 'is:starred'),
  sent('Sent', 'in:sent'),
  drafts('Drafts', 'in:drafts'),
  trash('Trash', 'in:trash');

  final String label;
  final String gmailQuery;

  const EmailFolder(this.label, this.gmailQuery);
}

@immutable
class EmailAttachment {
  final String attachmentId;
  final String filename;
  final String mimeType;
  final int sizeBytes;
  final String? contentId;
  final bool isInline;
  final String? inlineDataBase64Url;

  const EmailAttachment({
    required this.attachmentId,
    required this.filename,
    required this.mimeType,
    required this.sizeBytes,
    this.contentId,
    this.isInline = false,
    this.inlineDataBase64Url,
  });

  bool get isImage => mimeType.toLowerCase().startsWith('image/');

  Map<String, dynamic> toJson({bool includeInlineData = false}) => {
        'attachmentId': attachmentId,
        'filename': filename,
        'mimeType': mimeType,
        'sizeBytes': sizeBytes,
        if (contentId != null) 'contentId': contentId,
        if (isInline) 'isInline': true,
        if (includeInlineData &&
            inlineDataBase64Url != null &&
            inlineDataBase64Url!.isNotEmpty &&
            inlineDataBase64Url!.length <= 512 * 1024)
          'inlineDataBase64Url': inlineDataBase64Url,
      };

  factory EmailAttachment.fromJson(Map<String, dynamic> json) {
    return EmailAttachment(
      attachmentId: (json['attachmentId'] as String?) ?? '',
      filename: (json['filename'] as String?) ?? 'attachment',
      mimeType: (json['mimeType'] as String?) ?? 'application/octet-stream',
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      contentId: json['contentId'] as String?,
      isInline: json['isInline'] == true,
      inlineDataBase64Url: json['inlineDataBase64Url'] as String?,
    );
  }
}

@immutable
class EmailMessage {
  final String id;
  final String threadId;
  final String subject;
  final String from;
  final String to;
  final String cc;
  final String replyTo;
  final String messageIdHeader;
  final String snippet;
  final String plainBody;
  final String htmlBody;
  final DateTime? receivedAt;
  final List<String> labelIds;
  final List<EmailAttachment> attachments;

  const EmailMessage({
    required this.id,
    required this.threadId,
    required this.subject,
    required this.from,
    this.to = '',
    this.cc = '',
    this.replyTo = '',
    this.messageIdHeader = '',
    this.snippet = '',
    this.plainBody = '',
    this.htmlBody = '',
    this.receivedAt,
    this.labelIds = const [],
    this.attachments = const [],
  });

  bool get isUnread => labelIds.contains('UNREAD');
  bool get isStarred => labelIds.contains('STARRED');
  bool get isInInbox => labelIds.contains('INBOX');
  bool get isTrash => labelIds.contains('TRASH');
  bool get isSent => labelIds.contains('SENT');
  bool get isDraft => labelIds.contains('DRAFT');
  bool get hasAttachments => visibleAttachments.isNotEmpty;
  bool get hasHtmlContent => htmlBody.trim().isNotEmpty;

  /// Non-CID user-facing attachments (or inline attachments with filenames that aren't just embedded CID logos).
  List<EmailAttachment> get visibleAttachments => attachments
      .where((a) => !a.isInline || (a.contentId == null && a.filename.isNotEmpty))
      .toList();

  /// Replaces `cid:...` references inside [htmlBody] with embedded `data:` URIs.
  String htmlWithResolvedCids(Map<String, String> cidToDataUri) {
    if (htmlBody.isEmpty || cidToDataUri.isEmpty) return htmlBody;
    return htmlBody.replaceAllMapped(
      RegExp(r'cid:([^\s"\x27>)]+)', caseSensitive: false),
      (m) {
        final rawCid = m.group(1) ?? '';
        final decoded = Uri.decodeComponent(rawCid);
        return cidToDataUri[rawCid] ??
            cidToDataUri[decoded] ??
            cidToDataUri[rawCid.toLowerCase()] ??
            m.group(0)!;
      },
    );
  }

  String get senderDisplayName => parseSenderName(from);
  String get senderEmail => parseSenderEmail(from);

  String get listDateLabel {
    final dt = receivedAt?.toLocal();
    if (dt == null) return '';
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return DateFormat('HH:mm').format(dt);
    }
    if (dt.year == now.year) {
      return DateFormat('MMM d').format(dt);
    }
    return DateFormat('dd/MM/yy').format(dt);
  }

  String get fullDateLabel {
    final dt = receivedAt?.toLocal();
    if (dt == null) return '';
    return DateFormat('EEE, MMM d, y • HH:mm').format(dt);
  }

  String get replyAddress =>
      replyTo.trim().isNotEmpty ? replyTo.trim() : from.trim();

  String get displayMarkdownBody {
    final plain = plainBody.trim();
    if (htmlBody.trim().isNotEmpty) {
      final converted = htmlToReadableMarkdown(htmlBody);
      if (converted.isNotEmpty &&
          (plain.isEmpty || converted.length >= (plain.length * 0.6))) {
        return converted;
      }
    }
    if (plain.isNotEmpty) return plain;
    return snippet;
  }

  String openInGmailUrl({String? accountEmail}) {
    final item = GmailMessageItem(
      id: id,
      threadId: threadId,
      subject: subject,
      from: from,
      snippet: snippet,
      dateLabel: listDateLabel,
      isUnread: isUnread,
    );
    return item.openUrl(accountEmail: accountEmail);
  }

  EmailMessage copyWith({
    List<String>? labelIds,
    String? plainBody,
    String? htmlBody,
    List<EmailAttachment>? attachments,
  }) {
    return EmailMessage(
      id: id,
      threadId: threadId,
      subject: subject,
      from: from,
      to: to,
      cc: cc,
      replyTo: replyTo,
      messageIdHeader: messageIdHeader,
      snippet: snippet,
      plainBody: plainBody ?? this.plainBody,
      htmlBody: htmlBody ?? this.htmlBody,
      receivedAt: receivedAt,
      labelIds: labelIds ?? this.labelIds,
      attachments: attachments ?? this.attachments,
    );
  }

  Map<String, dynamic> toCacheJson({bool includeBody = false}) => {
        'id': id,
        'threadId': threadId,
        'subject': subject,
        'from': from,
        'to': to,
        'cc': cc,
        'replyTo': replyTo,
        'messageIdHeader': messageIdHeader,
        'snippet': snippet,
        if (includeBody && plainBody.isNotEmpty) 'plainBody': plainBody,
        if (includeBody && htmlBody.isNotEmpty) 'htmlBody': htmlBody,
        'receivedAt': receivedAt?.toIso8601String(),
        'labelIds': labelIds,
        'attachments': [
          for (final a in attachments) a.toJson(includeInlineData: includeBody),
        ],
      };

  factory EmailMessage.fromCacheJson(Map<String, dynamic> json) {
    return EmailMessage(
      id: (json['id'] as String?) ?? '',
      threadId: (json['threadId'] as String?) ?? '',
      subject: (json['subject'] as String?) ?? '(No subject)',
      from: (json['from'] as String?) ?? 'Unknown',
      to: (json['to'] as String?) ?? '',
      cc: (json['cc'] as String?) ?? '',
      replyTo: (json['replyTo'] as String?) ?? '',
      messageIdHeader: (json['messageIdHeader'] as String?) ?? '',
      snippet: (json['snippet'] as String?) ?? '',
      plainBody: (json['plainBody'] as String?) ?? '',
      htmlBody: (json['htmlBody'] as String?) ?? '',
      receivedAt: json['receivedAt'] != null
          ? DateTime.tryParse(json['receivedAt'] as String)
          : null,
      labelIds: (json['labelIds'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      attachments: (json['attachments'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(EmailAttachment.fromJson)
          .toList(),
    );
  }

  factory EmailMessage.fromGmailJson(Map<String, dynamic> data) {
    final payload = data['payload'] as Map<String, dynamic>? ?? const {};
    final hdrs = (payload['headers'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>();

    String headerVal(String name) {
      final lower = name.toLowerCase();
      for (final h in hdrs) {
        if ((h['name'] as String?)?.toLowerCase() == lower) {
          return (h['value'] as String?) ?? '';
        }
      }
      return '';
    }

    final plainBuf = StringBuffer();
    final htmlBuf = StringBuffer();
    final attachments = <EmailAttachment>[];

    void walkPart(Map<String, dynamic> part) {
      final mime = (part['mimeType'] as String? ?? '').toLowerCase();
      final filename = (part['filename'] as String? ?? '').trim();
      final body = part['body'] as Map<String, dynamic>? ?? const {};
      final attachmentId = (body['attachmentId'] as String? ?? '').trim();
      final rawData = (body['data'] as String? ?? '').trim();
      final size = (body['size'] as num?)?.toInt() ?? 0;

      final partHeaders = (part['headers'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>();
      String partHeader(String name) {
        final lower = name.toLowerCase();
        for (final h in partHeaders) {
          if ((h['name'] as String?)?.toLowerCase() == lower) {
            return (h['value'] as String?) ?? '';
          }
        }
        return '';
      }

      final cidRaw = partHeader('Content-ID').trim();
      final cidClean = cidRaw.replaceAll('<', '').replaceAll('>', '').trim();
      final disp = partHeader('Content-Disposition').toLowerCase();
      final isInline = disp.startsWith('inline') || cidClean.isNotEmpty;

      if (filename.isNotEmpty || attachmentId.isNotEmpty || cidClean.isNotEmpty) {
        if (attachmentId.isNotEmpty || rawData.isNotEmpty) {
          attachments.add(
            EmailAttachment(
              attachmentId: attachmentId,
              filename: filename.isNotEmpty
                  ? filename
                  : (cidClean.isNotEmpty ? cidClean : 'attachment'),
              mimeType: mime.isNotEmpty ? mime : 'application/octet-stream',
              sizeBytes: size,
              contentId: cidClean.isNotEmpty ? cidClean : null,
              isInline: isInline,
              inlineDataBase64Url: rawData.isNotEmpty ? rawData : null,
            ),
          );
        }
      } else if (rawData.isNotEmpty) {
        final decoded = decodeBase64UrlUtf8(rawData);
        if (mime == 'text/plain') {
          if (plainBuf.isNotEmpty) plainBuf.writeln();
          plainBuf.write(decoded);
        } else if (mime == 'text/html') {
          if (htmlBuf.isNotEmpty) htmlBuf.writeln();
          htmlBuf.write(decoded);
        } else if (mime.isEmpty || mime.startsWith('text/')) {
          if (plainBuf.isNotEmpty) plainBuf.writeln();
          plainBuf.write(decoded);
        }
      }

      final nested = part['parts'] as List<dynamic>? ?? const [];
      for (final child in nested) {
        if (child is Map<String, dynamic>) {
          walkPart(child);
        } else if (child is Map) {
          walkPart(Map<String, dynamic>.from(child));
        }
      }
    }

    if (payload.isNotEmpty) {
      walkPart(payload);
    }

    final internalMs = int.tryParse('${data['internalDate'] ?? ''}');
    final receivedAt = internalMs != null
        ? DateTime.fromMillisecondsSinceEpoch(internalMs)
        : null;
    final subjectRaw = headerVal('Subject').trim();

    return EmailMessage(
      id: (data['id'] as String?) ?? '',
      threadId: (data['threadId'] as String?) ?? '',
      subject: subjectRaw.isEmpty ? '(No subject)' : subjectRaw,
      from: headerVal('From').trim().isEmpty
          ? 'Unknown'
          : headerVal('From').trim(),
      to: headerVal('To').trim(),
      cc: headerVal('Cc').trim(),
      replyTo: headerVal('Reply-To').trim(),
      messageIdHeader: headerVal('Message-ID').trim(),
      snippet: decodeHtmlEntities((data['snippet'] as String?) ?? ''),
      plainBody: plainBuf.toString(),
      htmlBody: htmlBuf.toString(),
      receivedAt: receivedAt,
      labelIds: (data['labelIds'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      attachments: attachments,
    );
  }
}

@immutable
class EmailThread {
  final String id;
  final List<EmailMessage> messages;

  const EmailThread({
    required this.id,
    required this.messages,
  });

  EmailMessage get latest => messages.last;
  bool get isUnread => messages.any((m) => m.isUnread);
  bool get isStarred => messages.any((m) => m.isStarred);

  Map<String, dynamic> toCacheJson() => {
        'id': id,
        'messages': [
          for (final m in messages) m.toCacheJson(includeBody: true),
        ],
      };

  factory EmailThread.fromCacheJson(Map<String, dynamic> json) {
    final rawMsgs = json['messages'] as List<dynamic>? ?? const [];
    return EmailThread(
      id: (json['id'] as String?) ?? '',
      messages: rawMsgs
          .whereType<Map<String, dynamic>>()
          .map(EmailMessage.fromCacheJson)
          .toList(),
    );
  }
}

String parseSenderName(String raw) {
  final trimmed = raw.trim();
  final idx = trimmed.indexOf('<');
  if (idx > 0) {
    final name = trimmed.substring(0, idx).replaceAll('"', '').trim();
    if (name.isNotEmpty) return name;
  }
  return trimmed.replaceAll('<', '').replaceAll('>', '').trim();
}

String parseSenderEmail(String raw) {
  final match = RegExp(r'<([^>]+)>').firstMatch(raw);
  if (match != null) return match.group(1)!.trim();
  return raw.trim();
}

Uint8List decodeBase64UrlBytes(String raw) {
  final normalized = raw.replaceAll('-', '+').replaceAll('_', '/');
  final pad = (4 - normalized.length % 4) % 4;
  return base64.decode('$normalized${'=' * pad}');
}

String decodeBase64UrlUtf8(String raw) {
  if (raw.isEmpty) return '';
  try {
    return utf8.decode(decodeBase64UrlBytes(raw), allowMalformed: true);
  } catch (_) {
    return '';
  }
}

String encodeBase64UrlBytes(List<int> bytes) {
  return base64Url.encode(bytes).replaceAll('=', '');
}

String decodeHtmlEntities(String input) {
  return input
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&#x27;', "'")
      .replaceAll('&#x2F;', '/');
}

/// Converts HTML email bodies into clean structured Markdown compatible with
/// [MarkdownBlocksView] while stripping hidden styles/scripts cleanly.
String htmlToReadableMarkdown(String html) {
  var s = html;
  // Strip style, script, head tags completely.
  s = s.replaceAll(
    RegExp(r'<(style|script|head)\b[^>]*>[\s\S]*?</\1>', caseSensitive: false),
    '',
  );
  // Anchor tags -> Markdown links
  s = s.replaceAllMapped(
    RegExp(
      r'<a\b[^>]*href=["\x27]([^"\x27]+)["\x27][^>]*>([\s\S]*?)</a>',
      caseSensitive: false,
    ),
    (m) {
      final url = m.group(1)?.trim() ?? '';
      final lowerUrl = url.toLowerCase();
      final inner =
          m.group(2)?.replaceAll(RegExp(r'<[^>]+>'), '').trim() ?? '';
      if (url.isEmpty ||
          lowerUrl.startsWith('javascript:') ||
          lowerUrl.startsWith('vbscript:') ||
          lowerUrl.startsWith('data:')) {
        return inner;
      }
      final label = inner.isEmpty ? url : inner;
      return '[$label]($url)';
    },
  );
  // Headings
  for (var level = 1; level <= 3; level++) {
    final hashes = '#' * level;
    s = s.replaceAllMapped(
      RegExp('<h$level\\b[^>]*>([\\s\\S]*?)</h$level>', caseSensitive: false),
      (m) => '\n\n$hashes ${m.group(1)!.replaceAll(RegExp(r'<[^>]+>'), '').trim()}\n\n',
    );
  }
  // Inline formatting
  s = s.replaceAllMapped(
    RegExp(r'<(b|strong)\b[^>]*>([\s\S]*?)</\1>', caseSensitive: false),
    (m) {
      final t = m.group(2)?.trim() ?? '';
      return t.isEmpty ? '' : '**$t**';
    },
  );
  s = s.replaceAllMapped(
    RegExp(r'<(i|em)\b[^>]*>([\s\S]*?)</\1>', caseSensitive: false),
    (m) {
      final t = m.group(2)?.trim() ?? '';
      return t.isEmpty ? '' : '*$t*';
    },
  );
  // List items & structural breaks
  s = s.replaceAll(
    RegExp(r'<li\b[^>]*>', caseSensitive: false),
    '\n- ',
  );
  s = s.replaceAll(
    RegExp(r'<br\s*/?>', caseSensitive: false),
    '\n',
  );
  s = s.replaceAll(
    RegExp(r'</(p|div|tr|blockquote|h[4-6]|li)>', caseSensitive: false),
    '\n\n',
  );
  // Remove remaining HTML tags
  s = s.replaceAll(RegExp(r'<[^>]+>'), '');
  s = decodeHtmlEntities(s);
  // Collapse excessive blank lines & trailing spaces
  s = s.replaceAll(RegExp(r'[ \t]+\n'), '\n');
  s = s.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return s.trim();
}

String _sanitizeHeaderValue(String raw) {
  return raw.replaceAll(RegExp(r'[\r\n\x00]+'), ' ').trim();
}

String _encodeRfc2047Header(String text) {
  final clean = _sanitizeHeaderValue(text);
  final isAscii = clean.codeUnits.every((u) => u >= 32 && u <= 126);
  if (isAscii) return clean;
  return '=?UTF-8?B?${base64.encode(utf8.encode(clean))}?=';
}

/// Builds a base64url-encoded RFC 2822 raw email payload (supports multipart attachments).
Future<String> buildRawRfc2822Email({
  required String fromEmail,
  required String to,
  String cc = '',
  String bcc = '',
  required String subject,
  required String body,
  String? inReplyTo,
  List<File> attachments = const [],
  List<String>? attachmentNames,
}) async {
  final buf = StringBuffer();
  final cleanFrom = _sanitizeHeaderValue(fromEmail);
  final cleanTo = _sanitizeHeaderValue(to);
  final cleanCc = _sanitizeHeaderValue(cc);
  final cleanBcc = _sanitizeHeaderValue(bcc);
  final cleanReplyTo = inReplyTo != null ? _sanitizeHeaderValue(inReplyTo) : '';

  if (cleanFrom.isNotEmpty) {
    buf.writeln('From: $cleanFrom');
  }
  buf.writeln('To: $cleanTo');
  if (cleanCc.isNotEmpty) buf.writeln('Cc: $cleanCc');
  if (cleanBcc.isNotEmpty) buf.writeln('Bcc: $cleanBcc');
  buf.writeln('Subject: ${_encodeRfc2047Header(subject)}');
  if (cleanReplyTo.isNotEmpty) {
    buf.writeln('In-Reply-To: $cleanReplyTo');
    buf.writeln('References: $cleanReplyTo');
  }
  buf.writeln('MIME-Version: 1.0');

  if (attachments.isEmpty) {
    buf.writeln('Content-Type: text/plain; charset="UTF-8"');
    buf.writeln('Content-Transfer-Encoding: base64');
    buf.writeln();
    buf.writeln(base64.encode(utf8.encode(body)));
  } else {
    final boundary = 'rexon_boundary_${DateTime.now().microsecondsSinceEpoch}';
    buf.writeln('Content-Type: multipart/mixed; boundary="$boundary"');
    buf.writeln();

    // Text part
    buf.writeln('--$boundary');
    buf.writeln('Content-Type: text/plain; charset="UTF-8"');
    buf.writeln('Content-Transfer-Encoding: base64');
    buf.writeln();
    buf.writeln(base64.encode(utf8.encode(body)));

    // Attachments
    for (var i = 0; i < attachments.length; i++) {
      final file = attachments[i];
      final filename = (attachmentNames != null && i < attachmentNames.length)
          ? attachmentNames[i]
          : file.uri.pathSegments.last;
      final mimeType = lookupMimeType(filename) ?? 'application/octet-stream';
      final bytes = await file.readAsBytes();
      final safeName = _sanitizeHeaderValue(filename)
          .replaceAll(RegExp(r'["\\/]+'), '_');

      buf.writeln('--$boundary');
      buf.writeln('Content-Type: $mimeType; name="$safeName"');
      buf.writeln('Content-Disposition: attachment; filename="$safeName"');
      buf.writeln('Content-Transfer-Encoding: base64');
      buf.writeln();
      buf.writeln(base64.encode(bytes));
    }
    buf.writeln('--$boundary--');
  }

  return encodeBase64UrlBytes(utf8.encode(buf.toString()));
}

