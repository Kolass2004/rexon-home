import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';
import 'package:rexon_home/src/features/music/providers/music_library_provider.dart';
import 'package:rexon_home/src/features/music/providers/music_provider.dart';
import 'package:rexon_home/src/features/music/screens/yt_music_login_screen.dart';
import 'package:rexon_home/src/features/music/widgets/music_artwork.dart';

class MusicSettingsEqualizerScreen extends ConsumerWidget {
  const MusicSettingsEqualizerScreen({super.key});

  String _formatHz(int hz) =>
      hz >= 1000 ? '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)}k' : '$hz';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rx = context.rx;
    final playerState = ref.watch(musicPlayerProvider);
    final libState = ref.watch(musicLibraryProvider);
    final settings = playerState.settings;
    final ctrl = ref.read(musicPlayerProvider.notifier);

    final mono = musicMonoAccent(context);
    return MusicMonoThemeScope(
      child: Scaffold(
      backgroundColor: rx.bg,
      appBar: AppBar(
        backgroundColor: rx.bg,
        elevation: 0,
        title: const Text('Audio, EQ & Quality'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: [
          // 1. Account Card
          _SectionLabel(label: 'YouTube Music Account'),
          OneUiCard(
            padding: const EdgeInsets.all(14),
            onTap: () => showMusicAccountSheet(context, ref),
            child: Row(
              children: [
                MusicArtwork(
                  url: libState.activeAccount?.avatarUrl,
                  size: 46,
                  circular: true,
                  fallbackIcon: Icons.music_note_rounded,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        libState.activeAccount?.name ?? 'Guest Mode (Tap to Sign In)',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: rx.textPrimary,
                        ),
                      ),
                      Text(
                        libState.activeAccount?.email ??
                            'Sync playlists, likes & recommendations',
                        style: TextStyle(fontSize: 12.5, color: rx.textSecondary),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: rx.textMuted),
              ],
            ),
          ),

          const SizedBox(height: 18),
          _SectionLabel(label: 'Hardware Equalizer'),
          OneUiCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.equalizer_rounded, color: mono),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Equalizer',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: rx.textPrimary,
                            ),
                          ),
                          Text(
                            'Preset: ${settings.eqPresetName}',
                            style: TextStyle(fontSize: 12, color: rx.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: settings.eqEnabled,
                      onChanged: (v) => unawaited(ctrl.setEqualizerEnabled(v)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: MusicEqualizerPreset.presets.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final preset = MusicEqualizerPreset.presets[idx];
                      final selected = settings.eqPresetName == preset.name;
                      return ChoiceChip(
                        label: Text(preset.name),
                        selected: selected,
                        onSelected: (_) => unawaited(ctrl.selectEqualizerPreset(preset)),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 170,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (var i = 0; i < playerState.eqBandFrequenciesHz.length; i++)
                        Expanded(
                          child: Column(
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '${(i < settings.eqBandsDb.length ? settings.eqBandsDb[i] : 0.0).toStringAsFixed(1)}dB',
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontFamily: AppTheme.monoFont,
                                    fontSize: 10.5,
                                    color: rx.textSecondary,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: RotatedBox(
                                  quarterTurns: 3,
                                  child: Slider(
                                    value: (i < settings.eqBandsDb.length
                                            ? settings.eqBandsDb[i]
                                            : 0.0)
                                        .clamp(playerState.eqMinDb, playerState.eqMaxDb),
                                    min: playerState.eqMinDb,
                                    max: playerState.eqMaxDb,
                                    onChanged: (v) =>
                                        unawaited(ctrl.setEqualizerBand(i, v)),
                                  ),
                                ),
                              ),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  _formatHz(playerState.eqBandFrequenciesHz[i]),
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontFamily: AppTheme.monoFont,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: rx.textPrimary,
                                  ),
                                ),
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

          const SizedBox(height: 18),
          _SectionLabel(label: 'Playback & Sound'),
          OneUiCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(Icons.speed_rounded, color: mono),
                    const SizedBox(width: 10),
                    Text(
                      'Playback Speed',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: rx.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${settings.playbackSpeed.toStringAsFixed(2)}x',
                      style: TextStyle(
                        fontFamily: AppTheme.monoFont,
                        fontWeight: FontWeight.w700,
                        color: mono,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: settings.playbackSpeed,
                  min: 0.5,
                  max: 2.0,
                  divisions: 15,
                  onChanged: (v) => unawaited(ctrl.setPlaybackSpeed(v)),
                ),
                const Divider(height: 1),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.waves_rounded, color: mono),
                    const SizedBox(width: 10),
                    Text(
                      'Smooth Transition Fade',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: rx.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      settings.crossfadeSeconds == 0
                          ? 'Off'
                          : '${settings.crossfadeSeconds}s',
                      style: TextStyle(
                        fontFamily: AppTheme.monoFont,
                        fontWeight: FontWeight.w700,
                        color: mono,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: settings.crossfadeSeconds.toDouble(),
                  min: 0,
                  max: 12,
                  divisions: 12,
                  onChanged: (v) => unawaited(ctrl.setCrossfadeSeconds(v.round())),
                ),
                const Divider(height: 1),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Skip silence'),
                  subtitle: const Text('Automatically trims quiet gaps in tracks'),
                  value: settings.skipSilence,
                  onChanged: (v) => unawaited(ctrl.setSkipSilence(v)),
                ),
                const Divider(height: 1),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Loudness normalization'),
                  subtitle: const Text('Balances track volume using ReplayGain loudness'),
                  value: settings.normalizeAudio,
                  onChanged: (v) => unawaited(ctrl.setNormalizeAudio(v)),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),
          _SectionLabel(label: 'Audio Quality'),
          OneUiCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.wifi_rounded, color: mono),
                  title: Text(
                    'On Wi-Fi',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: rx.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    '${settings.wifiQuality.label} · ${settings.wifiQuality.hourly}',
                    style: TextStyle(fontSize: 12.5, color: rx.textSecondary),
                  ),
                  trailing: Icon(Icons.chevron_right_rounded, color: rx.textMuted),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const BitChordQualityPickerScreen(
                        isWifi: true,
                      ),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.signal_cellular_alt_rounded, color: mono),
                  title: Text(
                    'Cellular',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: rx.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    '${settings.cellularQuality.label} · ${settings.cellularQuality.hourly}',
                    style: TextStyle(fontSize: 12.5, color: rx.textSecondary),
                  ),
                  trailing: Icon(Icons.chevron_right_rounded, color: rx.textMuted),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const BitChordQualityPickerScreen(
                        isWifi: false,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),
          _SectionLabel(label: 'Lossless & Audio Sources'),
          OneUiCard(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('JioSaavn (up to 320kbps AAC)'),
                  subtitle: const Text('Matched automatically when Lossless or High is active'),
                  value: settings.jiosaavnEnabled,
                  onChanged: (v) => unawaited(ctrl.setJioSaavnEnabled(v)),
                ),
                const Divider(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Lossless Addons',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: rx.textPrimary,
                            ),
                          ),
                          Text(
                            settings.addons.isEmpty
                                ? 'Add a BitChord-compatible lossless addon URL'
                                : '${settings.addons.where((a) => a.enabled).length} of ${settings.addons.length} active',
                            style: TextStyle(fontSize: 12, color: rx.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _showAddAddonDialog(context, ref),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add'),
                    ),
                  ],
                ),
                for (final addon in settings.addons) ...[
                  const Divider(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              addon.displayLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: rx.textPrimary,
                              ),
                            ),
                            Text(
                              addon.url,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: rx.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: addon.enabled,
                        onChanged: (_) => unawaited(ctrl.toggleAddon(addon.id)),
                      ),
                      IconButton(
                        icon: Icon(Icons.delete_outline_rounded,
                            size: 20, color: rx.textMuted),
                        onPressed: () => unawaited(ctrl.removeAddon(addon.id)),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 18),
          _SectionLabel(label: 'Lyrics Providers & Priority'),
          OneUiCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.lyrics_rounded, color: mono),
                  title: Text(
                    'Lyrics Sources & Order',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: rx.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    '${MusicLyricsSource.enabledSet(settings.enabledLyricsSources).length} active • Top: ${MusicLyricsSource.ordered(settings.lyricsSourceOrder).where((s) => settings.enabledLyricsSources.contains(s.name)).firstOrNull?.label ?? MusicLyricsSource.lrcRed.label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: rx.textSecondary),
                  ),
                  trailing: Icon(Icons.chevron_right_rounded, color: rx.textMuted),
                  onTap: () => showMusicLyricsSourcesSheet(context),
                ),
                const Divider(height: 1),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Prefer word-by-word sync'),
                  subtitle: const Text(
                    'Hold out for syllable timings instead of stopping at line sync',
                  ),
                  value: settings.prioritizeSyllableSync,
                  onChanged: (v) =>
                      unawaited(ctrl.setPrioritizeSyllableSync(v)),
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

void showMusicLyricsSourcesSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _LyricsSourcesManagerSheet(),
  );
}

class _LyricsSourcesManagerSheet extends ConsumerWidget {
  const _LyricsSourcesManagerSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rx = context.rx;
    final state = ref.watch(musicPlayerProvider);
    final ctrl = ref.read(musicPlayerProvider.notifier);
    final order = MusicLyricsSource.ordered(state.settings.lyricsSourceOrder);
    final enabled =
        MusicLyricsSource.enabledSet(state.settings.enabledLyricsSources);

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      expand: false,
      builder: (ctx, scrollCtrl) {
        return Container(
          decoration: BoxDecoration(
            color: rx.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: rx.textMuted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Lyrics Sources & Order',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: rx.textPrimary,
                            ),
                          ),
                          Text(
                            'Drag to reorder priority, or toggle providers on/off',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: rx.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          unawaited(ctrl.resetLyricsSourceSettings()),
                      child: const Text('Reset'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ReorderableListView.builder(
                  scrollController: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
                  itemCount: order.length,
                  onReorderItem: (oldIndex, newIndex) {
                    final next = List<MusicLyricsSource>.from(order);
                    final moved = next.removeAt(oldIndex);
                    next.insert(newIndex.clamp(0, next.length), moved);
                    unawaited(ctrl.setLyricsSourceOrder(next));
                  },
                  itemBuilder: (_, idx) {
                    final src = order[idx];
                    final isOn = enabled.contains(src);
                    return Container(
                      key: ValueKey(src.name),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: rx.bg,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: isOn
                              ? musicMonoAccent(ctx).withValues(alpha: 0.35)
                              : rx.textMuted.withValues(alpha: 0.2),
                        ),
                      ),
                      child: ListTile(
                        leading: ReorderableDragStartListener(
                          index: idx,
                          child: Icon(
                            Icons.drag_handle_rounded,
                            color: rx.textMuted,
                          ),
                        ),
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                src.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: rx.textPrimary,
                                ),
                              ),
                            ),
                            if (src.wordSynced) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: musicMonoSoftBg(ctx),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'Word',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: musicMonoAccent(ctx),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        subtitle: Text(
                          src.detail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: rx.textSecondary,
                          ),
                        ),
                        trailing: Switch.adaptive(
                          value: isOn,
                          onChanged: (_) =>
                              unawaited(ctrl.toggleLyricsSource(src)),
                        ),
                        onTap: () => unawaited(ctrl.toggleLyricsSource(src)),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Done'),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String label;

  const _SectionLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w800,
          color: musicMonoAccent(context),
        ),
      ),
    );
  }
}

