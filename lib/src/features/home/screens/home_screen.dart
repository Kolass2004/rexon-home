import 'dart:ui' show ImageFilter;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/authenticator/providers/totp_provider.dart';
import 'package:rexon_home/src/features/authenticator/screens/totp_home_screen.dart';
import 'package:rexon_home/src/features/hermes/screens/hermes_chat_screen.dart';
import 'package:rexon_home/src/features/home/models/home_models.dart';
import 'package:rexon_home/src/features/home/providers/calendar_provider.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';
import 'package:rexon_home/src/features/home/providers/home_provider.dart';
import 'package:rexon_home/src/features/home/screens/calendar_screen.dart';
import 'package:rexon_home/src/features/home/screens/weather_forecast_screen.dart';
import 'package:rexon_home/src/features/home/widgets/calendar_event_widgets.dart';
import 'package:url_launcher/url_launcher.dart';

class HomeScreen extends ConsumerWidget {
  static const _gmailChannel = MethodChannel('rexon_home/gmail');
  final VoidCallback onOpenSettings;

  const HomeScreen({
    super.key,
    required this.onOpenSettings,
  });

  String _greetingFor(DateTime now) {
    final h = now.hour;
    if (h < 5) return 'Good night';
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    if (h < 22) return 'Good evening';
    return 'Good night';
  }

  String _briefHeadline(
    int ongoing,
    int upcoming,
    int totalEvents,
    int unreadMails,
    bool hasGoogle,
  ) {
    if (!hasGoogle) {
      return 'Your weather & daily brief at a glance.';
    }
    final parts = <String>[];
    if (ongoing > 0) {
      parts.add('$ongoing ongoing event${ongoing > 1 ? 's' : ''}');
    } else if (upcoming > 0) {
      parts.add('$upcoming upcoming event${upcoming > 1 ? 's' : ''}');
    } else if (totalEvents > 0) {
      parts.add('All $totalEvents events wrapped up');
    } else {
      parts.add('Clear schedule today');
    }

    if (unreadMails > 0) {
      parts.add('$unreadMails unread email${unreadMails > 1 ? 's' : ''}');
    } else {
      parts.add('Inbox caught up');
    }
    return parts.join(' • ');
  }

