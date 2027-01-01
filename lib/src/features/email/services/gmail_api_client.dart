import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:rexon_home/src/features/email/models/email_models.dart';

class GmailListResult {
  final List<EmailMessage> messages;
  final String? nextPageToken;

  const GmailListResult({
    required this.messages,
    this.nextPageToken,
  });
}

class GmailApiException implements Exception {
  final String message;
  final int? statusCode;

  const GmailApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class GmailApiClient {
  static const String _base = 'https://gmail.googleapis.com/gmail/v1/users/me';

  final Dio _dio;

  GmailApiClient({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 30),
                sendTimeout: const Duration(minutes: 2),
              ),
            );

  void close() => _dio.close();

  String _extractError(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map<String, dynamic>) {
        final err = data['error'];
        if (err is Map<String, dynamic>) {
          final msg = err['message'] as String?;
          if (msg != null && msg.isNotEmpty) return msg;
        }
      }
      final code = error.response?.statusCode;
      if (code == 401 || code == 403) {
        return 'Gmail permission required or expired ($code). Grant Mail access to continue.';
      }
      if (code != null) return 'Gmail request failed (HTTP $code).';
      return error.message ?? 'Network error communicating with Gmail.';
    }
    return error.toString();
  }

  Future<GmailListResult> listMessages(
    Map<String, String> headers, {
    EmailFolder folder = EmailFolder.inbox,
    String searchQuery = '',
    String? pageToken,
    int maxResults = 25,
  }) async {
    try {
      final qParts = <String>[
        if (searchQuery.trim().isEmpty) folder.gmailQuery else searchQuery.trim(),
        if (searchQuery.trim().isNotEmpty && folder == EmailFolder.trash)
          'in:trash',
      ];

      final listRes = await _dio.get<Map<String, dynamic>>(
        '$_base/messages',
        queryParameters: <String, dynamic>{
          'maxResults': maxResults,
          'q': qParts.join(' '),
          if (folder == EmailFolder.trash) 'includeSpamTrash': 'true',
          if (pageToken != null && pageToken.isNotEmpty) 'pageToken': pageToken,
        },
        options: Options(headers: headers),
      );

      final rawMsgs = listRes.data?['messages'] as List<dynamic>? ?? const [];
      final ids = rawMsgs
          .whereType<Map<String, dynamic>>()
          .map((m) => m['id'] as String?)
          .whereType<String>()
          .toList();
      final nextToken = listRes.data?['nextPageToken'] as String?;

      if (ids.isEmpty) {
        return GmailListResult(messages: const [], nextPageToken: nextToken);
      }

      // Fetch metadata in small parallel batches to stay fast & friendly.
      final fetched = await Future.wait(
        ids.map((id) async {
          final res = await _dio.get<Map<String, dynamic>>(
            '$_base/messages/$id',
            queryParameters: const {
              'format': 'metadata',
              'metadataHeaders': [
                'Subject',
                'From',
                'To',
                'Cc',
                'Date',
                'Reply-To',
                'Message-ID',
              ],
            },
            options: Options(headers: headers),
          );
          return EmailMessage.fromGmailJson(res.data ?? const {});
        }),
      );

      return GmailListResult(messages: fetched, nextPageToken: nextToken);
    } catch (e) {
      final code = e is DioException ? e.response?.statusCode : null;
      throw GmailApiException(_extractError(e), statusCode: code);
    }
  }

  Future<EmailThread> getThread(
    Map<String, String> headers,
    String threadId,
  ) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '$_base/threads/$threadId',
        queryParameters: const {'format': 'full'},
        options: Options(headers: headers),
      );
      final rawMsgs = res.data?['messages'] as List<dynamic>? ?? const [];
      final parsed = rawMsgs
          .whereType<Map<String, dynamic>>()
          .map(EmailMessage.fromGmailJson)
          .toList();

      final resolvedMsgs = await Future.wait(
        parsed.map((m) => _resolveInlineImages(headers, m)),
      );
      return EmailThread(id: threadId, messages: resolvedMsgs);
    } catch (e) {
      final code = e is DioException ? e.response?.statusCode : null;
      throw GmailApiException(_extractError(e), statusCode: code);
    }
  }

  Future<EmailMessage> _resolveInlineImages(
    Map<String, String> headers,
    EmailMessage msg,
  ) async {
    final needCid = msg.htmlBody.contains(
      RegExp(r'cid:', caseSensitive: false),
    );
    final imageParts = msg.attachments
        .where((a) =>
            a.isImage &&
            a.sizeBytes <= 4 * 1024 * 1024 &&
            ((needCid && a.contentId != null) || !a.isInline))
        .toList();
    if (imageParts.isEmpty && !needCid) return msg;

    final cidMap = <String, String>{};
    final fetchedB64 = <String, String>{};

    await Future.wait(imageParts.map((att) async {
      try {
        var b64Url = att.inlineDataBase64Url;
        if ((b64Url == null || b64Url.isEmpty) && att.attachmentId.isNotEmpty) {
          final attRes = await _dio.get<Map<String, dynamic>>(
            '$_base/messages/${msg.id}/attachments/${att.attachmentId}',
            options: Options(headers: headers),
          );
          b64Url = attRes.data?['data'] as String?;
        }
        if (b64Url == null || b64Url.isEmpty) return;

        if (att.attachmentId.isNotEmpty) {
          fetchedB64[att.attachmentId] = b64Url;
        }
        if (att.contentId != null && att.contentId!.isNotEmpty) {
          final mime = att.mimeType.trim().toLowerCase();
          const allowedMimes = {
            'image/png',
            'image/jpeg',
            'image/jpg',
            'image/gif',
            'image/webp',
          };
          if (allowedMimes.contains(mime)) {
            final stdB64 = base64.encode(decodeBase64UrlBytes(b64Url));
            final uri = 'data:$mime;base64,$stdB64';
            cidMap[att.contentId!] = uri;
            cidMap[att.contentId!.toLowerCase()] = uri;
          }
        }
      } catch (_) {}
    }));

    final updatedHtml =
        cidMap.isEmpty ? msg.htmlBody : msg.htmlWithResolvedCids(cidMap);
    final updatedAttachments = [
      for (final att in msg.attachments)
        if (fetchedB64.containsKey(att.attachmentId) &&
            att.inlineDataBase64Url == null)
          EmailAttachment(
            attachmentId: att.attachmentId,
            filename: att.filename,
            mimeType: att.mimeType,
            sizeBytes: att.sizeBytes,
            contentId: att.contentId,
            isInline: att.isInline,
            inlineDataBase64Url: fetchedB64[att.attachmentId],
          )
        else
          att,
    ];

    return msg.copyWith(
      htmlBody: updatedHtml,
      attachments: updatedAttachments,
    );
  }

  Future<void> downloadAttachment(
    Map<String, String> headers, {
    required String messageId,
    required String attachmentId,
    required String destinationPath,
  }) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '$_base/messages/$messageId/attachments/$attachmentId',
        options: Options(headers: headers),
      );
      final rawData = res.data?['data'] as String? ?? '';
      if (rawData.isEmpty) {
        throw const GmailApiException('Attachment payload was empty.');
      }
      final bytes = decodeBase64UrlBytes(rawData);
      await File(destinationPath).writeAsBytes(bytes, flush: true);
    } catch (e) {
      if (e is GmailApiException) rethrow;
      final code = e is DioException ? e.response?.statusCode : null;
      throw GmailApiException(_extractError(e), statusCode: code);
    }
  }

  Future<EmailMessage> modifyLabels(
    Map<String, String> headers, {
    required String messageId,
    List<String> addLabels = const [],
    List<String> removeLabels = const [],
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '$_base/messages/$messageId/modify',
        data: <String, dynamic>{
          if (addLabels.isNotEmpty) 'addLabelIds': addLabels,
          if (removeLabels.isNotEmpty) 'removeLabelIds': removeLabels,
        },
        options: Options(
          headers: <String, String>{
            ...headers,
            'Content-Type': 'application/json; charset=UTF-8',
          },
        ),
      );
      final updatedLabels =
          (res.data?['labelIds'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList();
      return EmailMessage(
        id: messageId,
        threadId: (res.data?['threadId'] as String?) ?? '',
        subject: '',
        from: '',
        labelIds: updatedLabels,
      );
    } catch (e) {
      final code = e is DioException ? e.response?.statusCode : null;
      throw GmailApiException(_extractError(e), statusCode: code);
    }
  }

  /// Modifies labels on multiple messages at once via Gmail `batchModify`.
  Future<void> batchModifyLabels(
    Map<String, String> headers, {
    required List<String> messageIds,
    List<String> addLabels = const [],
    List<String> removeLabels = const [],
  }) async {
    if (messageIds.isEmpty) return;
    try {
      await _dio.post<void>(
        '$_base/messages/batchModify',
        data: <String, dynamic>{
          'ids': messageIds,
          if (addLabels.isNotEmpty) 'addLabelIds': addLabels,
          if (removeLabels.isNotEmpty) 'removeLabelIds': removeLabels,
        },
        options: Options(
          headers: <String, String>{
            ...headers,
            'Content-Type': 'application/json; charset=UTF-8',
          },
        ),
      );
    } catch (e) {
      final code = e is DioException ? e.response?.statusCode : null;
      throw GmailApiException(_extractError(e), statusCode: code);
    }
  }

  Future<void> trashMessage(Map<String, String> headers, String messageId) async {
    try {
      await _dio.post<Map<String, dynamic>>(
        '$_base/messages/$messageId/trash',
        options: Options(headers: headers),
      );
    } catch (e) {
      final code = e is DioException ? e.response?.statusCode : null;
      throw GmailApiException(_extractError(e), statusCode: code);
    }
  }

  Future<void> untrashMessage(
      Map<String, String> headers, String messageId) async {
    try {
      await _dio.post<Map<String, dynamic>>(
        '$_base/messages/$messageId/untrash',
        options: Options(headers: headers),
      );
    } catch (e) {
      final code = e is DioException ? e.response?.statusCode : null;
      throw GmailApiException(_extractError(e), statusCode: code);
    }
  }

  Future<void> sendMessage(
    Map<String, String> headers, {
    required String fromEmail,
    required String to,
    String cc = '',
    String bcc = '',
    required String subject,
    required String body,
    String? threadId,
    String? inReplyTo,
    List<File> attachments = const [],
    List<String>? attachmentNames,
  }) async {
    try {
      final raw = await buildRawRfc2822Email(
        fromEmail: fromEmail,
        to: to,
        cc: cc,
        bcc: bcc,
        subject: subject,
        body: body,
        inReplyTo: inReplyTo,
        attachments: attachments,
        attachmentNames: attachmentNames,
      );
      await _dio.post<Map<String, dynamic>>(
        '$_base/messages/send',
        data: <String, dynamic>{
          'raw': raw,
          if (threadId != null && threadId.isNotEmpty) 'threadId': threadId,
        },
        options: Options(
          headers: <String, String>{
            ...headers,
            'Content-Type': 'application/json; charset=UTF-8',
          },
        ),
      );
    } catch (e) {
      final code = e is DioException ? e.response?.statusCode : null;
      throw GmailApiException(_extractError(e), statusCode: code);
    }
  }

  Future<void> saveDraft(
    Map<String, String> headers, {
    required String fromEmail,
    String to = '',
    String cc = '',
    String bcc = '',
    String subject = '',
    String body = '',
    String? threadId,
    String? inReplyTo,
    List<File> attachments = const [],
    List<String>? attachmentNames,
  }) async {
    try {
      final raw = await buildRawRfc2822Email(
        fromEmail: fromEmail,
        to: to,
        cc: cc,
        bcc: bcc,
        subject: subject,
        body: body,
        inReplyTo: inReplyTo,
        attachments: attachments,
        attachmentNames: attachmentNames,
      );
      await _dio.post<Map<String, dynamic>>(
        '$_base/drafts',
        data: <String, dynamic>{
          'message': {
            'raw': raw,
            if (threadId != null && threadId.isNotEmpty) 'threadId': threadId,
          },
        },
        options: Options(
          headers: <String, String>{
            ...headers,
            'Content-Type': 'application/json; charset=UTF-8',
          },
        ),
      );
    } catch (e) {
      final code = e is DioException ? e.response?.statusCode : null;
      throw GmailApiException(_extractError(e), statusCode: code);
    }
  }
}

