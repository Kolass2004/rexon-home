import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/authenticator/providers/totp_provider.dart';
import 'package:rexon_home/src/features/authenticator/screens/totp_home_screen.dart';
import 'package:rexon_home/src/features/blogs/models/blog_models.dart';
import 'package:rexon_home/src/features/blogs/providers/blogs_provider.dart';
import 'package:rexon_home/src/features/blogs/screens/blog_reader_screen.dart';
import 'package:rexon_home/src/features/email/models/email_models.dart';
import 'package:rexon_home/src/features/email/screens/email_detail_screen.dart';
import 'package:rexon_home/src/features/email/screens/email_inbox_screen.dart';
import 'package:rexon_home/src/features/email/services/sender_photo_service.dart';
import 'package:rexon_home/src/features/email/widgets/email_sender_avatar.dart';
import 'package:rexon_home/src/features/hermes/screens/hermes_chat_screen.dart';
import 'package:rexon_home/src/features/home/models/home_models.dart';
import 'package:rexon_home/src/features/home/providers/calendar_provider.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';
import 'package:rexon_home/src/features/home/providers/home_provider.dart';
import 'package:rexon_home/src/features/home/screens/calendar_screen.dart';
import 'package:rexon_home/src/features/home/screens/weather_forecast_screen.dart';
import 'package:rexon_home/src/features/home/widgets/calendar_event_widgets.dart';
import 'package:rexon_home/src/features/status/providers/status_provider.dart';

class HomeScreen extends ConsumerStatefulWidget {
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenBlogs;
  final VoidCallback? onOpenStatus;