  Future<void> _changeCityDialog(
      BuildContext context, WidgetRef ref, String currentCity) async {
    final ctrl = TextEditingController(text: currentCity);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Weather Location'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'e.g. Silukuvarpatty'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (res != null && res.isNotEmpty) {
      await ref.read(homeProvider.notifier).setCity(res);
    }
  }

  void _openCalendar(
    BuildContext context, {
    CalendarViewMode initialView = CalendarViewMode.month,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CalendarScreen(
          initialView: initialView,
          onOpenSettings: onOpenSettings,
        ),
      ),
    );
  }

  ({String label, Color color}) _eventBadgeStyle(
      BuildContext context, CalendarEventItem ev, DateTime now) =>
      eventBadgeStyle(context, ev, now);

  Future<void> _openInGmail(
    ScaffoldMessengerState? messenger,
    GmailMessageItem mail,
    String? accountEmail,
  ) async {
    final url = mail.openUrl(accountEmail: accountEmail);
    try {
      await _gmailChannel.invokeMethod<bool>('openMail', {'url': url});
    } catch (_) {
      try {
        final ok = await launchUrl(
          Uri.parse(url),
          mode: LaunchMode.externalApplication,
        );
        if (!ok) {
          messenger?.showSnackBar(
            const SnackBar(content: Text('Could not open Gmail link.')),
          );
        }
      } catch (e) {
        messenger?.showSnackBar(
          SnackBar(content: Text('Could not open Gmail: $e')),
        );
      }
    }
  }

  void _showMailDetail(
      BuildContext context, GmailMessageItem mail, String? accountEmail) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) {
        final rx = ctx.rx;
        return Padding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _SenderAvatar(sender: mail.from, size: 42),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _senderDisplayName(mail.from),
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: rx.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            mail.dateLabel,
                            style: TextStyle(
                              fontSize: 12,
                              color: rx.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    OneUiPillBadge(
                      label: mail.isUnread ? 'Unread' : 'Read',
                      color: mail.isUnread ? rx.accent : rx.textMuted,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  mail.subject,
                  style: TextStyle(
                    fontFamily: AppTheme.headerFont,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: rx.textPrimary,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: rx.card,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Text(
                    mail.snippet.isEmpty
                        ? '(No preview available)'
                        : mail.snippet,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.5,
                      color: rx.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text('Close'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          final messenger = ScaffoldMessenger.maybeOf(context);
                          Navigator.of(ctx).pop();
                          _openInGmail(messenger, mail, accountEmail);
                        },
                        icon: const Icon(Icons.open_in_new_rounded, size: 17),
                        label: const Text('Open in Gmail'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final googleAuth = ref.watch(googleAuthProvider);
    final settings = ref.watch(settingsProvider);
    final totp = ref.watch(totpProvider);
    final rx = context.rx;
    final isDark = context.isDark;
    final now = DateTime.now();

    final ongoingCount = home.events
        .where((e) => e.lifecycleAt(now) == EventLifecycle.ongoing)
        .length;
    final upcomingCount = home.events
        .where((e) => e.lifecycleAt(now) == EventLifecycle.upcoming)
        .length;
    final unreadCount = home.mails.where((m) => m.isUnread).length;
    final hasGoogle = googleAuth.isSignedIn && googleAuth.hasScopes;

    final wx = home.weather;
    final uvVal = wx?.uvIndex;
    final uvLabel =
        uvVal != null ? '${uvVal.toStringAsFixed(1)} ${wx!.uvLevel}' : '--';
    final uvColor = uvColorFor(uvVal, rx: rx);

    final weatherVisual = wx != null
        ? weatherVisualFor(wx.weatherCode, wx.isDay)
        : (icon: Icons.cloud_outlined, color: rx.textMuted);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => ref.read(homeProvider.notifier).refreshAll(),
          color: rx.accent,
          backgroundColor: rx.surface,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // ── Samsung Now Brief Editorial Greeting Header ─────────────
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Image.asset(
                            'assets/images/nature.png',
                            width: 36,
                            height: 36,
                            color: rx.textPrimary,
                            filterQuality: FilterQuality.medium,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            DateFormat('EEE, MMM d').format(now),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: rx.textSecondary,
                            ),
                          ),
                          const Spacer(),
                          // Quick Light / Dark theme toggle
                          IconButton(
                            tooltip:
                                isDark ? 'Switch to Light' : 'Switch to Dark',
                            onPressed: () {
                              final nextMode = isDark
                                  ? ThemeMode.light
                                  : ThemeMode.dark;
                              ref
                                  .read(settingsProvider.notifier)
                                  .setThemeMode(nextMode);
                            },
                            icon: Icon(
                              isDark
                                  ? Icons.light_mode_outlined
                                  : Icons.dark_mode_outlined,
                              size: 20,
                              color: rx.textSecondary,
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                          const SizedBox(width: 4),
                          // Hermes AI Liquid Glass capsule button
                          _LiquidGlassHermesButton(
                            isDark: isDark,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const HermesChatScreen(),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${_greetingFor(now)} ${(googleAuth.effectiveDisplayName != null && googleAuth.effectiveDisplayName!.trim().isNotEmpty) ? googleAuth.effectiveDisplayName!.trim() : 'Kolassrexon J'}',
                          style: TextStyle(
                            fontFamily: AppTheme.headerFont,
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            color: rx.textPrimary,
                            letterSpacing: -0.6,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _briefHeadline(
                          ongoingCount,
                          upcomingCount,
                          home.events.length,
                          unreadCount,
                          hasGoogle,
                        ),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: rx.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // ── Body Sections ──────────────────────────────────────────
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    _WeatherBriefCard(
                      home: home,
                      icon: weatherVisual.icon,
                      iconColor: weatherVisual.color,
                      uvLabel: uvLabel,
                      uvColor: uvColor,
                      onOpenForecast: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const WeatherForecastScreen(),
                        ),
                      ),
                      onEditCity: () =>
                          _changeCityDialog(context, ref, home.city),
                    ),

                    const SizedBox(height: 12),

                    _DayKpiStrip(
                      isSignedIn: hasGoogle,
                      eventCount: home.events.length,
                      ongoingCount: ongoingCount,
                      upcomingCount: upcomingCount,
                      mailCount: home.mails.length,
                      unreadCount: unreadCount,
                      onTapSchedule: () => _openCalendar(context),
                    ),

                    const SizedBox(height: 12),

                    // Rexon Authenticator One UI Card
                    OneUiCard(
                      onTap: () => TotpHomeScreen.authenticateAndOpen(context),
                      padding: const EdgeInsets.fromLTRB(16, 15, 14, 15),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: rx.accentSoft,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              Icons.verified_user_rounded,
                              size: 21,
                              color: rx.accent,
                            ),
                          ),
                          const SizedBox(width: 13),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Rexon Authenticator',
                                  style: AppTheme.headerStyle(
                                    fontSize: 15.5,
                                    color: rx.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  totp.encryptedCount > 0
                                      ? '${totp.encryptedCount} account${totp.encryptedCount == 1 ? '' : 's'} · Tap to unlock'
                                      : '2FA TOTP vault · Tap to unlock',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: rx.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: rx.card,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.lock_outline_rounded,
                                  size: 13.5,
                                  color: rx.textSecondary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Locked',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: rx.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: rx.textMuted,
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    _SectionHeader(
                      icon: Icons.calendar_today_rounded,
                      title: "Today's schedule",
                      trailing: hasGoogle
                          ? '${home.events.length} event${home.events.length == 1 ? '' : 's'}'
                          : null,
                      actionLabel: 'View calendar',
                      onActionTap: () => _openCalendar(context),
                    ),
                    const SizedBox(height: 10),
                    _buildCalendarCard(context, ref, home, googleAuth, now),

                    const SizedBox(height: 20),

                    _SectionHeader(
                      icon: Icons.mail_outline_rounded,
                      title: "Today's inbox",
                      trailing: hasGoogle
                          ? '$unreadCount unread of ${home.mails.length}'
                          : null,
                    ),
                    const SizedBox(height: 10),
                    _buildMailsCard(context, ref, home, googleAuth),

                    // Subtle footer hint with theme indicator
                    const SizedBox(height: 20),
                    Center(
                      child: Text(
                        'Theme: ${settings.themeMode.name[0].toUpperCase()}${settings.themeMode.name.substring(1)} • Pull down to refresh',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: rx.textMuted,
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCalendarCard(
    BuildContext context,
    WidgetRef ref,
    HomeState home,
    GoogleAuthState auth,
    DateTime now,
  ) {
    final rx = context.rx;
    if (auth.isRestoring && home.events.isEmpty) {
      return const _LoadingBox();
    }

    if (!auth.isRestoring && (!auth.isSignedIn || !auth.hasScopes)) {
      return _GoogleConnectCard(
        icon: Icons.calendar_today_rounded,
        title: !auth.isSignedIn
            ? 'Connect Google account'
            : 'Allow Calendar access',
        subtitle: !auth.isSignedIn
            ? 'Sign in inside Settings to view today’s events.'
            : 'Grant read access to sync today’s schedule.',
        actionLabel: !auth.isSignedIn ? 'Open Settings' : 'Authorize',
        onTap: !auth.isSignedIn
            ? onOpenSettings
            : () =>
                ref.read(googleAuthProvider.notifier).authorizeCalendarAndMail(),
      );
    }

    if (home.loadingEvents && home.events.isEmpty) {
      return const _LoadingBox();
    }

    if (home.eventsError != null && home.events.isEmpty) {
      return _InfoBox(home.eventsError!, icon: Icons.error_outline_rounded);
    }

    if (home.events.isEmpty) {
      return const _InfoBox(
        'Nothing scheduled for today — enjoy your day.',
        icon: Icons.event_available_rounded,
      );
    }

    return OneUiCard(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          for (var i = 0; i < home.events.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 18,
                endIndent: 18,
                color: rx.border,
              ),
            _EventRow(
              event: home.events[i],
              now: now,
              badge: _eventBadgeStyle(context, home.events[i], now),
              onTap: () => showCalendarEventDetailSheet(context, home.events[i]),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMailsCard(
    BuildContext context,
    WidgetRef ref,
    HomeState home,
    GoogleAuthState auth,
  ) {
    final rx = context.rx;
    if (auth.isRestoring && home.mails.isEmpty) {
      return const _LoadingBox();
    }

    if (!auth.isRestoring && (!auth.isSignedIn || !auth.hasScopes)) {
      return _GoogleConnectCard(
        icon: Icons.mail_outline_rounded,
        title: !auth.isSignedIn
            ? 'Connect Google account'
            : 'Allow Gmail access',
        subtitle: !auth.isSignedIn
            ? 'Sign in inside Settings to preview today’s inbox.'
            : 'Grant read access to sync recent messages.',
        actionLabel: !auth.isSignedIn ? 'Open Settings' : 'Authorize',
        onTap: !auth.isSignedIn
            ? onOpenSettings
            : () =>
                ref.read(googleAuthProvider.notifier).authorizeCalendarAndMail(),
      );
    }

    if (home.loadingMails && home.mails.isEmpty) {
      return const _LoadingBox();
    }

    if (home.mailsError != null && home.mails.isEmpty) {
      return _InfoBox(home.mailsError!, icon: Icons.error_outline_rounded);
    }

    if (home.mails.isEmpty) {
      return const _InfoBox(
        'Inbox clear today — no new messages.',
        icon: Icons.mark_email_read_outlined,
      );
    }

    return OneUiCard(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          for (var i = 0; i < home.mails.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 68,
                endIndent: 18,
                color: rx.border,
              ),
            _MailRow(
              mail: home.mails[i],
              onTap: () =>
                  _showMailDetail(context, home.mails[i], auth.effectiveEmail),
            ),
          ],
        ],
      ),
    );
  }
}

class _WeatherBriefCard extends StatelessWidget {
  final HomeState home;
  final IconData icon;
  final Color iconColor;
  final String uvLabel;
  final Color uvColor;
  final VoidCallback onOpenForecast;
  final VoidCallback onEditCity;

  const _WeatherBriefCard({
    required this.home,
    required this.icon,
    required this.iconColor,
    required this.uvLabel,
    required this.uvColor,
    required this.onOpenForecast,
    required this.onEditCity,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isDark = context.isDark;
    final w = home.weather;

    final glassFill = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : rx.surface.withValues(alpha: 0.72);
    final glassBorder = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : rx.border.withValues(alpha: 0.7);
    final forecastAccent = isDark ? const Color(0xFF70A8FF) : rx.accent;

    return OneUiCard(
      radius: 28,
      onTap: onOpenForecast,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [rx.briefStart, rx.briefMid, rx.briefEnd],
      ),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: onEditCity,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: glassFill,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: glassBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.location_on_rounded,
                          size: 14, color: forecastAccent),
                      const SizedBox(width: 5),
                      Text(
                        w?.city.split(',').first ?? home.city,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: rx.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(Icons.edit_outlined, size: 12, color: rx.textMuted),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: glassFill,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '48h Forecast',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: forecastAccent,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded,
                        size: 16, color: forecastAccent),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: w != null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${w.temperature.round()}°',
                            style: TextStyle(
                              fontFamily: AppTheme.headerFont,
                              fontSize: 44,
                              height: 1.0,
                              fontWeight: FontWeight.w700,
                              color: rx.textPrimary,
                              letterSpacing: -1.5,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            w.condition,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: rx.textSecondary,
                            ),
                          ),
                        ],
                      )
                    : Text(
                        home.loadingWeather
                            ? 'Checking sky...'
                            : (home.weatherError ?? 'Weather unavailable'),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: rx.textSecondary,
                        ),
                      ),
              ),
              Container(
                width: 66,
                height: 66,
                decoration: BoxDecoration(
                  color: glassFill,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Icon(icon, size: 36, color: iconColor),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _WeatherGlassStat(
                  icon: Icons.water_drop_rounded,
                  label: 'Humidity',
                  value: w != null ? '${w.humidity}%' : '--',
                  tint: rx.info,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _WeatherGlassStat(
                  icon: Icons.air_rounded,
                  label: 'Wind',
                  value: w != null ? '${w.windSpeed.round()} km/h' : '--',
                  tint: rx.accent,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _WeatherGlassStat(
                  icon: Icons.wb_sunny_rounded,
                  label: 'UV Index',
                  value: uvLabel,
                  tint: uvColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WeatherGlassStat extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color tint;

  const _WeatherGlassStat({
    required this.icon,
    required this.label,
    required this.value,
    required this.tint,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isDark = context.isDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : rx.surface.withValues(alpha: 0.76),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 13, color: tint),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: rx.textSecondary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: rx.textPrimary,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _DayKpiStrip extends StatelessWidget {
  final bool isSignedIn;
  final int eventCount;
  final int ongoingCount;
  final int upcomingCount;
  final int mailCount;
  final int unreadCount;
  final VoidCallback? onTapSchedule;

  const _DayKpiStrip({
    required this.isSignedIn,
    required this.eventCount,
    required this.ongoingCount,
    required this.upcomingCount,
    required this.mailCount,
    required this.unreadCount,
    this.onTapSchedule,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final String eventStatus;
    final Color eventColor;
    if (!isSignedIn) {
      eventStatus = 'Not linked';
      eventColor = rx.textSecondary;
    } else if (ongoingCount > 0) {
      eventStatus = '$ongoingCount live now';
      eventColor = rx.success;
    } else if (upcomingCount > 0) {
      eventStatus = '$upcomingCount upcoming';
      eventColor = rx.warning;
    } else {
      eventStatus = eventCount > 0 ? 'Completed' : 'Clear day';
      eventColor = rx.textSecondary;
    }

    final String mailStatus;
    final Color mailColor;
    if (!isSignedIn) {
      mailStatus = 'Not linked';
      mailColor = rx.textSecondary;
    } else if (unreadCount > 0) {
      mailStatus = '$unreadCount unread';
      mailColor = rx.accent;
    } else {
      mailStatus = mailCount > 0 ? 'All read' : 'No mail';
      mailColor = rx.textSecondary;
    }

    return Row(
      children: [
        Expanded(
          child: _KpiTile(
            icon: Icons.event_note_rounded,
            label: 'Schedule',
            value: isSignedIn ? '$eventCount' : '--',
            status: eventStatus,
            statusColor: eventColor,
            onTap: onTapSchedule,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _KpiTile(
            icon: Icons.inbox_rounded,
            label: 'Inbox today',
            value: isSignedIn ? '$mailCount' : '--',
            status: mailStatus,
            statusColor: mailColor,
          ),
        ),
      ],
    );
  }
}

class _KpiTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String status;
  final Color statusColor;
  final VoidCallback? onTap;

  const _KpiTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.status,
    required this.statusColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return OneUiCard(
      radius: 22,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: rx.accent),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: rx.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontFamily: AppTheme.headerFont,
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: rx.textPrimary,
                ),
              ),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  final CalendarEventItem event;
  final DateTime now;
  final ({String label, Color color}) badge;
  final VoidCallback onTap;

  const _EventRow({
    required this.event,
    required this.now,
    required this.badge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final ended = event.lifecycleAt(now) == EventLifecycle.ended;
    final ongoing = event.lifecycleAt(now) == EventLifecycle.ongoing;
    final startLabel =
        event.isAllDay || event.start == null ? 'ALL DAY' : DateFormat('HH:mm').format(event.start!);
    final endLabel = event.isAllDay || event.end == null
        ? null
        : DateFormat('HH:mm').format(event.end!);

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 56,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                color: ongoing
                    ? badge.color.withValues(alpha: 0.14)
                    : rx.card,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  Text(
                    startLabel,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: ongoing
                          ? badge.color
                          : (ended ? rx.textMuted : rx.textPrimary),
                    ),
                  ),
                  if (endLabel != null)
                    Text(
                      endLabel,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: rx.textMuted,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: ended ? rx.textMuted : rx.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (event.location != null &&
                      event.location!.trim().isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Icon(Icons.place_outlined,
                            size: 13, color: rx.textMuted),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            event.location!.trim(),
                            style: TextStyle(
                              fontSize: 12,
                              color: rx.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            OneUiPillBadge(label: badge.label, color: badge.color),
          ],
        ),
      ),
    );
  }
}

class _MailRow extends StatelessWidget {
  final GmailMessageItem mail;
  final VoidCallback onTap;

  const _MailRow({required this.mail, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final sender = _senderDisplayName(mail.from);

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            _SenderAvatar(sender: mail.from, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (mail.isUnread) ...[
                        Container(
                          width: 7,
                          height: 7,
                          margin: const EdgeInsets.only(right: 6),
                          decoration: BoxDecoration(
                            color: rx.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                      Expanded(
                        child: Text(
                          sender,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: mail.isUnread
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: mail.isUnread
                                ? rx.textPrimary
                                : rx.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        mail.dateLabel,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: rx.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    mail.subject,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight:
                          mail.isUnread ? FontWeight.w600 : FontWeight.w400,
                      color: mail.isUnread ? rx.textPrimary : rx.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, size: 18, color: rx.textMuted),
          ],
        ),
      ),
    );
  }
}

String _senderDisplayName(String raw) {
  final idx = raw.indexOf('<');
  if (idx > 0) {
    final name = raw.substring(0, idx).replaceAll('"', '').trim();
    if (name.isNotEmpty) return name;
  }
  return raw;
}

class _SenderAvatar extends StatelessWidget {
  final String sender;
  final double size;

  const _SenderAvatar({required this.sender, required this.size});

  static const _palette = [
    Color(0xFF3E82F7),
    Color(0xFF1DB974),
    Color(0xFFE58E26),
    Color(0xFF8B6AF8),
    Color(0xFF00A8B5),
    Color(0xFFE05263),
  ];

  @override
  Widget build(BuildContext context) {
    final name = _senderDisplayName(sender);
    final letter = name.isNotEmpty ? name[0].toUpperCase() : '?';
    final color = _palette[name.hashCode.abs() % _palette.length];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(
        letter,
        style: TextStyle(
          fontSize: size * 0.42,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? trailing;
  final String? actionLabel;
  final VoidCallback? onActionTap;

  const _SectionHeader({
    required this.icon,
    required this.title,
    this.trailing,
    this.actionLabel,
    this.onActionTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          Icon(icon, size: 16, color: rx.accent),
          const SizedBox(width: 8),
          Text(
            title,
            style: TextStyle(
              fontFamily: AppTheme.headerFont,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: rx.textPrimary,
              letterSpacing: -0.2,
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            Text(
              '• $trailing',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: rx.textMuted,
              ),
            ),
          ],
          const Spacer(),
          if (actionLabel != null && onActionTap != null)
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: onActionTap,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: rx.accentSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      actionLabel!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: rx.accent,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 15,
                      color: rx.accent,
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

class _GoogleConnectCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onTap;

  const _GoogleConnectCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return OneUiCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: rx.accentSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, size: 20, color: rx.accent),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: rx.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: rx.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ElevatedButton(
            onPressed: onTap,
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              minimumSize: const Size(0, 38),
            ),
            child: Text(actionLabel, style: const TextStyle(fontSize: 12.5)),
          ),
        ],
      ),
    );
  }
}

class _LoadingBox extends StatelessWidget {
  const _LoadingBox();

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return OneUiCard(
      padding: const EdgeInsets.all(18),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: rx.accent,
            ),
          ),
          const SizedBox(width: 10),
          Text(
            'Syncing...',
            style: TextStyle(fontSize: 13, color: rx.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _InfoBox extends StatelessWidget {
  final String text;
  final IconData icon;

  const _InfoBox(this.text, {this.icon = Icons.info_outline_rounded});

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return OneUiCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      child: Row(
        children: [
          Icon(icon, size: 20, color: rx.textMuted),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, color: rx.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _LiquidGlassHermesButton extends StatefulWidget {
  final bool isDark;
  final VoidCallback onTap;

  const _LiquidGlassHermesButton({
    required this.isDark,
    required this.onTap,
  });

  @override
  State<_LiquidGlassHermesButton> createState() =>
      _LiquidGlassHermesButtonState();
}

class _LiquidGlassHermesButtonState extends State<_LiquidGlassHermesButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isDark = widget.isDark;

    return AnimatedScale(
      scale: _pressed ? 0.94 : 1.0,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOutCubic,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: rx.accent.withValues(alpha: isDark ? 0.30 : 0.18),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: CustomPaint(
              foregroundPainter: _LiquidGlassRimPainter(
                isDark: isDark,
                accent: rx.accent,
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  splashColor: Colors.white.withValues(alpha: 0.25),
                  highlightColor: Colors.white.withValues(alpha: 0.12),
                  onHighlightChanged: (v) => setState(() => _pressed = v),
                  onTap: widget.onTap,
                  child: Ink(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: isDark
                            ? [
                                Colors.white.withValues(alpha: 0.22),
                                rx.accent.withValues(alpha: 0.26),
                                Colors.white.withValues(alpha: 0.07),
                              ]
                            : [
                                Colors.white.withValues(alpha: 0.88),
                                rx.accent.withValues(alpha: 0.14),
                                Colors.white.withValues(alpha: 0.56),
                              ],
                        stops: const [0.0, 0.52, 1.0],
                      ),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // Subtle top liquid specular sheen
                        Positioned(
                          top: 1.2,
                          left: 14,
                          right: 14,
                          height: 1.2,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              gradient: LinearGradient(
                                colors: [
                                  Colors.white.withValues(alpha: 0.0),
                                  Colors.white.withValues(
                                      alpha: isDark ? 0.55 : 0.95),
                                  Colors.white.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 7.5,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Image.asset(
                                isDark
                                    ? 'assets/images/hermes_logo_white.png'
                                    : 'assets/images/hermes_logo_black.png',
                                width: 15.5,
                                height: 15.5,
                                filterQuality: FilterQuality.medium,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Hermes',
                                style: TextStyle(
                                  fontFamily: AppTheme.headerFont,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.1,
                                  color: isDark ? Colors.white : rx.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LiquidGlassRimPainter extends CustomPainter {
  final bool isDark;
  final Color accent;

  _LiquidGlassRimPainter({required this.isDark, required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.6),
      Radius.circular(size.height / 2),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? [
                Colors.white.withValues(alpha: 0.62),
                Colors.white.withValues(alpha: 0.14),
                accent.withValues(alpha: 0.48),
              ]
            : [
                Colors.white.withValues(alpha: 0.96),
                accent.withValues(alpha: 0.28),
                Colors.white.withValues(alpha: 0.72),
              ],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassRimPainter oldDelegate) =>
      oldDelegate.isDark != isDark || oldDelegate.accent != accent;
}
