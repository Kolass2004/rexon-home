import 'dart:convert';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AppSettings {
  final String statusBaseUrl;
  final String cloudBaseUrl;
  final String hermesBaseUrl;
  final String hermesApiKey;
  final int statusPollSeconds; // 0 = paused
  final bool bgSyncEnabled;
  final bool onboardingCompleted;
  final ThemeMode themeMode;
  final bool isLoaded;

  const AppSettings({
    this.statusBaseUrl = 'https://apistatus.rexonspace.in',
    this.cloudBaseUrl = 'https://cloud.rexonspace.in',
    this.hermesBaseUrl = 'https://hermes-api.rexonspace.in',
    this.hermesApiKey =
        '397b23697428ef08a040f4744b4af3debce9bfaea0248acdbf776c94273139a0',
    this.statusPollSeconds = 2,
    this.bgSyncEnabled = true,
    this.onboardingCompleted = false,
    this.themeMode = ThemeMode.system,
    this.isLoaded = false,
  });

  String get normalizedStatusUrl {
    final trimmed = statusBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return trimmed.isEmpty ? 'https://apistatus.rexonspace.in' : trimmed;
  }

  String get normalizedCloudUrl {
    final trimmed = cloudBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return trimmed.isEmpty ? 'https://cloud.rexonspace.in' : trimmed;
  }

  String get normalizedHermesUrl {
    final trimmed = hermesBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return trimmed.isEmpty ? 'https://hermes-api.rexonspace.in' : trimmed;
  }

  AppSettings copyWith({
    String? statusBaseUrl,
    String? cloudBaseUrl,
    String? hermesBaseUrl,
    String? hermesApiKey,
    int? statusPollSeconds,
    bool? bgSyncEnabled,
    bool? onboardingCompleted,
    ThemeMode? themeMode,
    bool? isLoaded,
  }) {
    return AppSettings(
      statusBaseUrl: statusBaseUrl ?? this.statusBaseUrl,
      cloudBaseUrl: cloudBaseUrl ?? this.cloudBaseUrl,
      hermesBaseUrl: hermesBaseUrl ?? this.hermesBaseUrl,
      hermesApiKey: hermesApiKey ?? this.hermesApiKey,
      statusPollSeconds: statusPollSeconds ?? this.statusPollSeconds,
      bgSyncEnabled: bgSyncEnabled ?? this.bgSyncEnabled,
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
      themeMode: themeMode ?? this.themeMode,
      isLoaded: isLoaded ?? this.isLoaded,
    );
  }

  Map<String, dynamic> toJson() => {
        'statusBaseUrl': statusBaseUrl,
        'cloudBaseUrl': cloudBaseUrl,
        'hermesBaseUrl': hermesBaseUrl,
        'hermesApiKey': hermesApiKey,
        'statusPollSeconds': statusPollSeconds,
        'bgSyncEnabled': bgSyncEnabled,
        'onboardingCompleted': onboardingCompleted,
        'themeMode': themeMode.name,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final modeStr = (json['themeMode'] as String?) ?? 'system';
    final parsedMode = ThemeMode.values.firstWhere(
      (m) => m.name == modeStr,
      orElse: () => ThemeMode.system,
    );
    return AppSettings(
      statusBaseUrl:
          (json['statusBaseUrl'] as String?) ?? 'https://apistatus.rexonspace.in',
      cloudBaseUrl:
          (json['cloudBaseUrl'] as String?) ?? 'https://cloud.rexonspace.in',
      hermesBaseUrl:
          (json['hermesBaseUrl'] as String?) ?? 'https://hermes-api.rexonspace.in',
      hermesApiKey: (json['hermesApiKey'] as String?) ??
          '397b23697428ef08a040f4744b4af3debce9bfaea0248acdbf776c94273139a0',
      statusPollSeconds: (json['statusPollSeconds'] as int?) ?? 2,
      bgSyncEnabled: (json['bgSyncEnabled'] as bool?) ?? true,
      onboardingCompleted: (json['onboardingCompleted'] as bool?) ?? false,
      themeMode: parsedMode,
      isLoaded: true,
    );
  }
}

class SettingsNotifier extends StateNotifier<AppSettings> {
  static const _storage = FlutterSecureStorage();
  static const _settingsKey = 'rexon_home_settings_v1';

  SettingsNotifier() : super(const AppSettings()) {
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await _storage.read(key: _settingsKey);
      if (raw != null && raw.isNotEmpty) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        state = AppSettings.fromJson(map);
        return;
      }
    } catch (_) {
      // Keep defaults on read failure.
    }
    if (mounted) state = state.copyWith(isLoaded: true);
  }

  Future<void> _save(AppSettings next) async {
    if (!mounted) return;
    state = next;
    try {
      await _storage.write(key: _settingsKey, value: jsonEncode(next.toJson()));
    } catch (_) {}
  }

  Future<void> updateUrls({
    required String statusBaseUrl,
    required String cloudBaseUrl,
    String? hermesBaseUrl,
    String? hermesApiKey,
  }) async {
    await _save(state.copyWith(
      statusBaseUrl: statusBaseUrl.trim(),
      cloudBaseUrl: cloudBaseUrl.trim(),
      hermesBaseUrl: hermesBaseUrl?.trim(),
      hermesApiKey: hermesApiKey?.trim(),
    ));
  }

  Future<void> setStatusPollSeconds(int seconds) async {
    await _save(state.copyWith(statusPollSeconds: seconds));
  }

  Future<void> setBgSyncEnabled(bool enabled) async {
    await _save(state.copyWith(bgSyncEnabled: enabled));
  }

  Future<void> setOnboardingCompleted(bool completed) async {
    await _save(state.copyWith(onboardingCompleted: completed, isLoaded: true));
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await _save(state.copyWith(themeMode: mode));
  }

  Future<void> resetDefaults() async {
    await _save(AppSettings(
      onboardingCompleted: state.onboardingCompleted,
      themeMode: state.themeMode,
      isLoaded: true,
    ));
  }

  /// Resets in-memory settings cleanly after full local storage wipe on logout
  /// without writing anything back to disk.
  void resetForFullLogout() {
    state = const AppSettings(onboardingCompleted: false, isLoaded: true);
  }
}

final settingsProvider =
    StateNotifierProvider<SettingsNotifier, AppSettings>((ref) {
  return SettingsNotifier();
});

/// Set temporarily when opening the Setup Wizard manually from Settings so it
/// does not immediately auto-bypass back to Home on Firestore check.
final skipAutoOnboardingBypassProvider = StateProvider<bool>((ref) => false);

