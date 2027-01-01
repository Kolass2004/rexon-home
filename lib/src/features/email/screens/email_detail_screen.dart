import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/core/widgets/markdown_blocks_view.dart';
import 'package:rexon_home/src/features/email/models/email_models.dart';
import 'package:rexon_home/src/features/email/providers/email_provider.dart';
import 'package:rexon_home/src/features/email/screens/email_compose_screen.dart';
import 'package:rexon_home/src/features/email/widgets/email_sender_avatar.dart';
import 'package:rexon_home/src/features/email/widgets/html_email_view.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';

class EmailDetailScreen extends ConsumerStatefulWidget {
  final EmailMessage initialMessage;

  const EmailDetailScreen({
    super.key,
    required this.initialMessage,
  });

  @override
  ConsumerState<EmailDetailScreen> createState() => _EmailDetailScreenState();
}

class _EmailDetailScreenState extends ConsumerState<EmailDetailScreen> {
  static const _gmailChannel = MethodChannel('rexon_home/gmail');

  EmailThread? _thread;
  bool _loading = true;
  String? _error;
  final Set<String> _expandedMessageIds = {};
  final Set<String> _expandedHeaderIds = {};
  String? _downloadingAttachmentId;
  bool _darkInvert = false;

  @override
  void initState() {
    super.initState();
    _expandedMessageIds.add(widget.initialMessage.id);
    unawaited(_initFromCacheThenRevalidate());
  }

  Future<void> _initFromCacheThenRevalidate() async {
    final tid = widget.initialMessage.threadId.isNotEmpty
        ? widget.initialMessage.threadId
        : widget.initialMessage.id;
    final notifier = ref.read(emailProvider.notifier);
    final cached =
        notifier.getCachedThread(tid) ?? await notifier.loadCachedThread(tid);
    if (!mounted) return;
    if (cached != null && cached.messages.isNotEmpty) {
      setState(() {
        _thread = cached;
        _loading = false;
        _expandedMessageIds.add(cached.messages.last.id);
      });
      if (notifier.isThreadStale(tid)) {
        unawaited(_loadThread(forceRefresh: true, silent: true));
      }
    } else {
      await _loadThread();
    }
  }

