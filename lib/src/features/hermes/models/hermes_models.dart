import 'package:intl/intl.dart';

enum HermesAttachmentKind { image, audio, file }

class HermesAttachment {
  final String id;
  final HermesAttachmentKind kind;
  final String name;
  final String path;
  final int size;
  final String mimeType;
  final int? durationMs;

  const HermesAttachment({
    required this.id,
    required this.kind,
    required this.name,
    required this.path,
    this.size = 0,
    this.mimeType = 'application/octet-stream',
    this.durationMs,
  });

  String get formattedDuration {
    final ms = durationMs ?? 0;
    final secs = (ms / 1000).round();
    final m = secs ~/ 60;
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'name': name,
        'path': path,
        'size': size,
        'mimeType': mimeType,
        'durationMs': durationMs,
      };

  factory HermesAttachment.fromJson(Map<String, dynamic> json) {
    final kindStr = (json['kind'] as String?) ?? 'file';
    final kind = HermesAttachmentKind.values.firstWhere(
      (k) => k.name == kindStr,
      orElse: () => HermesAttachmentKind.file,
    );
    return HermesAttachment(
      id: (json['id'] as String?) ?? '',
      kind: kind,
      name: (json['name'] as String?) ?? 'file',
      path: (json['path'] as String?) ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      mimeType: (json['mimeType'] as String?) ?? 'application/octet-stream',
      durationMs: (json['durationMs'] as num?)?.toInt(),
    );
  }
}

class HermesMessage {
  final String id;
  final String role; // 'user' | 'assistant'
  final String text;
  final DateTime timestamp;
  final List<HermesAttachment> attachments;
  final bool isStreaming;
  final String? error;

  const HermesMessage({
    required this.id,
    required this.role,
    required this.text,
    required this.timestamp,
    this.attachments = const [],
    this.isStreaming = false,
    this.error,
  });

  bool get isUser => role == 'user';

  String get clockLabel => DateFormat('HH:mm').format(timestamp.toLocal());

  HermesMessage copyWith({
    String? text,
    List<HermesAttachment>? attachments,
    bool? isStreaming,
    String? error,
    bool clearError = false,
  }) {
    return HermesMessage(
      id: id,
      role: role,
      text: text ?? this.text,
      timestamp: timestamp,
      attachments: attachments ?? this.attachments,
      isStreaming: isStreaming ?? this.isStreaming,
      error: clearError ? null : (error ?? this.error),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role,
        'text': text,
        'timestamp': timestamp.toIso8601String(),
        'attachments': attachments.map((a) => a.toJson()).toList(),
        'error': error,
      };

  factory HermesMessage.fromJson(Map<String, dynamic> json) {
    final rawAtt = json['attachments'];
    final atts = rawAtt is List
        ? rawAtt
            .whereType<Map<String, dynamic>>()
            .map(HermesAttachment.fromJson)
            .toList()
        : <HermesAttachment>[];
    return HermesMessage(
      id: (json['id'] as String?) ?? '',
      role: (json['role'] as String?) ?? 'user',
      text: (json['text'] as String?) ?? '',
      timestamp: DateTime.tryParse((json['timestamp'] as String?) ?? '') ??
          DateTime.now(),
      attachments: atts,
      error: json['error'] as String?,
    );
  }
}

class HermesSession {
  final String id;
  final String title;
  final String model;
  final String source; // 'chat' | 'cron'
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<HermesMessage> messages;

  const HermesSession({
    required this.id,
    required this.title,
    this.model = 'hermes-agent',
    this.source = 'chat',
    required this.createdAt,
    required this.updatedAt,
    this.messages = const [],
  });

  bool get isCron => source == 'cron';

  String get updatedLabel {
    final now = DateTime.now();
    final local = updatedAt.toLocal();
    if (local.year == now.year &&
        local.month == now.month &&
        local.day == now.day) {
      return DateFormat('HH:mm').format(local);
    }
    return DateFormat('MMM d').format(local);
  }

  HermesSession copyWith({
    String? title,
    String? model,
    String? source,
    DateTime? updatedAt,
    List<HermesMessage>? messages,
  }) {
    return HermesSession(
      id: id,
      title: title ?? this.title,
      model: model ?? this.model,
      source: source ?? this.source,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      messages: messages ?? this.messages,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'model': model,
        'source': source,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'messages': messages.map((m) => m.toJson()).toList(),
      };

  factory HermesSession.fromJson(Map<String, dynamic> json) {
    final rawMsgs = json['messages'];
    final msgs = rawMsgs is List
        ? rawMsgs
            .whereType<Map<String, dynamic>>()
            .map(HermesMessage.fromJson)
            .toList()
        : <HermesMessage>[];
    return HermesSession(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'New Session',
      model: (json['model'] as String?) ?? 'hermes-agent',
      source: (json['source'] as String?) ?? 'chat',
      createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse((json['updatedAt'] as String?) ?? '') ??
          DateTime.now(),
      messages: msgs,
    );
  }
}