  const HomeScreen({
    super.key,
    required this.onOpenSettings,
    this.onOpenBlogs,
    this.onOpenStatus,
  });

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  String _lastPrefetchSig = '';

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
    ctrl.dispose();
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
          onOpenSettings: widget.onOpenSettings,
        ),
      ),
    );
  }

  void _openEmail(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const EmailInboxScreen()),
    );
  }

  void _openMailDetail(BuildContext context, GmailMessageItem mail) {
    final msg = EmailMessage(
      id: mail.id,
      threadId:
          (mail.threadId != null && mail.threadId!.isNotEmpty) ? mail.threadId! : mail.id,
      subject: mail.subject,
      from: mail.from,
      snippet: mail.snippet,
      labelIds: [if (mail.isUnread) 'UNREAD', 'INBOX'],
    );
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => EmailDetailScreen(initialMessage: msg)),
    );
  }

  ({String label, Color color}) _eventBadgeStyle(
      BuildContext context, CalendarEventItem ev, DateTime now) =>
      eventBadgeStyle(context, ev, now);

  @override
  Widget build(BuildContext context) {
    final home = ref.watch(homeProvider);
    final googleAuth = ref.watch(googleAuthProvider);
    final totpCount =
        ref.watch(totpProvider.select((s) => s.encryptedCount));
    final statusSummary = ref.watch(
      statusProvider.select((s) => (
            available: s.data?.availableCount,
            total: s.data?.serviceCount,
            cpu: s.data?.system?.cpuPercent,
            ram: s.data?.system?.ram?.percent,
            hasError: s.error != null,
          )),
    );
    final latestPost = ref.watch(
      blogsProvider.select((b) => b.posts.firstOrNull),
    );
    final nextPost = ref.watch(
      blogsProvider.select((b) => b.posts.length > 1 ? b.posts[1] : null),
    );
    final rx = context.rx;
    final isDark = context.isDark;
    final now = DateTime.now();

    if (home.mails.isNotEmpty) {
      final sig =
          '${googleAuth.hasContactsScope}::${home.mails.map((m) => m.id).join(",")}';
      if (sig != _lastPrefetchSig) {
        _lastPrefetchSig = sig;
        final emails = home.mails
            .map((m) => parseSenderEmail(m.from))
            .where((e) => e.contains('@'))
            .toList();
        if (emails.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              unawaited(SenderPhotoService.instance.prefetchFromRef(ref, emails));
            }
          });
        }
      }
    }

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
                          // Hermes AI capsule button
                          Material(
                            color: rx.accent,
                            borderRadius: BorderRadius.circular(999),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const HermesChatScreen(),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 7),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Image.asset(
                                      'assets/images/hermes_logo_white.png',
                                      width: 15,
                                      height: 15,
                                      filterQuality: FilterQuality.medium,
                                    ),
                                    const SizedBox(width: 6),
                                    const Text(
                                      'Hermes',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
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

                    const SizedBox(height: 14),

                    _BriefBentoGrid(
                      isSignedIn: hasGoogle,
                      events: home.events,
                      ongoingCount: ongoingCount,
                      upcomingCount: upcomingCount,
                      mails: home.mails,
                      unreadCount: unreadCount,
                      serverAvailable: statusSummary.available,
                      serverTotal: statusSummary.total,
                      serverCpuPercent: statusSummary.cpu,
                      serverRamPercent: statusSummary.ram,
                      serverHasError: statusSummary.hasError,
                      latestPost: latestPost,
                      onTapSchedule: () => _openCalendar(context),
                      onTapInbox: () => _openEmail(context),
                      onTapServer: widget.onOpenStatus,
                      onTapLatestPost: latestPost != null
                          ? () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => BlogReaderScreen(
                                    post: latestPost,
                                    nextPost: nextPost,
                                  ),
                                ),
                              )
                          : widget.onOpenBlogs,
                    ),

                    const SizedBox(height: 12),

                    _AuthenticatorVaultCard(
                      accountCount: totpCount,
                      onTap: () => TotpHomeScreen.authenticateAndOpen(context),
                    ),

                    const SizedBox(height: 22),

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

                    const SizedBox(height: 22),

                    _SectionHeader(
                      icon: Icons.mail_outline_rounded,
                      title: "Today's inbox",
                      trailing: hasGoogle
                          ? '$unreadCount unread of ${home.mails.length}'
                          : null,
                      actionLabel: 'View email',
                      onActionTap: () => _openEmail(context),
                    ),
                    const SizedBox(height: 10),
                    _buildMailsCard(context, ref, home, googleAuth),

                    const SizedBox(height: 12),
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
            ? widget.onOpenSettings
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
            ? widget.onOpenSettings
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
              onTap: () => _openMailDetail(context, home.mails[i]),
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

class _BriefBentoGrid extends StatelessWidget {
  final bool isSignedIn;
  final List<CalendarEventItem> events;
  final int ongoingCount;
  final int upcomingCount;
  final List<GmailMessageItem> mails;
  final int unreadCount;
  final int? serverAvailable;
  final int? serverTotal;
  final double? serverCpuPercent;
  final double? serverRamPercent;
  final bool serverHasError;
  final BlogPostItem? latestPost;
  final VoidCallback? onTapSchedule;
  final VoidCallback? onTapInbox;
  final VoidCallback? onTapServer;
  final VoidCallback? onTapLatestPost;