  Future<void> _loadThread({
    bool forceRefresh = false,
    bool silent = false,
  }) async {
    if (!silent && _thread == null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else if (!silent) {
      setState(() => _error = null);
    }
    final tid = widget.initialMessage.threadId.isNotEmpty
        ? widget.initialMessage.threadId
        : widget.initialMessage.id;
    try {
      final thread = await ref.read(emailProvider.notifier).fetchThread(
            tid,
            messageId: widget.initialMessage.id,
            forceRefresh: forceRefresh,
          );
      if (!mounted) return;
      setState(() {
        _thread = thread;
        _loading = false;
        _error = null;
        if (thread.messages.isNotEmpty) {
          _expandedMessageIds.add(thread.messages.last.id);
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_thread == null) {
          _error = e.toString();
        }
      });
    }
  }

  List<EmailMessage> get _messages =>
      _thread?.messages ?? [widget.initialMessage];

  EmailMessage get _latest => _messages.last;

  Future<void> _openCompose(ComposeMode mode) async {
    final sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => EmailComposeScreen(
          mode: mode,
          original: _latest,
        ),
      ),
    );
    if (sent == true && mounted) {
      unawaited(_loadThread());
    }
  }

  Future<void> _openInGmailApp() async {
    final email = ref.read(googleAuthProvider).effectiveEmail;
    final url = _latest.openInGmailUrl(
      accountEmail: email.isEmpty ? null : email,
    );
    try {
      await _gmailChannel.invokeMethod<bool>('openMail', {'url': url});
    } catch (_) {
      await Formatters.safeLaunchExternalUrl(url);
    }
  }

  Future<void> _downloadAttachment(
    EmailMessage msg,
    EmailAttachment att,
  ) async {
    setState(() => _downloadingAttachmentId = att.attachmentId);
    try {
      final savedPath = await ref
          .read(emailProvider.notifier)
          .downloadAttachment(msg.id, att);
      if (!mounted) return;
      final savedName = savedPath.split('/').last;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved "$savedName" to Downloads')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Download failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _downloadingAttachmentId = null);
    }
  }

  Future<void> _toggleStar() async {
    final ok = await ref.read(emailProvider.notifier).toggleStar(_latest);
    if (ok && mounted) unawaited(_loadThread());
  }

  Future<void> _markUnread() async {
    final target = _latest.isUnread
        ? _latest
        : _latest.copyWith(labelIds: [..._latest.labelIds]);
    // Ensure we toggle cleanly to unread
    final current = EmailMessage(
      id: target.id,
      threadId: target.threadId,
      subject: target.subject,
      from: target.from,
      labelIds: target.labelIds.where((l) => l != 'UNREAD').toList(),
    );
    final ok = await ref.read(emailProvider.notifier).toggleRead(current);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Marked as unread')),
      );
    }
  }

  Future<void> _archive() async {
    final ok = await ref.read(emailProvider.notifier).archiveMessage(_latest);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Archived')),
      );
    }
  }

  Future<void> _trashOrRestore() async {
    final notifier = ref.read(emailProvider.notifier);
    if (_latest.isTrash) {
      final ok = await notifier.restoreFromTrash(_latest);
      if (!mounted) return;
      if (ok) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Restored from Trash')),
        );
      }
    } else {
      final ok = await notifier.moveToTrash(_latest);
      if (!mounted) return;
      if (ok) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Moved to Trash')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final latest = _latest;

    return Scaffold(
      appBar: AppBar(
        actions: [
          if (!latest.isTrash)
            IconButton(
              tooltip: 'Archive',
              icon: const Icon(Icons.archive_outlined),
              onPressed: _archive,
            ),
          IconButton(
            tooltip: latest.isTrash ? 'Restore' : 'Delete',
            icon: Icon(
              latest.isTrash
                  ? Icons.restore_from_trash_outlined
                  : Icons.delete_outline_rounded,
            ),
            onPressed: _trashOrRestore,
          ),
          IconButton(
            tooltip: 'Mark unread',
            icon: const Icon(Icons.mark_email_unread_outlined),
            onPressed: _markUnread,
          ),
          IconButton(
            tooltip: latest.isStarred ? 'Unstar' : 'Star',
            icon: Icon(
              latest.isStarred
                  ? Icons.star_rounded
                  : Icons.star_outline_rounded,
              color: latest.isStarred ? rx.warning : rx.textSecondary,
            ),
            onPressed: _toggleStar,
          ),
          PopupMenuButton<String>(
            onSelected: (val) {
              if (val == 'gmail') unawaited(_openInGmailApp());
              if (val == 'refresh') unawaited(_loadThread(forceRefresh: true));
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'gmail',
                child: Text('Open in Gmail'),
              ),
              PopupMenuItem(
                value: 'refresh',
                child: Text('Refresh thread'),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (_loading)
            LinearProgressIndicator(
              minHeight: 2.5,
              backgroundColor: Colors.transparent,
              valueColor: AlwaysStoppedAnimation(rx.accent),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _loadThread(forceRefresh: true),
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(0, 6, 0, 24),
                itemCount: _messages.length + (_error != null ? 2 : 1),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            latest.subject,
                            style: AppTheme.headerStyle(
                              fontSize: 22,
                              color: rx.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              if (latest.isInInbox)
                                const _LabelBadge(label: 'Inbox'),
                              if (latest.isUnread)
                                _LabelBadge(label: 'Unread', color: rx.accent),
                              if (_messages.length > 1)
                                _LabelBadge(
                                  label: '${_messages.length} messages',
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }
                  if (_error != null && index == 1) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: OneUiCard(
                        radius: 20,
                        padding: const EdgeInsets.all(14),
                        child: Text(
                          _error!,
                          style: TextStyle(fontSize: 13, color: rx.danger),
                        ),
                      ),
                    );
                  }
                  final msgIndex = index - (_error != null ? 2 : 1);
                  final msg = _messages[msgIndex];
                  return Padding(
                    padding: EdgeInsets.only(top: msgIndex > 0 ? 12 : 0),
                    child: _ThreadMessageCard(
                      message: msg,
                      expanded: _expandedMessageIds.contains(msg.id),
                      headersExpanded: _expandedHeaderIds.contains(msg.id),
                      darkInvert: _darkInvert,
                      downloadingAttachmentId: _downloadingAttachmentId,
                      onToggleDarkInvert: () => setState(
                        () => _darkInvert = !_darkInvert,
                      ),
                      onToggleExpand: () => setState(() {
                        final id = msg.id;
                        if (_expandedMessageIds.contains(id)) {
                          if (_messages.length > 1) {
                            _expandedMessageIds.remove(id);
                          }
                        } else {
                          _expandedMessageIds.add(id);
                        }
                      }),
                      onToggleHeaders: () => setState(() {
                        final id = msg.id;
                        if (_expandedHeaderIds.contains(id)) {
                          _expandedHeaderIds.remove(id);
                        } else {
                          _expandedHeaderIds.add(id);
                        }
                      }),
                      onDownloadAttachment: (att) =>
                          unawaited(_downloadAttachment(msg, att)),
                    ),
                  );
                },
              ),
            ),
          ),

          // Thumb-friendly One UI bottom reply bar
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: BoxDecoration(
                color: rx.surface,
                border: Border(top: BorderSide(color: rx.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => unawaited(_openCompose(ComposeMode.reply)),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.reply_rounded, size: 17),
                      label: const Text('Reply'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          unawaited(_openCompose(ComposeMode.replyAll)),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.reply_all_rounded, size: 17),
                      label: const Text('All'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          unawaited(_openCompose(ComposeMode.forward)),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.forward_rounded, size: 17),
                      label: const Text('Fwd'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThreadMessageCard extends StatelessWidget {
  final EmailMessage message;
  final bool expanded;
  final bool headersExpanded;
  final bool darkInvert;
  final String? downloadingAttachmentId;
  final VoidCallback onToggleDarkInvert;
  final VoidCallback onToggleExpand;
  final VoidCallback onToggleHeaders;
  final ValueChanged<EmailAttachment> onDownloadAttachment;

  const _ThreadMessageCard({
    required this.message,
    required this.expanded,
    required this.headersExpanded,
    required this.darkInvert,
    required this.downloadingAttachmentId,
    required this.onToggleDarkInvert,
    required this.onToggleExpand,
    required this.onToggleHeaders,
    required this.onDownloadAttachment,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isDark = context.isDark;
    final senderName = message.senderDisplayName;
    final bodyMarkdown = message.displayMarkdownBody;
    final visibleAtts = message.visibleAttachments;
    final inlinePreviewImages = visibleAtts
        .where((a) => a.isImage && a.inlineDataBase64Url != null)
        .toList();

    final isFullWidthHtml = expanded && message.hasHtmlContent;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: isFullWidthHtml ? 0 : 16),
      child: OneUiCard(
        radius: isFullWidthHtml ? 0 : 24,
        onTap: expanded ? null : onToggleExpand,
        padding: EdgeInsets.symmetric(vertical: isFullWidthHtml ? 14 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Sender header row
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onToggleExpand,
                child: Row(
                  children: [
                    EmailSenderAvatar(fromRaw: message.from, size: 42),
                    const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              senderName,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: rx.textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            message.listDateLabel,
                            style: TextStyle(
                              fontSize: 12,
                              color: rx.textMuted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      if (!expanded)
                        Text(
                          message.snippet,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: rx.textSecondary,
                          ),
                        )
                      else
                        GestureDetector(
                          onTap: onToggleHeaders,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  message.to.isNotEmpty
                                      ? 'to ${parseSenderName(message.to)}'
                                      : message.senderEmail,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: rx.textMuted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                headersExpanded
                                    ? Icons.expand_less_rounded
                                    : Icons.expand_more_rounded,
                                size: 16,
                                color: rx.textMuted,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                  ],
                ),
              ),
            ),

          if (expanded && headersExpanded) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: rx.card,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _DetailLine(label: 'From', value: message.from),
                    if (message.to.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      _DetailLine(label: 'To', value: message.to),
                    ],
                    if (message.cc.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      _DetailLine(label: 'Cc', value: message.cc),
                    ],
                    if (message.fullDateLabel.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      _DetailLine(label: 'Date', value: message.fullDateLabel),
                    ],
                  ],
                ),
              ),
            ),
          ],

          if (expanded) ...[
            const SizedBox(height: 14),
            Divider(height: 1, color: rx.border),
            if (message.hasHtmlContent) ...[
              if (isDark)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: onToggleDarkInvert,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: darkInvert ? rx.accentSoft : rx.card,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              darkInvert
                                  ? Icons.light_mode_outlined
                                  : Icons.dark_mode_outlined,
                              size: 13.5,
                              color: darkInvert ? rx.accent : rx.textSecondary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              darkInvert ? 'Original' : 'Dark tint',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: darkInvert
                                    ? rx.accent
                                    : rx.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              else
                const SizedBox(height: 6),
              HtmlEmailView(
                html: message.htmlBody,
                markdownFallback: bodyMarkdown,
                darkSurface: isDark && darkInvert,
              ),
            ] else if (bodyMarkdown.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
                child: MarkdownBlocksView(
                  content: bodyMarkdown,
                  baseFontSize: 14.5,
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
                child: Text(
                  '(Empty message body)',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontStyle: FontStyle.italic,
                    color: rx.textMuted,
                  ),
                ),
              ),

            if (inlinePreviewImages.isNotEmpty) ...[
              const SizedBox(height: 16),
              for (final imgAtt in inlinePreviewImages) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                  child: GestureDetector(
                    onTap: () => _openImagePreview(context, imgAtt),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Image.memory(
                        decodeBase64UrlBytes(imgAtt.inlineDataBase64Url!),
                        fit: BoxFit.cover,
                        width: double.infinity,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ],
            ],

            if (visibleAtts.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Attachments (${visibleAtts.length})',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: rx.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final att in visibleAtts)
                          ActionChip(
                            avatar: downloadingAttachmentId == att.attachmentId
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Icon(
                                    Icons.download_rounded,
                                    size: 16,
                                    color: rx.accent,
                                  ),
                            label: Text(
                              att.sizeBytes > 0
                                  ? '${att.filename} • ${Formatters.formatBytes(att.sizeBytes)}'
                                  : att.filename,
                              style: const TextStyle(fontSize: 12),
                            ),
                            onPressed: downloadingAttachmentId != null
                                ? null
                                : () => onDownloadAttachment(att),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    ),
    );
  }

  void _openImagePreview(BuildContext context, EmailAttachment att) {
    final bytes = decodeBase64UrlBytes(att.inlineDataBase64Url ?? '');
    if (bytes.isEmpty) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          children: [
            InteractiveViewer(
              minScale: 0.5,
              maxScale: 4.0,
              child: Center(child: Image.memory(bytes)),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.download_rounded, color: Colors.white),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      onDownloadAttachment(att);
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  final String label;
  final String value;

  const _DetailLine({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 44,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: rx.textMuted,
            ),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: TextStyle(fontSize: 12, color: rx.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _LabelBadge extends StatelessWidget {
  final String label;
  final Color? color;

  const _LabelBadge({required this.label, this.color});

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final c = color ?? rx.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color != null ? c.withValues(alpha: 0.14) : rx.card,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: c,
        ),
      ),
    );
  }
}

