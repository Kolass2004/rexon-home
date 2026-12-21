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

    return Scaffold(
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
                    Icon(Icons.equalizer_rounded, color: rx.accent),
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
                    Icon(Icons.speed_rounded, color: rx.accent),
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
                        color: rx.accent,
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
                    Icon(Icons.waves_rounded, color: rx.accent),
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
                        color: rx.accent,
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
          _SectionLabel(label: 'Streaming Bitrate Cap'),
          OneUiCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                _QualityRow(
                  label: 'Wi-Fi Streaming Quality',
                  selectedKbps: settings.wifiMaxKbps,
                  options: const [
                    (9999, 'Auto (Best)'),
                    (256, 'High (256k)'),
                    (192, 'Medium (192k)'),
                    (128, 'Standard (128k)'),
                  ],
                  onChanged: (v) => unawaited(ctrl.setWifiMaxKbps(v)),
                ),
                const Divider(height: 20),
                _QualityRow(
                  label: 'Mobile Data Quality',
                  selectedKbps: settings.mobileMaxKbps,
                  options: const [
                    (9999, 'Best'),
                    (192, 'Balanced (192k)'),
                    (128, 'Saver (128k)'),
                    (64, 'Low (64k)'),
                  ],
                  onChanged: (v) => unawaited(ctrl.setMobileMaxKbps(v)),
                ),
              ],
            ),
          ),
        ],
      ),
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
          color: context.rx.accent,
        ),
      ),
    );
  }
}

class _QualityRow extends StatelessWidget {
  final String label;
  final int selectedKbps;
  final List<(int, String)> options;
  final ValueChanged<int> onChanged;

  const _QualityRow({
    required this.label,
    required this.selectedKbps,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: context.rx.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: options.map((opt) {
            final selected = selectedKbps == opt.$1;
            return ChoiceChip(
              label: Text(opt.$2),
              selected: selected,
              onSelected: (_) => onChanged(opt.$1),
            );
          }).toList(),
        ),
      ],
    );
  }
}
