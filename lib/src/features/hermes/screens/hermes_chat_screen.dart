import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/core/widgets/markdown_blocks_view.dart';
import 'package:rexon_home/src/features/hermes/models/hermes_models.dart';
import 'package:rexon_home/src/features/hermes/providers/hermes_provider.dart';
import 'package:rexon_home/src/features/hermes/services/hermes_audio_bridge.dart';
import 'package:rexon_home/src/features/sftp/widgets/file_icon_helper.dart';

class HermesChatScreen extends ConsumerStatefulWidget {
  static bool isRouteOpen = false;

  const HermesChatScreen({super.key});

  @override
  ConsumerState<HermesChatScreen> createState() => _HermesChatScreenState();
}

class _HermesChatScreenState extends ConsumerState<HermesChatScreen>
    with WidgetsBindingObserver {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _sessionSearchCtrl = TextEditingController();

  final List<HermesAttachment> _pendingAttachments = [];
  bool _isRecording = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;
  String? _playingAudioId;
  String _sessionFilter = '';
  bool _drawerShowCron = false;
  bool _hasTypedText = false;
  late final HermesNotifier _hermesNotifier;
  bool _scrollThrottleActive = false;

  @override
  void initState() {
    super.initState();
    HermesChatScreen.isRouteOpen = true;
    _hermesNotifier = ref.read(hermesProvider.notifier);
    WidgetsBinding.instance.addObserver(this);
    _inputCtrl.addListener(_onInputChanged);
    Future.microtask(() {
      if (!mounted) return;
      _hermesNotifier.setChatViewportVisible(
        true,
        sessionId: ref.read(hermesProvider).activeSessionId,
      );
      _hermesNotifier.fetchCronSessions();
    });
  }

  void _onInputChanged() {
    final hasText = _inputCtrl.text.trim().isNotEmpty;
    if (hasText != _hasTypedText) {
      setState(() => _hasTypedText = hasText);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final notifier = ref.read(hermesProvider.notifier);
    if (state == AppLifecycleState.resumed) {
      notifier.setChatViewportVisible(
        true,
        sessionId: ref.read(hermesProvider).activeSessionId,
      );
      notifier.fetchCronSessions();
    } else {
      notifier.setChatViewportVisible(false);
    }
  }

  @override
  void dispose() {
    HermesChatScreen.isRouteOpen = false;
    WidgetsBinding.instance.removeObserver(this);
    _hermesNotifier.setChatViewportVisible(false);
    _recordTimer?.cancel();
    HermesAudioBridge.stopAudio();
    if (_isRecording) {
      HermesAudioBridge.cancelRecording();
    }
    _inputCtrl.removeListener(_onInputChanged);
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    _sessionSearchCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom({bool immediate = false}) {
    if (!immediate && _scrollThrottleActive) return;
    _scrollThrottleActive = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollThrottleActive = false;
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
      }
    });
  }

  void _animateScrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send() async {
    final text = _inputCtrl.text;
    final atts = List<HermesAttachment>.from(_pendingAttachments);
    if (text.trim().isEmpty && atts.isEmpty) return;

    _inputCtrl.clear();
    setState(() => _pendingAttachments.clear());
    _animateScrollToBottom();
    await ref
        .read(hermesProvider.notifier)
        .sendMessage(text: text, attachments: atts);
    _animateScrollToBottom();
  }

  Future<void> _pickAttachment(HermesAttachmentKind kind) async {
    final fileType = switch (kind) {
      HermesAttachmentKind.image => FileType.image,
      HermesAttachmentKind.audio => FileType.audio,
      HermesAttachmentKind.file => FileType.any,
    };
    final files = await FilePicker.pickFiles(type: fileType);
    if (files.isEmpty || !mounted) return;

    final added = <HermesAttachment>[];
    for (final pf in files) {
      final path = pf.path;
      if (path == null || path.isEmpty) continue;
      final size = (await pf.length()) ?? pf.lengthSync() ?? 0;
      final mime = lookupMimeType(pf.name) ?? 'application/octet-stream';
      var resolvedKind = kind;
      if (mime.startsWith('image/')) {
        resolvedKind = HermesAttachmentKind.image;
      } else if (mime.startsWith('audio/')) {
        resolvedKind = HermesAttachmentKind.audio;
      }
      added.add(HermesAttachment(
        id: 'att_${DateTime.now().microsecondsSinceEpoch}_${pf.name}',
        kind: resolvedKind,
        name: pf.name,
        path: path,
        size: size,
        mimeType: mime,
      ));
    }
    if (added.isNotEmpty) {
      setState(() => _pendingAttachments.addAll(added));
    }
  }

  void _showAttachSheet() {
    final rx = context.rx;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: rx.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        final crx = ctx.rx;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
                  child: Text(
                    'Attach to Hermes',
                    style: AppTheme.headerStyle(
                      fontSize: 17,
                      color: crx.textPrimary,
                    ),
                  ),
                ),
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  leading: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: crx.accentSoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.image_outlined,
                        size: 20, color: crx.accent),
                  ),
                  title: Text('Image',
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: crx.textPrimary)),
                  subtitle: Text('Vision analysis • PNG, JPG, WebP',
                      style:
                          TextStyle(fontSize: 12, color: crx.textSecondary)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _pickAttachment(HermesAttachmentKind.image);
                  },
                ),
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  leading: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: crx.accentSoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.audiotrack_outlined,
                        size: 20, color: crx.accent),
                  ),
                  title: Text('Audio file',
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: crx.textPrimary)),
                  subtitle: Text('MP3, M4A, WAV, OGG recording',
                      style:
                          TextStyle(fontSize: 12, color: crx.textSecondary)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _pickAttachment(HermesAttachmentKind.audio);
                  },
                ),
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  leading: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: crx.accentSoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.attach_file_rounded,
                        size: 20, color: crx.accent),
                  ),
                  title: Text('Document or code',
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: crx.textPrimary)),
                  subtitle: Text('Logs, configs, scripts, PDFs & docs',
                      style:
                          TextStyle(fontSize: 12, color: crx.textSecondary)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _pickAttachment(HermesAttachmentKind.file);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showModelPicker(HermesState hermes) {
    final rx = context.rx;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: rx.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        final crx = ctx.rx;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 2, 6, 10),
                  child: Row(
                    children: [
                      Text(
                        'Select model',
                        style: AppTheme.headerStyle(
                          fontSize: 17,
                          color: crx.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () =>
                            ref.read(hermesProvider.notifier).refreshModels(),
                        child: const Text('Refresh'),
                      ),
                    ],
                  ),
                ),
                for (final m in hermes.availableModels)
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    leading: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: m == hermes.selectedModel
                            ? crx.success
                            : crx.border,
                        shape: BoxShape.circle,
                      ),
                    ),
                    title: Text(
                      m,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: m == hermes.selectedModel
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: m == hermes.selectedModel
                            ? crx.textPrimary
                            : crx.textSecondary,
                      ),
                    ),
                    trailing: m == hermes.selectedModel
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: crx.success.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Active',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: crx.success,
                              ),
                            ),
                          )
                        : null,
                    onTap: () {
                      ref.read(hermesProvider.notifier).setModel(m);
                      Navigator.of(ctx).pop();
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openImageViewer(String path, String name) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            title: Text(name, style: const TextStyle(fontSize: 13)),
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 0.5,
              maxScale: 4.0,
              child: Image.file(File(path)),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _toggleRecord() async {
    if (_isRecording) {
      _recordTimer?.cancel();
      final recorded = await HermesAudioBridge.stopRecording();
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _recordSeconds = 0;
      });
      if (recorded != null) {
        final att = HermesAttachment(
          id: 'rec_${DateTime.now().microsecondsSinceEpoch}',
          kind: HermesAttachmentKind.audio,
          name: recorded.name,
          path: recorded.path,
          size: recorded.size,
          mimeType: 'audio/mp4',
          durationMs: recorded.durationMs,
        );
        setState(() => _pendingAttachments.add(att));
      }
      return;
    }

    final ok = await HermesAudioBridge.requestMicPermission();
    if (!ok) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Microphone permission required for voice input'),
          ),
        );
      }
      return;
    }

    final started = await HermesAudioBridge.startRecording();
    if (started == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not start audio recorder')),
        );
      }
      return;
    }

    setState(() {
      _isRecording = true;
      _recordSeconds = 0;
    });
    _recordTimer?.cancel();
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _isRecording) {
        setState(() => _recordSeconds += 1);
      }
    });
  }

  Future<void> _cancelRecord() async {
    _recordTimer?.cancel();
    await HermesAudioBridge.cancelRecording();
    if (mounted) {
      setState(() {
        _isRecording = false;
        _recordSeconds = 0;
      });
    }
  }

  Future<void> _togglePlayAudio(HermesAttachment att) async {
    if (_playingAudioId == att.id) {
      await HermesAudioBridge.stopAudio();
      if (mounted) setState(() => _playingAudioId = null);
      return;
    }
    final durationMs = await HermesAudioBridge.playAudio(att.path);
    if (!mounted) return;
    setState(() => _playingAudioId = att.id);
    if (durationMs != null && durationMs > 0) {
      Future.delayed(Duration(milliseconds: durationMs + 150), () {
        if (mounted && _playingAudioId == att.id) {
          setState(() => _playingAudioId = null);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hermes = ref.watch(hermesProvider);
    final session = hermes.activeSession;
    final messages = session?.messages ?? const <HermesMessage>[];

    ref.listen<HermesState>(hermesProvider, (prev, next) {
      if (prev?.isStreaming == true && next.isStreaming) {
        _scrollToBottom();
      }
      if (prev?.activeSessionId != next.activeSessionId) {
        _hermesNotifier.setChatViewportVisible(
          true,
          sessionId: next.activeSessionId,
        );
      }
    });

    final sessionTitle = (session != null &&
            session.title.isNotEmpty &&
            session.title != 'New Session')
        ? session.title
        : 'Hermes';

    final rx = context.rx;
    return Scaffold(
      key: _scaffoldKey,
      drawer: _buildSessionsDrawer(hermes),
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(Icons.arrow_back_rounded, color: rx.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        titleSpacing: 0,
        title: Row(
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => _scaffoldKey.currentState?.openDrawer(),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: rx.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: rx.border),
                ),
                child: Icon(Icons.menu_rounded,
                    size: 18, color: rx.textPrimary),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _showModelPicker(hermes),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (session?.isCron == true) ...[
                          Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: rx.warning.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Cron',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: rx.warning,
                              ),
                            ),
                          ),
                        ],
                        Expanded(
                          child: Text(
                            sessionTitle,
                            style: AppTheme.headerStyle(
                              fontSize: 17,
                              color: rx.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color:
                                hermes.isStreaming ? rx.warning : rx.success,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            hermes.isStreaming
                                ? '${hermes.selectedModel} • replying'
                                : hermes.selectedModel,
                            style: TextStyle(
                              fontSize: 11,
                              color: rx.textSecondary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Icon(Icons.keyboard_arrow_down_rounded,
                            size: 14, color: rx.textMuted),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'New chat',
            icon: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: rx.accent,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.add_rounded, size: 20, color: rx.onAccent),
            ),
            onPressed: () => ref.read(hermesProvider.notifier).newSession(),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: messages.isEmpty
                ? _buildEmptyState(hermes)
                : ListView.builder(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                    itemCount: messages.length,
                    itemBuilder: (context, index) => Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: _buildMessageItem(
                        messages[index],
                        index == messages.length - 1,
                      ),
                    ),
                  ),
          ),

          // Pending Attachments Strip
          if (_pendingAttachments.isNotEmpty)
            Container(
              height: 62,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: rx.surface,
                border: Border(top: BorderSide(color: rx.border)),
              ),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _pendingAttachments.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final att = _pendingAttachments[idx];
                  return _AttachmentPreviewChip(
                    attachment: att,
                    isPlaying: _playingAudioId == att.id,
                    onPlayToggle: att.kind == HermesAttachmentKind.audio
                        ? () => _togglePlayAudio(att)
                        : null,
                    onRemove: () =>
                        setState(() => _pendingAttachments.removeAt(idx)),
                  );
                },
              ),
            ),

          // Live Voice Recording Banner
          if (_isRecording)
            Container(
              margin: const EdgeInsets.fromLTRB(14, 0, 14, 6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: rx.danger.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: rx.danger.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: rx.danger,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Text(
                    'Recording  0:${_recordSeconds.toString().padLeft(2, '0')}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: rx.danger,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _cancelRecord,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    child: const Text('Cancel', style: TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(width: 4),
                  ElevatedButton(
                    onPressed: _toggleRecord,
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 6),
                    ),
                    child: const Text('Attach', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),

          // Unified Floating One UI Composer
          _buildComposer(hermes),
        ],
      ),
    );
  }

  Widget _buildComposer(HermesState hermes) {
    final rx = context.rx;
    final canSend = _hasTypedText || _pendingAttachments.isNotEmpty;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
        child: Container(
          decoration: BoxDecoration(
            color: rx.surface,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(
              color: hermes.isStreaming
                  ? rx.warning.withValues(alpha: 0.65)
                  : rx.border,
              width: hermes.isStreaming ? 1.4 : 0.9,
            ),
            boxShadow: [
              BoxShadow(
                color: rx.shadow,
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _inputCtrl,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.newline,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.4,
                  color: rx.textPrimary,
                ),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                  contentPadding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
                  hintText: 'Ask Hermes anything...',
                  hintStyle: TextStyle(color: rx.textMuted, fontSize: 14),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
                child: Row(
                  children: [
                    _ComposerIconBtn(
                      icon: Icons.add_rounded,
                      tooltip: 'Attach file, image or audio',
                      onTap: hermes.isStreaming ? null : _showAttachSheet,
                    ),
                    const SizedBox(width: 6),
                    _ComposerIconBtn(
                      icon: _isRecording
                          ? Icons.stop_rounded
                          : Icons.mic_none_rounded,
                      tooltip: _isRecording ? 'Stop recording' : 'Voice note',
                      color: _isRecording ? rx.danger : rx.textPrimary,
                      onTap: hermes.isStreaming ? null : _toggleRecord,
                    ),
                    const SizedBox(width: 6),
                    _ComposerIconBtn(
                      icon: Icons.image_outlined,
                      tooltip: 'Attach image',
                      onTap: hermes.isStreaming
                          ? null
                          : () => _pickAttachment(HermesAttachmentKind.image),
                    ),
                    const Spacer(),
                    if (hermes.isStreaming)
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => ref
                            .read(hermesProvider.notifier)
                            .stopGenerating(),
                        child: Container(
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: rx.danger,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          alignment: Alignment.center,
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.stop_rounded,
                                  size: 16, color: Colors.white),
                              SizedBox(width: 5),
                              Text(
                                'Stop',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: canSend ? _send : null,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: canSend ? rx.accent : rx.card,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.arrow_upward_rounded,
                            size: 20,
                            color: canSend ? rx.onAccent : rx.textMuted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(HermesState hermes) {
    final rx = context.rx;
    final isDark = context.isDark;
    final starters = [
      (
        icon: Icons.monitor_heart_outlined,
        label: 'Server health',
        prompt: 'Check status of my server & summarize system metrics',
      ),
      (
        icon: Icons.schedule_rounded,
        label: 'Cron jobs',
        prompt: 'List active crons and summarize recent runs',
      ),
      (
        icon: Icons.code_rounded,
        label: 'Code & debug',
        prompt: 'Help me write a clean async Python script',
      ),
      (
        icon: Icons.description_outlined,
        label: 'Study & notes',
        prompt: 'Quiz me on CCNA networking fundamentals',
      ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
      children: [
        OneUiCard(
          radius: 26,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [rx.briefStart, rx.briefMid, rx.briefEnd],
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: rx.accent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    padding: const EdgeInsets.all(8),
                    alignment: Alignment.center,
                    child: Image.asset(
                      'assets/images/hermes_logo_white.png',
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hermes Agent',
                          style: AppTheme.headerStyle(
                            fontSize: 21,
                            color: rx.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          hermes.selectedModel,
                          style: TextStyle(
                            fontSize: 12,
                            color: rx.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: rx.surface.withValues(alpha: isDark ? 0.6 : 0.8),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'Ready',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: rx.success,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _CapabilityTag(label: 'Text'),
                  _CapabilityTag(label: 'Voice'),
                  _CapabilityTag(label: 'Vision'),
                  _CapabilityTag(label: 'Files'),
                  _CapabilityTag(label: 'Firebase sync'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            'Suggested prompts',
            style: AppTheme.headerStyle(fontSize: 15, color: rx.textPrimary),
          ),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < starters.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _StarterTile(
                      icon: starters[i].icon,
                      label: starters[i].label,
                      prompt: starters[i].prompt,
                      onTap: () {
                        _inputCtrl.text = starters[i].prompt;
                        _send();
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StarterTile(
                      icon: starters[i + 1].icon,
                      label: starters[i + 1].label,
                      prompt: starters[i + 1].prompt,
                      onTap: () {
                        _inputCtrl.text = starters[i + 1].prompt;
                        _send();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMessageItem(HermesMessage msg, bool isLast) {
    if (msg.isUser) {
      return _buildUserBubble(msg);
    }
    return _buildAssistantBlock(msg, isLast);
  }

  Widget _buildUserBubble(HermesMessage msg) {
    final rx = context.rx;
    final maxWidth = MediaQuery.of(context).size.width * 0.80;
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Container(
          decoration: BoxDecoration(
            color: rx.accent,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(22),
              topRight: Radius.circular(22),
              bottomLeft: Radius.circular(22),
              bottomRight: Radius.circular(6),
            ),
            boxShadow: [
              BoxShadow(
                color: rx.shadow,
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(15, 11, 15, 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                msg.clockLabel,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: rx.onAccent.withValues(alpha: 0.72),
                ),
              ),
              if (msg.attachments.isNotEmpty) ...[
                const SizedBox(height: 8),
                _buildAttachmentsWrap(msg.attachments),
              ],
              if (msg.text.isNotEmpty) ...[
                const SizedBox(height: 4),
                SelectableText(
                  msg.text,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: rx.onAccent,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAssistantBlock(HermesMessage msg, bool isLast) {
    final rx = context.rx;
    final hasError = msg.error != null && msg.error!.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: rx.surface,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(6),
          topRight: Radius.circular(22),
          bottomLeft: Radius.circular(22),
          bottomRight: Radius.circular(22),
        ),
        border: Border.all(
          color: hasError
              ? rx.danger.withValues(alpha: 0.6)
              : (msg.isStreaming ? rx.warning.withValues(alpha: 0.5) : rx.border),
          width: 0.9,
        ),
        boxShadow: [
          BoxShadow(
            color: rx.shadow,
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(15, 13, 15, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: hasError ? rx.danger : rx.accentSoft,
                  shape: BoxShape.circle,
                ),
                padding: const EdgeInsets.all(4),
                alignment: Alignment.center,
                child: hasError
                    ? const Icon(
                        Icons.priority_high_rounded,
                        size: 14,
                        color: Colors.white,
                      )
                    : Image.asset(
                        context.isDark
                            ? 'assets/images/hermes_logo_white.png'
                            : 'assets/images/hermes_logo_black.png',
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.medium,
                      ),
              ),
              const SizedBox(width: 8),
              Text(
                'Hermes',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: hasError ? rx.danger : rx.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              if (msg.isStreaming)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: rx.warning.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Thinking...',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: rx.warning,
                    ),
                  ),
                )
              else
                Text(
                  msg.clockLabel,
                  style: TextStyle(fontSize: 11, color: rx.textMuted),
                ),
            ],
          ),
          if (msg.attachments.isNotEmpty) ...[
            const SizedBox(height: 10),
            _buildAttachmentsWrap(msg.attachments),
          ],
          const SizedBox(height: 10),
          if (msg.text.isEmpty && msg.isStreaming && !hasError)
            Row(
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: rx.warning,
                  ),
                ),
                const SizedBox(width: 9),
                Text(
                  'Awaiting response...',
                  style: TextStyle(fontSize: 13, color: rx.textSecondary),
                ),
              ],
            )
          else if (msg.text.isNotEmpty)
            MarkdownBlocksView(
              content: msg.isStreaming ? '${msg.text} ▌' : msg.text,
              baseFontSize: 14,
            ),
          if (hasError) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: rx.danger.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: rx.danger.withValues(alpha: 0.4),
                ),
              ),
              child: Text(
                msg.error!,
                style: TextStyle(fontSize: 12.5, color: rx.danger),
              ),
            ),
          ],
          if (!msg.isStreaming) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if (msg.text.isNotEmpty)
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: msg.text));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Reply copied')),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 6),
                      decoration: BoxDecoration(
                        color: rx.card,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.copy_rounded,
                              size: 13, color: rx.textSecondary),
                          const SizedBox(width: 5),
                          Text('Copy',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: rx.textSecondary)),
                        ],
                      ),
                    ),
                  ),
                if (isLast) ...[
                  if (msg.text.isNotEmpty) const SizedBox(width: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () =>
                        ref.read(hermesProvider.notifier).regenerateLast(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 6),
                      decoration: BoxDecoration(
                        color: rx.card,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.refresh_rounded,
                              size: 13, color: rx.textSecondary),
                          const SizedBox(width: 5),
                          Text('Regenerate',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: rx.textSecondary)),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAttachmentsWrap(List<HermesAttachment> attachments) {
    final rx = context.rx;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: attachments.map((att) {
        if (att.kind == HermesAttachmentKind.image &&
            File(att.path).existsSync()) {
          return InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _openImageViewer(att.path, att.name),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                width: 124,
                height: 96,
                child: Image.file(
                  File(att.path),
                  fit: BoxFit.cover,
                ),
              ),
            ),
          );
        }
        if (att.kind == HermesAttachmentKind.audio) {
          final playing = _playingAudioId == att.id;
          return InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _togglePlayAudio(att),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                color: rx.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: playing ? rx.accent : rx.border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
                    size: 17,
                    color: playing ? rx.warning : rx.accent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${att.name} (${att.formattedDuration})',
                    style: TextStyle(fontSize: 11.5, color: rx.textPrimary),
                  ),
                ],
              ),
            ),
          );
        }
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: rx.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: rx.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                FileIconHelper.getIcon(att.name, false),
                size: 16,
                color: FileIconHelper.getColor(att.name, false),
              ),
              const SizedBox(width: 6),
              Text(
                '${att.name} (${Formatters.formatBytes(att.size)})',
                style: TextStyle(fontSize: 11.5, color: rx.textPrimary),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildSessionsDrawer(HermesState hermes) {
    final rx = context.rx;
    final chatCount = hermes.sessions.where((s) => !s.isCron).length;
    final cronCount = hermes.sessions.where((s) => s.isCron).length;
    final sessions = hermes.sessions.where((s) {
      if (s.isCron != _drawerShowCron) return false;
      if (_sessionFilter.isEmpty) return true;
      return s.title.toLowerCase().contains(_sessionFilter.toLowerCase());
    }).toList();

    return Drawer(
      backgroundColor: rx.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(28)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: rx.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Image.asset(
                        context.isDark
                            ? 'assets/images/hermes_logo_white.png'
                            : 'assets/images/hermes_logo_black.png',
                        width: 22,
                        height: 22,
                        filterQuality: FilterQuality.medium,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Hermes history',
                        style: AppTheme.headerStyle(
                          fontSize: 17,
                          color: rx.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Sync Firebase & Cron sessions',
                        constraints: const BoxConstraints(),
                        padding: const EdgeInsets.all(6),
                        icon: hermes.syncingCloud
                            ? SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                    strokeWidth: 1.8, color: rx.accent),
                              )
                            : Icon(Icons.sync_rounded,
                                size: 18, color: rx.textSecondary),
                        onPressed: hermes.syncingCloud
                            ? null
                            : () => ref
                                .read(hermesProvider.notifier)
                                .syncAllHistory(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: () {
                      ref.read(hermesProvider.notifier).newSession();
                      Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('New chat'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _sessionSearchCtrl,
                    onChanged: (v) => setState(() => _sessionFilter = v),
                    style: TextStyle(fontSize: 13, color: rx.textPrimary),
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'Search sessions...',
                      prefixIcon: Icon(Icons.search_rounded, size: 17),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: rx.card,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() => _drawerShowCron = false),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: !_drawerShowCron
                                    ? rx.accent
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Chats ($chatCount)',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: !_drawerShowCron
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: !_drawerShowCron
                                      ? rx.onAccent
                                      : rx.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() => _drawerShowCron = true),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _drawerShowCron
                                    ? rx.warning
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Cron ($cronCount)',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: _drawerShowCron
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: _drawerShowCron
                                      ? Colors.black
                                      : rx.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: sessions.isEmpty
                  ? Center(
                      child: Text(
                        _drawerShowCron
                            ? 'No cron runs cached'
                            : 'No matching chats',
                        style: TextStyle(fontSize: 13, color: rx.textMuted),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 14),
                      itemCount: sessions.length,
                      itemBuilder: (_, idx) {
                        final s = sessions[idx];
                        final active = s.id == hermes.activeSessionId;
                        return InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () {
                            ref
                                .read(hermesProvider.notifier)
                                .selectSession(s.id);
                            Navigator.of(context).pop();
                          },
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            decoration: BoxDecoration(
                              color:
                                  active ? rx.accentSoft : Colors.transparent,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            padding: const EdgeInsets.fromLTRB(14, 11, 6, 11),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        s.title,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: active
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: active
                                              ? rx.accent
                                              : rx.textPrimary,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 3),
                                      Row(
                                        children: [
                                          if (s.isCron) ...[
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: rx.warning
                                                    .withValues(alpha: 0.14),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: Text(
                                                'Cron',
                                                style: TextStyle(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: rx.warning,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                          ],
                                          Expanded(
                                            child: Text(
                                              '${s.messages.length} msgs • ${s.updatedLabel}',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: rx.textMuted,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(Icons.delete_outline_rounded,
                                      size: 18, color: rx.textMuted),
                                  onPressed: () => ref
                                      .read(hermesProvider.notifier)
                                      .deleteSession(s.id),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ComposerIconBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color? color;
  final VoidCallback? onTap;

  const _ComposerIconBtn({
    required this.icon,
    required this.tooltip,
    this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: rx.card,
            shape: BoxShape.circle,
          ),
          child: Icon(
            icon,
            size: 19,
            color: onTap == null ? rx.textMuted : (color ?? rx.textPrimary),
          ),
        ),
      ),
    );
  }
}

class _CapabilityTag extends StatelessWidget {
  final String label;

  const _CapabilityTag({required this.label});

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: rx.surface.withValues(alpha: context.isDark ? 0.55 : 0.78),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: rx.textSecondary,
        ),
      ),
    );
  }
}

class _StarterTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String prompt;
  final VoidCallback onTap;

  const _StarterTile({
    required this.icon,
    required this.label,
    required this.prompt,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return OneUiCard(
      radius: 22,
      onTap: onTap,
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: rx.accent),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: rx.textPrimary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            prompt,
            style: TextStyle(
              fontSize: 12,
              color: rx.textSecondary,
              height: 1.35,
            ),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _AttachmentPreviewChip extends StatelessWidget {
  final HermesAttachment attachment;
  final bool isPlaying;
  final VoidCallback? onPlayToggle;
  final VoidCallback onRemove;

  const _AttachmentPreviewChip({
    required this.attachment,
    this.isPlaying = false,
    this.onPlayToggle,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: rx.card,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: rx.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (attachment.kind == HermesAttachmentKind.image &&
              File(attachment.path).existsSync())
            Padding(
              padding: const EdgeInsets.only(right: 7),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.file(
                  File(attachment.path),
                  width: 28,
                  height: 28,
                  fit: BoxFit.cover,
                ),
              ),
            )
          else if (attachment.kind == HermesAttachmentKind.audio)
            InkWell(
              onTap: onPlayToggle,
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Icon(
                  isPlaying ? Icons.stop_rounded : Icons.play_arrow_rounded,
                  size: 19,
                  color: rx.accent,
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(
                FileIconHelper.getIcon(attachment.name, false),
                size: 17,
                color: FileIconHelper.getColor(attachment.name, false),
              ),
            ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: Text(
              attachment.name,
              style: TextStyle(fontSize: 12, color: rx.textPrimary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 6),
          InkWell(
            onTap: onRemove,
            child: Icon(Icons.close_rounded, size: 16, color: rx.textSecondary),
          ),
        ],
      ),
    );
  }
}
