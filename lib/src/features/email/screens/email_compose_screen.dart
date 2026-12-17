import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/email/models/email_models.dart';
import 'package:rexon_home/src/features/email/providers/email_provider.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';

enum ComposeMode { newEmail, reply, replyAll, forward }

class EmailComposeScreen extends ConsumerStatefulWidget {
  final ComposeMode mode;
  final EmailMessage? original;

  const EmailComposeScreen({
    super.key,
    this.mode = ComposeMode.newEmail,
    this.original,
  });

  @override
  ConsumerState<EmailComposeScreen> createState() => _EmailComposeScreenState();
}

class _EmailComposeScreenState extends ConsumerState<EmailComposeScreen> {
  final _toCtrl = TextEditingController();
  final _ccCtrl = TextEditingController();
  final _bccCtrl = TextEditingController();
  final _subjectCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();

  bool _showCcBcc = false;
  bool _sending = false;
  bool _savingDraft = false;
  final List<({File file, String name, int size})> _attachments = [];

  @override
  void initState() {
    super.initState();
    _prefillFromOriginal();
  }

  void _prefillFromOriginal() {
    final orig = widget.original;
    if (orig == null) return;
    final myEmail =
        ref.read(googleAuthProvider).effectiveEmail.toLowerCase().trim();

    switch (widget.mode) {
      case ComposeMode.newEmail:
        break;
      case ComposeMode.reply:
        _toCtrl.text = orig.replyAddress;
        _subjectCtrl.text = _prefixSubject(orig.subject, 'Re:');
      case ComposeMode.replyAll:
        _toCtrl.text = orig.replyAddress;
        final others = <String>[];
        for (final raw in '${orig.to},${orig.cc}'.split(',')) {
          final trimmed = raw.trim();
          if (trimmed.isEmpty) continue;
          final email = parseSenderEmail(trimmed).toLowerCase();
          if (email.isNotEmpty &&
              email != myEmail &&
              email != parseSenderEmail(orig.replyAddress).toLowerCase() &&
              !others.contains(trimmed)) {
            others.add(trimmed);
          }
        }
        if (others.isNotEmpty) {
          _ccCtrl.text = others.join(', ');
          _showCcBcc = true;
        }
        _subjectCtrl.text = _prefixSubject(orig.subject, 'Re:');
      case ComposeMode.forward:
        _subjectCtrl.text = _prefixSubject(orig.subject, 'Fwd:');
        final quotedHeader = [
          '---------- Forwarded message ---------',
          'From: ${orig.from}',
          if (orig.fullDateLabel.isNotEmpty) 'Date: ${orig.fullDateLabel}',
          'Subject: ${orig.subject}',
          if (orig.to.isNotEmpty) 'To: ${orig.to}',
          '',
          orig.plainBody.trim().isNotEmpty
              ? orig.plainBody.trim()
              : orig.displayMarkdownBody,
        ].join('\n');
        _bodyCtrl.text = '\n\n$quotedHeader';
    }
  }

  String _prefixSubject(String subject, String prefix) {
    final lower = subject.trim().toLowerCase();
    if (lower.startsWith(prefix.toLowerCase())) return subject.trim();
    return '$prefix ${subject.trim()}';
  }

