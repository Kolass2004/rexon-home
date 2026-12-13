import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/services/image_cache_service.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/core/widgets/markdown_blocks_view.dart';
import 'package:rexon_home/src/features/blogs/models/blog_models.dart';
import 'package:rexon_home/src/features/cloud/models/cloud_models.dart';
import 'package:rexon_home/src/features/hermes/models/hermes_models.dart';
import 'package:rexon_home/src/features/home/models/home_models.dart';
import 'package:rexon_home/src/features/status/models/status_models.dart';

void main() {
  test('ApiStatusPayload parses live status JSON shape', () {
    final payload = ApiStatusPayload.fromJson({
      'status': 'available',
      'service_count': 2,
      'services': {
        'cloudflare': {
          'status': 'available',
          'description': 'Cloudflare Tunnel',
          'service': 'cloudflared.service',
          'running': true,
        },
        'homeserver.rexonspace.in': {
          'status': 'available',
          'description': 'SSH home server',
          'origin': {'address': '127.0.0.1:22', 'available': true},
          'public': {'url': 'https://homeserver.rexonspace.in/', 'monitored': false},
        },
      },
      'system': {
        'uptime': '1d 2h',
        'cpu_usage': '12.5%',
        'ram': {'used': '1.0G', 'total': '4.0G', 'used_bytes': 100, 'total_bytes': 400},
        'disk': {'used': '50G', 'total': '100G', 'used_percent': 50.0},
      },
    });

    expect(payload.availableCount, 2);
    expect(payload.globalLabel, 'All Systems Operational');
    expect(payload.services.last.isSshService, isTrue);
    expect(payload.system?.cpuPercent, 12.5);
    expect(payload.system?.ram?.percent, 25.0);
  });

  test('CloudFileItem resolves short URLs', () {
    final item = CloudFileItem.fromJson({
      'id': '1',
      'slug': 'demo',
      'filename': 'report.pdf',
      'mimeType': 'application/pdf',
      'size': 2048,
      'isPublic': true,
      'downloads': 3,
      'createdAt': '2026-12-09T00:00:00Z',
      'updatedAt': '2026-12-09T00:00:00Z',
    });

    expect(item.resolvedUrl('https://cloud.rexonspace.in'),
        'https://cloud.rexonspace.in/demo');
    expect(item.resolvedDownloadUrl('https://cloud.rexonspace.in'),
        'https://cloud.rexonspace.in/demo?download=1');
    expect(Formatters.formatBytes(item.size), '2.0 KB');
  });

  test('CalendarEventItem filters strictly to today and computes lifecycle', () {
    final now = DateTime(2026, 12, 9, 13, 45);
    final endedToday = CalendarEventItem(
      id: '1',
      title: 'Study Block',
      start: DateTime(2026, 12, 9, 9, 0),
      end: DateTime(2026, 12, 9, 13, 0),
    );
    final ongoingToday = CalendarEventItem(
      id: '2',
      title: 'Ongoing Sync',
      start: DateTime(2026, 12, 9, 13, 0),
      end: DateTime(2026, 12, 9, 14, 0),
    );
    final upcomingToday = CalendarEventItem(
      id: '3',
      title: 'Work Shift',
      start: DateTime(2026, 12, 9, 14, 0),
      end: DateTime(2026, 12, 9, 22, 0),
    );
    final tomorrowTimed = CalendarEventItem(
      id: '4',
      title: 'Tomorrow Shift',
      start: DateTime(2026, 12, 10, 9, 0),
      end: DateTime(2026, 12, 10, 13, 0),
    );
    final tomorrowAllDay = CalendarEventItem(
      id: '5',
      title: 'Tomorrow Holiday',
      start: DateTime(2026, 12, 10),
      end: DateTime(2026, 12, 11),
      isAllDay: true,
    );

    expect(endedToday.occursOnDate(now), isTrue);
    expect(endedToday.lifecycleAt(now), EventLifecycle.ended);
    expect(ongoingToday.occursOnDate(now), isTrue);
    expect(ongoingToday.lifecycleAt(now), EventLifecycle.ongoing);
    expect(upcomingToday.occursOnDate(now), isTrue);
    expect(upcomingToday.lifecycleAt(now), EventLifecycle.upcoming);
    expect(tomorrowTimed.occursOnDate(now), isFalse);
    expect(tomorrowAllDay.occursOnDate(now), isFalse);

    final encodedEvent = CalendarEventItem.fromJson(ongoingToday.toJson());
    expect(encodedEvent.id, ongoingToday.id);
    expect(encodedEvent.title, ongoingToday.title);
    expect(encodedEvent.start, ongoingToday.start);

    const mail = GmailMessageItem(
      id: 'm1',
      threadId: 't1',
      subject: 'Hello',
      from: 'GitHub',
      snippet: 'Test snippet',
      dateLabel: '14:00',
      isUnread: true,
    );
    final decodedMail = GmailMessageItem.fromJson(mail.toJson());
    expect(decodedMail.id, 'm1');
    expect(decodedMail.threadId, 't1');
    expect(decodedMail.isUnread, isTrue);
  });

  test('BlogPostItem parses API payload and resolves webUrl', () {
    final post = BlogPostItem.fromJson({
      'id': 'b1',
      'title': 'CCNA Day 68: RESTCONF & NETCONF Intro',
      'slug': 'ccna-day-68-restconf-netconf-intro',
      'category': 'ccna study guide',
      'tags': ['CCNA', 'RESTCONF'],
      'author': {'name': 'Luna', 'role': 'Author'},
      'publishedAt': '2026-12-07T10:00:00+05:30',
      'readTime': '4 min read',
      'excerpt': 'Intro excerpt',
      'content': '# Hello',
    });

    expect(post.category, 'CCNA STUDY GUIDE');
    expect(post.authorName, 'Luna');
    expect(post.readTime, '4 MIN READ');
    expect(post.webUrl,
        'https://www.rexonspace.in/blogs/ccna-day-68-restconf-netconf-intro');

    final rt = BlogPostItem.fromJson(post.toJson());
    expect(rt.slug, post.slug);
    expect(rt.tags, ['CCNA', 'RESTCONF']);

    final k1 = ImageCacheService.cacheKeyForUrl('https://example.com/a.jpg');
    final k2 = ImageCacheService.cacheKeyForUrl('https://example.com/a.jpg');
    final k3 = ImageCacheService.cacheKeyForUrl('https://example.com/b.jpg');
    expect(k1, k2);
    expect(k1.length, 16);
    expect(k1, isNot(k3));
  });

  test('HermesSession and HermesMessage JSON round-trip preserves attachments',
      () {
    final now = DateTime(2026, 12, 9, 20, 15);
    final session = HermesSession(
      id: 's1',
      title: 'Server Check',
      model: 'hermes-agent',
      createdAt: now,
      updatedAt: now,
      messages: [
        HermesMessage(
          id: 'm1',
          role: 'user',
          text: 'Inspect audio & config',
          timestamp: now,
          attachments: const [
            HermesAttachment(
              id: 'a1',
              kind: HermesAttachmentKind.audio,
              name: 'voice.m4a',
              path: '/tmp/voice.m4a',
              size: 4096,
              mimeType: 'audio/mp4',
              durationMs: 65000,
            ),
            HermesAttachment(
              id: 'a2',
              kind: HermesAttachmentKind.image,
              name: 'screen.png',
              path: '/tmp/screen.png',
              size: 12000,
              mimeType: 'image/png',
            ),
            HermesAttachment(
              id: 'a3',
              kind: HermesAttachmentKind.file,
              name: 'notes.txt',
              path: '/tmp/notes.txt',
              size: 512,
              mimeType: 'text/plain',
            ),
          ],
        ),
      ],
    );

    final rt = HermesSession.fromJson(session.toJson());
    expect(rt.id, 's1');
    expect(rt.title, 'Server Check');
    expect(rt.model, 'hermes-agent');
    expect(rt.source, 'chat');
    expect(rt.isCron, isFalse);
    expect(rt.messages.length, 1);
    expect(rt.messages.first.attachments.length, 3);
    expect(rt.messages.first.attachments[0].kind, HermesAttachmentKind.audio);
    expect(rt.messages.first.attachments[0].formattedDuration, '1:05');
    expect(rt.messages.first.attachments[1].kind, HermesAttachmentKind.image);
    expect(rt.messages.first.attachments[2].kind, HermesAttachmentKind.file);

    final cronSession = HermesSession(
      id: 'cron_1',
      title: 'System status 20:00',
      model: 'gpt-6-luna',
      source: 'cron',
      createdAt: now,
      updatedAt: now,
    );
    final rtCron = HermesSession.fromJson(cronSession.toJson());
    expect(rtCron.source, 'cron');
    expect(rtCron.isCron, isTrue);
  });

  test('WeatherInfo hourly forecast serializes and filters today vs tomorrow',
      () {
    final today = DateTime(2026, 12, 10);
    final tomorrow = DateTime(2026, 12, 11);
    final info = WeatherInfo(
      city: 'Silukuvarpatty',
      temperature: 29.4,
      humidity: 60,
      windSpeed: 12.0,
      uvIndex: 5.2,
      weatherCode: 2,
      isDay: true,
      hourly: [
        HourlyForecastItem(
          time: DateTime(2026, 12, 10, 22, 0),
          temperature: 25.0,
          humidity: 72,
          windSpeed: 8.5,
          precipitationProbability: 15,
          uvIndex: 0.0,
          weatherCode: 0,
          isDay: false,
        ),
        HourlyForecastItem(
          time: DateTime(2026, 12, 11, 9, 0),
          temperature: 28.0,
          humidity: 58,
          windSpeed: 14.0,
          precipitationProbability: 40,
          uvIndex: 4.5,
          weatherCode: 61,
          isDay: true,
        ),
      ],
    );

    final decoded = WeatherInfo.fromJson(info.toJson());
    expect(decoded.hourly.length, 2);
    expect(decoded.hourly[0].isOnDate(today), isTrue);
    expect(decoded.hourly[0].isOnDate(tomorrow), isFalse);
    expect(decoded.hourly[0].condition, 'Clear night');
    expect(decoded.hourly[1].isOnDate(tomorrow), isTrue);
    expect(decoded.hourly[1].condition, 'Rain');
    expect(decoded.hourly[1].precipitationProbability, 40);
  });

  test('AppTheme configures FadeForwardsPageTransitionsBuilder on Android', () {
    expect(
      AppTheme.lightTheme.pageTransitionsTheme.builders[TargetPlatform.android],
      isA<FadeForwardsPageTransitionsBuilder>(),
    );
    expect(
      AppTheme.darkTheme.pageTransitionsTheme.builders[TargetPlatform.android],
      isA<FadeForwardsPageTransitionsBuilder>(),
    );
  });

  testWidgets('MarkdownBlocksView activates markdown, wiki, and bare URL links',
      (tester) async {
    final tapped = <String>[];
    const sample = '''
Read [Part 1](/blogs/ccna-day-1) or [[ccna-day-2|Day 2]] or [[ccna-day-3]].
See <https://www.rfc-editor.org/rfc/rfc950.html> and (check https://en.wikipedia.org/wiki/Subnet_(disambiguation)).

| Ref | Link |
| --- | --- |
| Docs | www.rexonspace.in/blogs/ccna-day-4 |
''';

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: MarkdownBlocksView(
              content: sample,
              onLinkTap: tapped.add,
            ),
          ),
        ),
      ),
    );

    final richTexts = tester.widgetList<RichText>(find.byType(RichText));
    for (final rt in richTexts) {
      rt.text.visitChildren((span) {
        if (span is TextSpan && span.recognizer is TapGestureRecognizer) {
          (span.recognizer! as TapGestureRecognizer).onTap?.call();
        }
        return true;
      });
    }

    expect(tapped, [
      '/blogs/ccna-day-1',
      'blogs://ccna-day-2',
      'blogs://ccna-day-3',
      'https://www.rfc-editor.org/rfc/rfc950.html',
      'https://en.wikipedia.org/wiki/Subnet_(disambiguation)',
      'https://www.rexonspace.in/blogs/ccna-day-4',
    ]);
  });
}
