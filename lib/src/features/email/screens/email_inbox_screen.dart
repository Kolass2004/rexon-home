import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/email/models/email_models.dart';
import 'package:rexon_home/src/features/email/providers/email_provider.dart';
import 'package:rexon_home/src/features/email/screens/email_compose_screen.dart';
import 'package:rexon_home/src/features/email/screens/email_detail_screen.dart';
import 'package:rexon_home/src/features/email/services/sender_photo_service.dart';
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
  final Set<String> _selectedIds = <String>{};
  bool _showSearch = false;
  bool _batchBusy = false;
  bool _checkedContactsAccess = false;
  bool _hasContactsAccess = false;
  bool _dismissedPhotoBanner = false;
  bool _requestingPhotos = false;
  String _lastPhotoPrefetchSig = '';

  bool get _isSelecting => _selectedIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = ref.read(googleAuthProvider);
      if (auth.isSignedIn && auth.hasScopes) {
        unawaited(ref.read(emailProvider.notifier).refresh(force: false));
      }
      unawaited(_checkContactsAccess());
    });
  }

  Future<void> _checkContactsAccess() async {
    final auth = ref.read(googleAuthProvider);
    final ok = await SenderPhotoService.instance.hasAnyContactsAccess(auth);
    if (!mounted) return;
    setState(() {
      _checkedContactsAccess = true;
      _hasContactsAccess = ok;
    });
  }

  Future<void> _enableSenderPhotos() async {
    if (_requestingPhotos) return;
    setState(() => _requestingPhotos = true);
    try {
      final emails = ref
          .read(emailProvider)
          .messages
          .map((m) => parseSenderEmail(m.from))
          .where((e) => e.contains('@'))
          .toList();
      final ok = await SenderPhotoService.instance.requestAccessAndSync(
        ref,
        visibleEmails: emails,
      );
      if (!mounted) return;
      setState(() {
        _hasContactsAccess = ok;
        _checkedContactsAccess = true;
        _requestingPhotos = false;
      });
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Grant Google Contacts or Android Contacts access to load personal sender photos.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _requestingPhotos = false);
    }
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

  void _toggleSelect(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selectedIds.add(id)) {
        _selectedIds.remove(id);
      }
    });
  }

  void _clearSelection() {
    if (_selectedIds.isEmpty) return;
    setState(() => _selectedIds.clear());
  }

  void _toggleSelectAll(List<EmailMessage> visible) {
    HapticFeedback.selectionClick();
    setState(() {
      final allSelected =
          visible.isNotEmpty && visible.every((m) => _selectedIds.contains(m.id));
      if (allSelected) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(visible.map((m) => m.id));
      }
    });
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

  Future<void> _runBatchAction({
    required Future<bool> Function(List<EmailMessage> selected) action,
    required String Function(int count) successMessage,
  }) async {
    if (_batchBusy) return;
    final allMsgs = ref.read(emailProvider).messages;
    final selected =
        allMsgs.where((m) => _selectedIds.contains(m.id)).toList();
    if (selected.isEmpty) return;

    setState(() => _batchBusy = true);
    try {
      final ok = await action(selected);
      if (!mounted) return;
      setState(() => _batchBusy = false);
      if (ok) {
        setState(() => _selectedIds.clear());
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(successMessage(selected.length))),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _batchBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Action failed: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(googleAuthProvider);
    final emailState = ref.watch(emailProvider);
    final notifier = ref.read(emailProvider.notifier);
    final rx = context.rx;
    final hasMail = auth.isSignedIn && auth.hasScopes;

    if (hasMail && emailState.messages.isNotEmpty) {
      final sig =
          '${auth.hasContactsScope}::${emailState.messages.take(25).map((m) => m.id).join(",")}';
      if (sig != _lastPhotoPrefetchSig) {
        _lastPhotoPrefetchSig = sig;
        final emails = emailState.messages
            .map((m) => parseSenderEmail(m.from))
            .where((e) => e.contains('@'))
            .toList();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(SenderPhotoService.instance.prefetchFromRef(ref, emails));
            unawaited(_checkContactsAccess());
          }
        });
      }
    }

    final visibleSelected = emailState.messages
        .where((m) => _selectedIds.contains(m.id))
        .toList();
    final allSelected = emailState.messages.isNotEmpty &&
        visibleSelected.length == emailState.messages.length;
    final hasAnyUnread = visibleSelected.any((m) => m.isUnread);
    final hasAnyUnstarred = visibleSelected.any((m) => !m.isStarred);

    return PopScope(
      canPop: !_isSelecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isSelecting) {
          _clearSelection();
        }
      },
      child: Scaffold(
        appBar: _isSelecting
            ? AppBar(
                leading: IconButton(
                  tooltip: 'Cancel selection',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _batchBusy ? null : _clearSelection,
                ),
                title: Text(
                  '${visibleSelected.length} selected',
                  style: AppTheme.headerStyle(
                    fontSize: 20,
                    color: rx.textPrimary,
                  ),
                ),
                actions: [
                  TextButton.icon(
                    onPressed: _batchBusy
                        ? null
                        : () => _toggleSelectAll(emailState.messages),
                    icon: Icon(
                      allSelected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 19,
                      color: rx.accent,
                    ),
                    label: Text(
                      allSelected ? 'None' : 'All',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: rx.accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
              )
            : AppBar(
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
                                  icon:
                                      const Icon(Icons.close_rounded, size: 18),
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
                        _showSearch
                            ? Icons.search_off_rounded
                            : Icons.search_rounded,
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
        floatingActionButton: hasMail && !_isSelecting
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
        bottomNavigationBar: _isSelecting
            ? _BatchSelectionBar(
                folder: emailState.folder,
                busy: _batchBusy,
                markAsRead: hasAnyUnread,
                markAsStarred: hasAnyUnstarred,
                onArchive: () => _runBatchAction(
                  action: notifier.batchArchive,
                  successMessage: (n) =>
                      '$n email${n == 1 ? '' : 's'} archived',
                ),
                onRestore: () => _runBatchAction(
                  action: notifier.batchRestoreFromTrash,
                  successMessage: (n) =>
                      '$n email${n == 1 ? '' : 's'} restored',
                ),
                onDelete: () => _runBatchAction(
                  action: notifier.batchMoveToTrash,
                  successMessage: (n) =>
                      '$n email${n == 1 ? '' : 's'} moved to Trash',
                ),
                onToggleRead: () => _runBatchAction(
                  action: (list) =>
                      notifier.batchMarkRead(list, markRead: hasAnyUnread),
                  successMessage: (n) =>
                      '$n email${n == 1 ? '' : 's'} marked ${hasAnyUnread ? 'read' : 'unread'}',
                ),
                onToggleStar: () => _runBatchAction(
                  action: (list) =>
                      notifier.batchSetStarred(list, starred: hasAnyUnstarred),
                  successMessage: (n) =>
                      '$n email${n == 1 ? '' : 's'} ${hasAnyUnstarred ? 'starred' : 'unstarred'}',
                ),
              )
            : null,
        body: !hasMail
            ? _buildAuthRequired(auth, rx)
            : Column(
                children: [
                  if (_batchBusy ||
                      (emailState.isLoading && emailState.messages.isNotEmpty))
                    LinearProgressIndicator(
                      minHeight: 2.5,
                      backgroundColor: Colors.transparent,
                      valueColor: AlwaysStoppedAnimation(rx.accent),
                    ),

                  // Horizontal One UI folder pills
                  SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      children: [
                        for (final folder in EmailFolder.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(folder.label),
                              selected: emailState.folder == folder,
                              onSelected: (_) {
                                _clearSelection();
                                unawaited(notifier.setFolder(folder));
                              },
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

                  if (hasMail &&
                      _checkedContactsAccess &&
                      !_hasContactsAccess &&
                      !_dismissedPhotoBanner)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                        decoration: BoxDecoration(
                          color: rx.accentSoft.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.contact_mail_outlined,
                              size: 18,
                              color: rx.accent,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Show Gmail sender profile photos',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: rx.textPrimary,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed:
                                  _requestingPhotos ? null : _enableSenderPhotos,
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: _requestingPhotos
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Text(
                                      'Allow',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: rx.accent,
                                      ),
                                    ),
                            ),
                            IconButton(
                              icon: Icon(
                                Icons.close_rounded,
                                size: 17,
                                color: rx.textMuted,
                              ),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              onPressed: () =>
                                  setState(() => _dismissedPhotoBanner = true),
                            ),
                          ],
                        ),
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
                      onRefresh: () => notifier.refresh(force: true),
                      child: emailState.isLoading && emailState.messages.isEmpty
                          ? const Center(child: CircularProgressIndicator())
                          : emailState.messages.isEmpty
                              ? ListView(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  children: [
                                    SizedBox(
                                      height:
                                          MediaQuery.of(context).size.height *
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
                                  padding: EdgeInsets.fromLTRB(
                                    16,
                                    8,
                                    16,
                                    _isSelecting ? 24 : 96,
                                  ),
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
                                    final selected =
                                        _selectedIds.contains(msg.id);
                                    return _EmailCardRow(
                                      msg: msg,
                                      folder: emailState.folder,
                                      selectionMode: _isSelecting,
                                      isSelected: selected,
                                      onTap: () {
                                        if (_isSelecting) {
                                          _toggleSelect(msg.id);
                                        } else {
                                          unawaited(_openDetail(msg));
                                        }
                                      },
                                      onLongPress: () => _toggleSelect(msg.id),
                                      onAvatarTap: () => _toggleSelect(msg.id),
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

class _BatchSelectionBar extends StatelessWidget {
  final EmailFolder folder;
  final bool busy;
  final bool markAsRead;
  final bool markAsStarred;
  final VoidCallback onArchive;
  final VoidCallback onRestore;
  final VoidCallback onDelete;
  final VoidCallback onToggleRead;
  final VoidCallback onToggleStar;

  const _BatchSelectionBar({
    required this.folder,
    required this.busy,
    required this.markAsRead,
    required this.markAsStarred,
    required this.onArchive,
    required this.onRestore,
    required this.onDelete,
    required this.onToggleRead,
    required this.onToggleStar,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isTrash = folder == EmailFolder.trash;

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(
          color: rx.surface,
          border: Border(top: BorderSide(color: rx.border)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            if (isTrash)
              _BatchBarButton(
                icon: Icons.restore_from_trash_rounded,
                label: 'Restore',
                color: rx.success,
                onTap: busy ? null : onRestore,
              )
            else ...[
              _BatchBarButton(
                icon: Icons.archive_outlined,
                label: 'Archive',
                color: rx.accent,
                onTap: busy ? null : onArchive,
              ),
              _BatchBarButton(
                icon: Icons.delete_outline_rounded,
                label: 'Delete',
                color: rx.danger,
                onTap: busy ? null : onDelete,
              ),
            ],
            _BatchBarButton(
              icon: markAsRead
                  ? Icons.mark_email_read_outlined
                  : Icons.mark_email_unread_outlined,
              label: markAsRead ? 'Read' : 'Unread',
              color: rx.textPrimary,
              onTap: busy ? null : onToggleRead,
            ),
            _BatchBarButton(
              icon:
                  markAsStarred ? Icons.star_rounded : Icons.star_outline_rounded,
              label: markAsStarred ? 'Star' : 'Unstar',
              color: markAsStarred ? rx.warning : rx.textSecondary,
              onTap: busy ? null : onToggleStar,
            ),
          ],
        ),
      ),
    );
  }
}

class _BatchBarButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const _BatchBarButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 22,
              color: onTap == null ? rx.textMuted : color,
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: onTap == null ? rx.textMuted : rx.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmailCardRow extends StatelessWidget {
  final EmailMessage msg;
  final EmailFolder folder;
  final bool selectionMode;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onAvatarTap;
  final VoidCallback onToggleStar;
  final Future<void> Function() onSwipeAction;

  const _EmailCardRow({
    required this.msg,
    required this.folder,
    required this.selectionMode,
    required this.isSelected,
    required this.onTap,
    required this.onLongPress,
    required this.onAvatarTap,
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

    final card = OneUiCard(
      radius: 22,
      color: isSelected ? rx.accentSoft.withValues(alpha: 0.72) : null,
      border: isSelected
          ? BorderSide(color: rx.accent.withValues(alpha: 0.55), width: 1.2)
          : null,
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 8, 13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onAvatarTap,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutBack,
                  child: isSelected
                      ? Container(
                          key: const ValueKey('selected'),
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: rx.accent,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.check_rounded,
                            color: rx.onAccent,
                            size: 22,
                          ),
                        )
                      : KeyedSubtree(
                          key: ValueKey('avatar_${msg.id}'),
                          child: EmailSenderAvatar(fromRaw: msg.from, size: 44),
                        ),
                ),
              ),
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
                            fontWeight: msg.isUnread
                                ? FontWeight.w700
                                : FontWeight.w400,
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
              if (selectionMode)
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: Icon(
                    isSelected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 20,
                    color: isSelected ? rx.accent : rx.textMuted,
                  ),
                )
              else
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: onToggleStar,
                  icon: Icon(
                    msg.isStarred
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    size: 20,
                    color: msg.isStarred ? rx.warning : rx.textMuted,
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (selectionMode) {
      return card;
    }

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
      child: card,
    );
  }
}
