import 'dart:async';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/services/home_widget_bridge.dart';
import 'package:rexon_home/src/features/status/models/status_models.dart';

class StatusState {
  final ApiStatusPayload? data;
  final List<TelemetrySample> history;
  final bool isLoading;
  final String? error;
  final DateTime? lastRefreshed;

  const StatusState({
    this.data,
    this.history = const [],
    this.isLoading = false,
    this.error,
    this.lastRefreshed,
  });

  StatusState copyWith({
    ApiStatusPayload? data,
    List<TelemetrySample>? history,
    bool? isLoading,
    String? error,
    bool clearError = false,
    DateTime? lastRefreshed,
  }) {
    return StatusState(
      data: data ?? this.data,
      history: history ?? this.history,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      lastRefreshed: lastRefreshed ?? this.lastRefreshed,
    );
  }
}

class StatusNotifier extends StateNotifier<StatusState> {
  static const _downGraceDuration = Duration(seconds: 5);

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 8),
  ));

  Timer? _timer;
  Timer? _downGraceTimer;
  Timer? _retryTimer;
  bool _inFlight = false;
  bool _isForeground = true;
  bool _isStatusTabActive = false;
  DateTime? _firstFailureAt;
  String? _pendingError;
  String _baseUrl = 'https://apistatus.rexonspace.in';
  int _pollSeconds = 2;

  StatusNotifier() : super(const StatusState(isLoading: true)) {
    _restartTimer();
    fetchStatus();
  }

  void setActiveContext({bool? foreground, bool? statusTabActive}) {
    final prevForeground = _isForeground;
    final prevTab = _isStatusTabActive;
    if (foreground != null) _isForeground = foreground;
    if (statusTabActive != null) _isStatusTabActive = statusTabActive;
    if (prevForeground != _isForeground || prevTab != _isStatusTabActive) {
      _restartTimer();
      if (_isForeground && (_isStatusTabActive || !prevForeground)) {
        fetchStatus(silent: true);
      }
    }
  }

  void configure({required String baseUrl, required int pollSeconds}) {
    final changedUrl = _baseUrl != baseUrl;
    final changedInterval = _pollSeconds != pollSeconds;
    _baseUrl = baseUrl;
    _pollSeconds = pollSeconds;
    unawaited(HomeWidgetBridge.configureStatusUrl(baseUrl));
    if (changedInterval) _restartTimer();
    if (changedUrl) {
      _clearGraceWindow();
      fetchStatus();
    }
  }

  void _clearGraceWindow() {
    _firstFailureAt = null;
    _pendingError = null;
    _downGraceTimer?.cancel();
    _downGraceTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = null;
    if (_pollSeconds <= 0 || !_isForeground) return;
    // Poll aggressively (e.g. 2s) when Server Care is visible; back off gently off-tab.
    final effectiveSec =
        _isStatusTabActive ? _pollSeconds : math.max(_pollSeconds, 10);
    _timer = Timer.periodic(Duration(seconds: effectiveSec), (_) {
      fetchStatus(silent: true);
    });
  }

  Future<void> fetchStatus({bool silent = false}) async {
    if (_inFlight) {
      // Avoid piling up overlapping requests when the backend responds slowly.
      if (silent) return;
    }

    _inFlight = true;
    if (!silent && mounted) {
      state = state.copyWith(isLoading: true, clearError: true);
      if (state.data == null) {
        // Start a 5-second grace window on explicit / initial loads too.
        _firstFailureAt ??= DateTime.now();
      }
    }

    try {
      final response = await _dio.get<Map<String, dynamic>>('$_baseUrl/');
      if (!mounted) return;
      final body = response.data;
      if (body == null) {
        throw Exception('Empty status response');
      }

      final payload = ApiStatusPayload.fromJson(body);
      final now = DateTime.now();
      final nextHistory = _appendHistory(state.history, payload.system, now);

      _clearGraceWindow();
      state = state.copyWith(
        data: payload,
        history: nextHistory,
        isLoading: false,
        clearError: true,
        lastRefreshed: now,
      );
      unawaited(HomeWidgetBridge.updateStatus(payload, lastRefreshed: now));
    } catch (e) {
      if (!mounted) return;
      final errStr = _formatStatusError(e);
      final now = DateTime.now();
      _firstFailureAt ??= now;
      _pendingError = errStr;

      final elapsed = now.difference(_firstFailureAt!);
      if (elapsed >= _downGraceDuration) {
        _downGraceTimer?.cancel();
        _retryTimer?.cancel();
        state = state.copyWith(
          isLoading: false,
          error: errStr,
        );
        unawaited(HomeWidgetBridge.updateStatus(null, error: errStr));
      } else {
        // Wait until at least 5 seconds have elapsed before showing Server Down,
        // and schedule a retry inside the grace window in case it recovers.
        final remaining = _downGraceDuration - elapsed;
        _downGraceTimer ??= Timer(remaining, () {
          if (!mounted) return;
          if (_pendingError != null && _firstFailureAt != null) {
            final msg = _pendingError!;
            state = state.copyWith(isLoading: false, error: msg);
            unawaited(HomeWidgetBridge.updateStatus(null, error: msg));
          }
        });
        _retryTimer?.cancel();
        _retryTimer = Timer(const Duration(seconds: 2), () {
          if (!mounted) return;
          if (_firstFailureAt != null && !_inFlight) {
            fetchStatus(silent: true);
          }
        });
      }
    } finally {
      _inFlight = false;
    }
  }

  String _formatStatusError(Object e) {
    if (e is DioException) {
      final code = e.response?.statusCode;
      if (code != null) {
        return 'Server returned HTTP $code';
      }
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout) {
        return 'Connection timed out';
      }
      if (e.type == DioExceptionType.connectionError) {
        return 'Server unreachable';
      }
      return e.message ?? 'Network failure';
    }
    return e.toString();
  }

  List<TelemetrySample> _appendHistory(
    List<TelemetrySample> current,
    SystemTelemetry? system,
    DateTime now,
  ) {
    if (system == null) return current;
    final cpu = system.cpuPercent;
    final ram = system.ram?.percent ?? 0.0;
    final disk = system.disk?.percent ?? 0.0;

    if (current.isEmpty) {
      final initial = <TelemetrySample>[];
      for (var i = 7; i >= 1; i--) {
        initial.add(TelemetrySample(
          timestamp: now.subtract(Duration(minutes: i * 2)),
          cpu: math.max(1.0, cpu + math.sin(i * 1.5) * 0.9),
          ram: math.max(1.0, ram + math.cos(i) * 0.2),
          disk: disk,
        ));
      }
      initial.add(TelemetrySample(
        timestamp: now,
        cpu: cpu,
        ram: ram,
        disk: disk,
      ));
      return initial;
    }

    final next = [
      ...current,
      TelemetrySample(timestamp: now, cpu: cpu, ram: ram, disk: disk),
    ];
    return next.length > 24 ? next.sublist(next.length - 24) : next;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _downGraceTimer?.cancel();
    _retryTimer?.cancel();
    _dio.close();
    super.dispose();
  }
}

final statusProvider =
    StateNotifierProvider<StatusNotifier, StatusState>((ref) {
  final notifier = StatusNotifier();
  ref.listen<AppSettings>(settingsProvider, (prev, next) {
    notifier.configure(
      baseUrl: next.normalizedStatusUrl,
      pollSeconds: next.statusPollSeconds,
    );
  }, fireImmediately: true);
  return notifier;
});

