import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/email/models/email_models.dart';
import 'package:rexon_home/src/features/email/providers/email_provider.dart';
import 'package:rexon_home/src/features/email/screens/email_compose_screen.dart';
import 'package:rexon_home/src/features/email/screens/email_detail_screen.dart';
import 'package:rexon_home/src/features/email/widgets/email_sender_avatar.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';

class EmailInboxScreen extends ConsumerStatefulWidget {
  const EmailInboxScreen({super.key});

  @override
  ConsumerState<EmailInboxScreen> createState() => _EmailInboxScreenState();
}

class _EmailInboxScreenState extends ConsumerState<EmailInboxScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  bool _showSearch = false;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = ref.read(googleAuthProvider);
      if (auth.isSignedIn && auth.hasScopes) {
        unawaited(ref.read(emailProvider.notifier).refresh());
      }
    });
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 280) {
      unawaited(ref.read(emailProvider.notifier).loadMore());
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openCompose() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => const EmailComposeScreen(mode: ComposeMode.newEmail),
      ),
    );
  }

  Future<void> _openDetail(EmailMessage msg) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => EmailDetailScreen(initialMessage: msg),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(googleAuthProvider);
    final emailState = ref.watch(emailProvider);
    final notifier = ref.read(emailProvider.notifier);
    final rx = context.rx;
    final hasMail = auth.isSignedIn && auth.hasScopes;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: _showSearch
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                onChanged: notifier.setSearchQuery,
                decoration: InputDecoration(
                  hintText: 'Search Gmail...',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  suffixIcon: emailState.searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            notifier.setSearchQuery('');
                          },
                        )
                      : null,
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    emailState.folder.label,
                    style: AppTheme.headerStyle(
                      fontSize: 21,
                      color: rx.textPrimary,
                    ),
                  ),
                  if (auth.effectiveEmail.isNotEmpty)
                    Text(
                      auth.effectiveEmail,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: rx.textMuted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
        actions: [
          if (hasMail)
            IconButton(
              tooltip: _showSearch ? 'Close search' : 'Search emails',
              icon: Icon(
                _showSearch ? Icons.search_off_rounded : Icons.search_rounded,
                color: rx.textPrimary,
              ),
              onPressed: () {
                setState(() => _showSearch = !_showSearch);
                if (!_showSearch && emailState.searchQuery.isNotEmpty) {
                  _searchCtrl.clear();
                  notifier.setSearchQuery('');
                }
              },
            ),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: hasMail
          ? FloatingActionButton.extended(
              onPressed: _openCompose,
              backgroundColor: rx.accent,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.edit_rounded),
              label: const Text(
                'Compose',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            )
          : null,
      body: !hasMail
          ? _buildAuthRequired(auth, rx)
          : Column(
              children: [
                // Horizontal One UI folder pills
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    children: [
                      for (final folder in EmailFolder.values)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(folder.label),
                            selected: emailState.folder == folder,
                            onSelected: (_) =>
                                unawaited(notifier.setFolder(folder)),
                            showCheckmark: false,
                            selectedColor: rx.accent,
                            backgroundColor: rx.surface,
                            side: BorderSide(
                              color: emailState.folder == folder
                                  ? rx.accent
                                  : rx.border,
                            ),
                            labelStyle: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: emailState.folder == folder
                                  ? Colors.white
                                  : rx.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                if (emailState.error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: rx.danger.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        emailState.error!,
                        style: TextStyle(fontSize: 12.5, color: rx.danger),
                      ),
                    ),
                  ),

                // Mail List
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: notifier.refresh,
                    child: emailState.isLoading && emailState.messages.isEmpty
                        ? const Center(child: CircularProgressIndicator())
                        : emailState.messages.isEmpty
                            ? ListView(
                                physics:
                                    const AlwaysScrollableScrollPhysics(),
                                children: [
                                  SizedBox(
                                    height: MediaQuery.of(context).size.height *
                                        0.48,
                                    child: Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.mark_email_read_outlined,
                                            size: 46,
                                            color: rx.textMuted,
                                          ),
                                          const SizedBox(height: 10),
                                          Text(
                                            emailState.searchQuery.isNotEmpty
                                                ? 'No emails match "${emailState.searchQuery}"'
                                                : 'No messages in ${emailState.folder.label}',
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                              color: rx.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : ListView.separated(
                                controller: _scrollCtrl,
                                physics:
                                    const AlwaysScrollableScrollPhysics(),
                                padding:
                                    const EdgeInsets.fromLTRB(16, 8, 16, 96),
                                itemCount: emailState.messages.length +
                                    (emailState.isLoadingMore ? 1 : 0),
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (_, idx) {
                                  if (idx >= emailState.messages.length) {
                                    return const Padding(
                                      padding: EdgeInsets.all(16),
                                      child: Center(
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.2,
                                        ),
                                      ),
                                    );
                                  }
                                  final msg = emailState.messages[idx];
                                  return _EmailCardRow(
                                    msg: msg,
                                    folder: emailState.folder,
                                    onTap: () => unawaited(_openDetail(msg)),
                                    onToggleStar: () =>
                                        unawaited(notifier.toggleStar(msg)),
                                    onSwipeAction: () async {
                                      if (emailState.folder ==
                                          EmailFolder.trash) {
                                        await notifier.restoreFromTrash(msg);
                                      } else if (emailState.folder ==
                                          EmailFolder.inbox) {
                                        await notifier.archiveMessage(msg);
                                      } else {
                                        await notifier.moveToTrash(msg);
                                      }
                                    },
                                  );
                                },
                              ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildAuthRequired(GoogleAuthState auth, RexonColors rx) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: OneUiCard(
          radius: 26,
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: rx.accentSoft,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(Icons.mail_rounded, color: rx.accent, size: 30),
              ),
              const SizedBox(height: 16),
              Text(
                'Authorize Gmail Access',
                style: AppTheme.headerStyle(fontSize: 20, color: rx.textPrimary),
              ),
              const SizedBox(height: 8),
              Text(
                'Grant Gmail access to read, search, organize, and reply to emails right inside Rexon Home.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: rx.textSecondary),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: auth.isBusy
                      ? null
                      : () => ref
                          .read(googleAuthProvider.notifier)
                          .authorizeCalendarAndMail(),
                  child: const Text('Grant Mail Access'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmailCardRow extends StatelessWidget {
  final EmailMessage msg;
  final EmailFolder folder;
  final VoidCallback onTap;
  final VoidCallback onToggleStar;
  final Future<void> Function() onSwipeAction;

  const _EmailCardRow({
    required this.msg,
    required this.folder,
    required this.onTap,
    required this.onToggleStar,
    required this.onSwipeAction,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final sender = msg.senderDisplayName;

    final isTrash = folder == EmailFolder.trash;
    final isInbox = folder == EmailFolder.inbox;
    final swipeColor =
        isTrash ? rx.success : (isInbox ? rx.accent : rx.danger);
    final swipeIcon = isTrash
        ? Icons.restore_from_trash_rounded
        : (isInbox ? Icons.archive_outlined : Icons.delete_outline_rounded);

    return Dismissible(
      key: ValueKey('mail_${msg.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        decoration: BoxDecoration(
          color: swipeColor.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(22),
        ),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 22),
        child: Icon(swipeIcon, color: swipeColor),
      ),
      onDismissed: (_) => unawaited(onSwipeAction()),
      child: OneUiCard(
        radius: 22,
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(14, 13, 8, 13),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            EmailSenderAvatar(fromRaw: msg.from, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (msg.isUnread)
                        Container(
                          width: 7,
                          height: 7,
                          margin: const EdgeInsets.only(right: 6),
                          decoration: BoxDecoration(
                            color: rx.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      Expanded(
                        child: Text(
                          sender,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: msg.isUnread
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: msg.isUnread
                                ? rx.textPrimary
                                : rx.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        msg.listDateLabel,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight:
                              msg.isUnread ? FontWeight.w700 : FontWeight.w400,
                          color: msg.isUnread ? rx.accent : rx.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    msg.subject,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight:
                          msg.isUnread ? FontWeight.w700 : FontWeight.w500,
                      color: rx.textPrimary,
                    ),
                  ),
                  if (msg.snippet.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      msg.snippet,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: rx.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onToggleStar,
              icon: Icon(
                msg.isStarred ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 20,
                color: msg.isStarred ? rx.warning : rx.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