/// Exact BitChord `"On Wi-Fi"` / `"Cellular"` Audio Quality picker screen matching Screenshot 1.
class BitChordQualityPickerScreen extends ConsumerWidget {
  final bool isWifi;

  const BitChordQualityPickerScreen({
    super.key,
    required this.isWifi,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(musicPlayerProvider.select((s) => s.settings));
    final ctrl = ref.read(musicPlayerProvider.notifier);
    final selected = isWifi ? settings.wifiQuality : settings.cellularQuality;

    // Best first matching BitChord (`AudioQuality.entries.reversed`):
    // Lossless, High, Medium, Low
    final options = MusicAudioQuality.values.reversed.toList(growable: false);

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFF1C1C1E),
                  ),
                  child: const Icon(
                    Icons.chevron_left_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              isWifi ? 'On Wi-Fi' : 'Cellular',
              style: const TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.6,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 20),
            Container(
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C1E),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < options.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 0.5,
                        thickness: 0.5,
                        indent: 18,
                        endIndent: 18,
                        color: Colors.white.withValues(alpha: 0.10),
                      ),
                    _BitChordQualityOptionTile(
                      quality: options[i],
                      selected: options[i] == selected,
                      onTap: () async {
                        if (isWifi) {
                          await ctrl.setWifiQuality(options[i]);
                        } else {
                          await ctrl.setCellularQuality(options[i]);
                        }
                        if (context.mounted) Navigator.of(context).pop();
                      },
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                isWifi ? 'While on wi-fi' : 'While on mobile data',
                style: TextStyle(
                  fontSize: 13.5,
                  color: Colors.white.withValues(alpha: 0.54),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BitChordQualityOptionTile extends StatelessWidget {
  final MusicAudioQuality quality;
  final bool selected;
  final VoidCallback onTap;

  const _BitChordQualityOptionTile({
    required this.quality,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    quality.label,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    quality.hourlyDetail,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.32,
                      color: Colors.white.withValues(alpha: 0.58),
                    ),
                  ),
                ],
              ),
            ),
            if (selected) ...[
              const SizedBox(width: 12),
              const Icon(
                Icons.check_rounded,
                color: Colors.white,
                size: 22,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> _showAddAddonDialog(BuildContext context, WidgetRef ref) async {
  final controller = TextEditingController();
  String? errorText;
  var busy = false;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: const Text('Add Lossless Addon'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter the base URL of a BitChord-compatible audio addon server (/manifest.json, /search, /stream).',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                hintText: 'https://addon.example.com',
                errorText: errorText,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setLocal(() {
                      busy = true;
                      errorText = null;
                    });
                    final err = await ref
                        .read(musicPlayerProvider.notifier)
                        .addAddonByUrl(controller.text);
                    if (err == null) {
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    } else if (ctx.mounted) {
                      setLocal(() {
                        busy = false;
                        errorText = err;
                      });
                    }
                  },
            child: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Add & Verify'),
          ),
        ],
      ),
    ),
  );
  controller.dispose();
}