  const _BriefBentoGrid({
    required this.isSignedIn,
    required this.events,
    required this.ongoingCount,
    required this.upcomingCount,
    required this.mails,
    required this.unreadCount,
    this.serverAvailable,
    this.serverTotal,
    this.serverCpuPercent,
    this.serverRamPercent,
    this.serverHasError = false,
    this.latestPost,
    this.onTapSchedule,
    this.onTapInbox,
    this.onTapServer,
    this.onTapLatestPost,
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
      eventStatus = '$ongoingCount live';
      eventColor = rx.success;
    } else if (upcomingCount > 0) {
      eventStatus = '$upcomingCount next';
      eventColor = rx.warning;
    } else {
      eventStatus = events.isNotEmpty ? 'Done' : 'Clear';
      eventColor = events.isNotEmpty ? rx.accent : rx.textSecondary;
    }
    final eventDetail = !isSignedIn
        ? 'Connect Google'
        : (events.isNotEmpty ? events.first.title : 'Nothing scheduled');

    final String mailStatus;
    final Color mailColor;
    if (!isSignedIn) {
      mailStatus = 'Not linked';
      mailColor = rx.textSecondary;
    } else if (unreadCount > 0) {
      mailStatus = '$unreadCount new';
      mailColor = rx.accent;
    } else {
      mailStatus = mails.isNotEmpty ? 'Caught up' : 'Empty';
      mailColor = mails.isNotEmpty ? rx.success : rx.textSecondary;
    }
    final mailDetail = !isSignedIn
        ? 'Connect Google'
        : (mails.isNotEmpty
            ? 'From ${_senderDisplayName(mails.first.from)}'
            : 'Inbox is clear');

    final totalSvcs = serverTotal ?? 0;
    final availSvcs = serverAvailable ?? 0;
    final serverUp = !serverHasError && totalSvcs > 0 && availSvcs == totalSvcs;
    final Color serverColor = serverHasError
        ? rx.danger
        : (totalSvcs == 0
            ? rx.textMuted
            : (serverUp ? rx.success : rx.warning));
    final String serverValue = serverHasError
        ? 'Offline'
        : (totalSvcs > 0 ? '$availSvcs/$totalSvcs' : '--');
    final String serverBadge = serverHasError
        ? 'Down'
        : (totalSvcs == 0
            ? 'Checking'
            : (serverUp ? 'Online' : 'Degraded'));
    final String serverDetail = serverHasError
        ? 'Tap for diagnostics'
        : (serverCpuPercent != null
            ? 'CPU ${serverCpuPercent!.round()}% · RAM ${(serverRamPercent ?? 0).round()}%'
            : 'Live telemetry');

    final post = latestPost;
    final rawTime =
        post?.readTime.replaceAll(RegExp(r'\s*read', caseSensitive: false), '').trim().toLowerCase() ??
            '';
    final postTime = rawTime.isNotEmpty ? rawTime : 'New';
    final postLabel = post != null
        ? formatBlogBadgeLabel(post.tags.firstOrNull ?? post.category)
        : 'Blogs';

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _BentoTile(
                icon: Icons.calendar_month_rounded,
                iconTint: rx.accent,
                label: 'Schedule',
                value: isSignedIn ? '${events.length}' : '--',
                status: eventStatus,
                statusColor: eventColor,
                detail: eventDetail,
                onTap: onTapSchedule,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _BentoTile(
                icon: Icons.mark_email_read_rounded,
                iconTint: rx.info,
                label: 'Inbox today',
                value: isSignedIn ? '${mails.length}' : '--',
                status: mailStatus,
                statusColor: mailColor,
                detail: mailDetail,
                onTap: onTapInbox,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _BentoTile(
                icon: Icons.monitor_heart_rounded,
                iconTint: serverColor,
                label: 'Server care',
                value: serverValue,
                status: serverBadge,
                statusColor: serverColor,
                detail: serverDetail,
                onTap: onTapServer,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _BentoTile(
                icon: Icons.auto_stories_rounded,
                iconTint: rx.accent,
                label: 'Latest read',
                value: postLabel,
                compactValue: true,
                status: postTime,
                statusColor: rx.accent,
                detail: post?.title ?? 'Explore RexonSpace notes',
                onTap: onTapLatestPost,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _BentoTile extends StatelessWidget {
  final IconData icon;
  final Color iconTint;
  final String label;
  final String value;
  final bool compactValue;
  final String status;
  final Color statusColor;
  final String detail;
  final VoidCallback? onTap;

  const _BentoTile({
    required this.icon,
    required this.iconTint,
    required this.label,
    required this.value,
    this.compactValue = false,
    required this.status,
    required this.statusColor,
    required this.detail,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isDark = context.isDark;
    return OneUiCard(
      radius: 24,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
      border: BorderSide(
        color: isDark ? rx.border : rx.border.withValues(alpha: 0.7),
        width: 0.7,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: iconTint.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, size: 16, color: iconTint),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: rx.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(
                Icons.north_east_rounded,
                size: 14,
                color: rx.textMuted.withValues(alpha: 0.75),
              ),
            ],
          ),
          const SizedBox(height: 11),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  value,
                  style: TextStyle(
                    fontFamily: AppTheme.headerFont,
                    fontSize: compactValue ? 15 : 24,
                    height: 1.05,
                    fontWeight: FontWeight.w700,
                    color: rx.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: rx.textMuted,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _AuthenticatorVaultCard extends StatelessWidget {
  final int accountCount;
  final VoidCallback onTap;

  const _AuthenticatorVaultCard({
    required this.accountCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isDark = context.isDark;
    return OneUiCard(
      radius: 26,
      onTap: onTap,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          rx.accentSoft.withValues(alpha: isDark ? 0.42 : 0.72),
          rx.surface,
        ],
      ),
      border: BorderSide(
        color: rx.accent.withValues(alpha: isDark ? 0.25 : 0.16),
        width: 0.8,
      ),
      padding: const EdgeInsets.fromLTRB(16, 15, 14, 15),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: rx.surface.withValues(alpha: isDark ? 0.7 : 0.9),
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(
              Icons.verified_user_rounded,
              size: 22,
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
                  accountCount > 0
                      ? '$accountCount encrypted 2FA vault ${accountCount == 1 ? 'key' : 'keys'}'
                      : 'Biometric 2FA TOTP vault',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: rx.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              color: rx.accent,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.fingerprint_rounded,
                  size: 15,
                  color: rx.onAccent,
                ),
                const SizedBox(width: 5),
                Text(
                  'Unlock',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: rx.onAccent,
                  ),
                ),
              ],
            ),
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
    final hasStartTime = !event.isAllDay && event.start != null;
    final startLabel =
        hasStartTime ? DateFormat('HH:mm').format(event.start!) : null;
    final endLabel = !event.isAllDay && event.end != null
        ? DateFormat('HH:mm').format(event.end!)
        : null;
    final subtitleText = (event.location != null &&
            event.location!.trim().isNotEmpty)
        ? event.location!.trim()
        : (event.calendarName != null && event.calendarName!.trim().isNotEmpty
            ? event.calendarName!.trim()
            : null);

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 4,
              height: 34,
              decoration: BoxDecoration(
                color: badge.color,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(width: 11),
            if (hasStartTime)
              Container(
                width: 52,
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: ongoing
                      ? badge.color.withValues(alpha: 0.14)
                      : rx.card,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Column(
                  children: [
                    Text(
                      startLabel!,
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
              )
            else
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: badge.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  Icons.event_available_rounded,
                  size: 19,
                  color: badge.color,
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
                  if (subtitleText != null) ...[
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Icon(
                          event.location != null &&
                                  event.location!.trim().isNotEmpty
                              ? Icons.place_outlined
                              : Icons.calendar_today_rounded,
                          size: 12,
                          color: rx.textMuted,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            subtitleText,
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
    final snippet = mail.snippet.trim();

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            EmailSenderAvatar(fromRaw: mail.from, size: 44),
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
                            fontSize: 13.5,
                            fontWeight: mail.isUnread
                                ? FontWeight.w700
                                : FontWeight.w600,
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
                          fontWeight: mail.isUnread
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: mail.isUnread ? rx.accent : rx.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2.5),
                  Text(
                    mail.subject,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight:
                          mail.isUnread ? FontWeight.w600 : FontWeight.w500,
                      color: mail.isUnread ? rx.textPrimary : rx.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (snippet.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      snippet,
                      style: TextStyle(
                        fontSize: 12,
                        color: rx.textMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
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