  @override
  void dispose() {
    _toCtrl.dispose();
    _ccCtrl.dispose();
    _bccCtrl.dispose();
    _subjectCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAttachments() async {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return;
    for (final pf in picked) {
      final path = pf.path;
      if (path == null || path.isEmpty) continue;
      final f = File(path);
      final size = await f.length();
      if (!mounted) return;
      setState(() {
        _attachments.add((file: f, name: pf.name, size: size));
      });
    }
  }

  String _composeBodyWithQuote() {
    final entered = _bodyCtrl.text;
    final orig = widget.original;
    if (orig == null ||
        widget.mode == ComposeMode.newEmail ||
        widget.mode == ComposeMode.forward) {
      return entered;
    }
    final snippetText = orig.plainBody.trim().isNotEmpty
        ? orig.plainBody.trim()
        : orig.displayMarkdownBody;
    final quotedLines = snippetText
        .split('\n')
        .map((line) => '> $line')
        .join('\n');
    return '$entered\n\nOn ${orig.fullDateLabel}, ${orig.from} wrote:\n$quotedLines';
  }

  Future<void> _send() async {
    final to = _toCtrl.text.trim();
    if (to.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter at least one recipient.')),
      );
      return;
    }
    setState(() => _sending = true);

    final isReply =
        widget.mode == ComposeMode.reply || widget.mode == ComposeMode.replyAll;
    final ok = await ref.read(emailProvider.notifier).sendEmail(
          to: to,
          cc: _ccCtrl.text.trim(),
          bcc: _bccCtrl.text.trim(),
          subject: _subjectCtrl.text.trim().isEmpty
              ? '(No subject)'
              : _subjectCtrl.text.trim(),
          body: _composeBodyWithQuote(),
          threadId: isReply ? widget.original?.threadId : null,
          inReplyTo: isReply ? widget.original?.messageIdHeader : null,
          attachments: _attachments.map((a) => a.file).toList(),
          attachmentNames: _attachments.map((a) => a.name).toList(),
        );

    if (!mounted) return;
    setState(() => _sending = false);

    if (ok) {
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Email sent')),
      );
    } else {
      final err = ref.read(emailProvider).error ?? 'Failed to send email.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err)),
      );
    }
  }

  Future<void> _saveDraft() async {
    setState(() => _savingDraft = true);
    final isReply =
        widget.mode == ComposeMode.reply || widget.mode == ComposeMode.replyAll;
    try {
      final ok = await ref.read(emailProvider.notifier).saveDraft(
            to: _toCtrl.text.trim(),
            cc: _ccCtrl.text.trim(),
            bcc: _bccCtrl.text.trim(),
            subject: _subjectCtrl.text.trim(),
            body: _composeBodyWithQuote(),
            threadId: isReply ? widget.original?.threadId : null,
            inReplyTo: isReply ? widget.original?.messageIdHeader : null,
            attachments: _attachments.map((a) => a.file).toList(),
            attachmentNames: _attachments.map((a) => a.name).toList(),
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ok ? 'Saved to Drafts' : 'Could not save draft'),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingDraft = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(googleAuthProvider);
    final rx = context.rx;
    final busy = _sending || _savingDraft;

    final title = switch (widget.mode) {
      ComposeMode.newEmail => 'Compose',
      ComposeMode.reply => 'Reply',
      ComposeMode.replyAll => 'Reply all',
      ComposeMode.forward => 'Forward',
    };

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: busy ? null : () => Navigator.of(context).pop(false),
        ),
        title: Text(
          title,
          style: AppTheme.headerStyle(fontSize: 20, color: rx.textPrimary),
        ),
        actions: [
          IconButton(
            tooltip: 'Attach files',
            onPressed: busy ? null : _pickAttachments,
            icon: Icon(Icons.attach_file_rounded, color: rx.textSecondary),
          ),
          IconButton(
            tooltip: 'Save draft',
            onPressed: busy ? null : _saveDraft,
            icon: _savingDraft
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(Icons.save_outlined, color: rx.textSecondary),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 14, left: 4),
            child: FilledButton.icon(
              onPressed: busy ? null : _send,
              style: FilledButton.styleFrom(
                backgroundColor: rx.accent,
                foregroundColor: rx.onAccent,
                minimumSize: const Size(0, 38),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                shape: const StadiumBorder(),
              ),
              icon: _sending
                  ? SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: rx.onAccent,
                      ),
                    )
                  : const Icon(Icons.send_rounded, size: 16),
              label: const Text('Send'),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          OneUiCard(
            radius: 26,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 58,
                        child: Text(
                          'From',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: rx.textMuted,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          auth.effectiveEmail.isNotEmpty
                              ? auth.effectiveEmail
                              : 'Google Account',
                          style: TextStyle(
                            fontSize: 13.5,
                            color: rx.textSecondary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: rx.border),
                Row(
                  children: [
                    SizedBox(
                      width: 58,
                      child: Text(
                        'To',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: rx.textMuted,
                        ),
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _toCtrl,
                        keyboardType: TextInputType.emailAddress,
                        enabled: !busy,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          hintText: 'Recipient emails',
                          contentPadding: EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Cc / Bcc',
                      onPressed: () =>
                          setState(() => _showCcBcc = !_showCcBcc),
                      icon: Icon(
                        _showCcBcc
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: rx.textMuted,
                      ),
                    ),
                  ],
                ),
                if (_showCcBcc) ...[
                  Divider(height: 1, color: rx.border),
                  Row(
                    children: [
                      SizedBox(
                        width: 58,
                        child: Text(
                          'Cc',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: rx.textMuted,
                          ),
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _ccCtrl,
                          keyboardType: TextInputType.emailAddress,
                          enabled: !busy,
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            hintText: 'Carbon copy',
                            contentPadding: EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Divider(height: 1, color: rx.border),
                  Row(
                    children: [
                      SizedBox(
                        width: 58,
                        child: Text(
                          'Bcc',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: rx.textMuted,
                          ),
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _bccCtrl,
                          keyboardType: TextInputType.emailAddress,
                          enabled: !busy,
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            hintText: 'Blind carbon copy',
                            contentPadding: EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                Divider(height: 1, color: rx.border),
                Row(
                  children: [
                    SizedBox(
                      width: 58,
                      child: Text(
                        'Subject',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: rx.textMuted,
                        ),
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _subjectCtrl,
                        enabled: !busy,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          hintText: 'Subject',
                          contentPadding: EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (_attachments.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _attachments.length; i++)
                  InputChip(
                    avatar: Icon(Icons.insert_drive_file_outlined,
                        size: 16, color: rx.accent),
                    label: Text(
                      '${_attachments[i].name} (${Formatters.formatBytes(_attachments[i].size)})',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onDeleted: busy
                        ? null
                        : () => setState(() => _attachments.removeAt(i)),
                  ),
              ],
            ),
          ],

          const SizedBox(height: 14),

          OneUiCard(
            radius: 26,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _bodyCtrl,
                  enabled: !busy,
                  minLines: 10,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.5,
                    color: rx.textPrimary,
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    hintText: 'Write your email...',
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                if (widget.original != null &&
                    (widget.mode == ComposeMode.reply ||
                        widget.mode == ComposeMode.replyAll)) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: rx.card,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Replying to ${widget.original!.senderDisplayName} • ${widget.original!.fullDateLabel}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: rx.textMuted,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          widget.original!.snippet,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: rx.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

