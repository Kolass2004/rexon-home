import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/main.dart';
import 'package:rexon_home/src/core/services/firebase_sync_service.dart';
import 'package:rexon_home/src/core/services/image_cache_service.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/core/widgets/markdown_blocks_view.dart';
import 'package:rexon_home/src/features/authenticator/models/totp_models.dart';
import 'package:rexon_home/src/features/authenticator/services/totp_crypto_service.dart';
import 'package:rexon_home/src/features/authenticator/services/totp_engine.dart';
import 'package:rexon_home/src/features/authenticator/widgets/service_logo_avatar.dart';
import 'package:rexon_home/src/features/blogs/models/blog_models.dart';
import 'package:rexon_home/src/features/cloud/models/cloud_models.dart';
import 'package:rexon_home/src/features/drive/models/drive_models.dart';
import 'package:rexon_home/src/features/email/models/email_models.dart';
import 'package:rexon_home/src/features/email/widgets/html_email_view.dart';
import 'package:rexon_home/src/features/hermes/models/hermes_models.dart';
import 'package:rexon_home/src/features/home/models/home_models.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';
import 'package:rexon_home/src/features/music/providers/music_provider.dart';
import 'package:rexon_home/src/features/music/screens/music_settings_equalizer_screen.dart';
import 'package:rexon_home/src/features/music/screens/now_playing_screen.dart';
import 'package:rexon_home/src/features/music/services/addon_client.dart';
import 'package:rexon_home/src/features/music/services/innertube_client.dart';
import 'package:rexon_home/src/features/music/services/jiosaavn_service.dart';
import 'package:rexon_home/src/features/music/services/lyrics_service.dart';
import 'package:rexon_home/src/features/music/services/stream_resolver.dart';
import 'package:rexon_home/src/features/music/services/track_matcher.dart';
import 'package:rexon_home/src/features/music/services/yt_music_auth_service.dart';
import 'package:rexon_home/src/features/music/widgets/bitchord_controls.dart';
import 'package:rexon_home/src/features/music/widgets/bitchord_player_widgets.dart';
import 'package:rexon_home/src/features/music/widgets/marquee_text.dart';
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

  test('TotpEngine matches RFC 6238 test vectors and parses otpauth URIs', () {
    // RFC 6238 secret "12345678901234567890" -> Base32 GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ
    const rfcSecret = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';
    final now = DateTime.fromMillisecondsSinceEpoch(59 * 1000, isUtc: true);
    final accSha1 = TotpAccount(
      id: 't1',
      issuer: 'RFC',
      accountName: 'test@example.com',
      secret: rfcSecret,
      algorithm: TotpAlgorithm.sha1,
      digits: 8,
      period: 30,
      createdAt: now,
      updatedAt: now,
    );
    expect(TotpEngine.generateCode(accSha1, at: now), '94287082');
    expect(TotpEngine.formatCode('94287082'), '9428 7082');
    expect(TotpEngine.formatCode('123456'), '123 456');

    final parsed = TotpAccount.tryParseOtpAuthUri(
      'otpauth://totp/GitHub:kolassrexon?secret=JBSWY3DPEHPK3PXP&issuer=GitHub&algorithm=SHA256&digits=6&period=30',
    );
    expect(parsed, isNotNull);
    expect(parsed!.issuer, 'GitHub');
    expect(parsed.accountName, 'kolassrexon');
    expect(parsed.secret, 'JBSWY3DPEHPK3PXP');
    expect(parsed.algorithm, TotpAlgorithm.sha256);
    expect(TotpEngine.isValidBase32(parsed.secret), isTrue);
    expect(TotpEngine.isValidBase32('12345678'), isFalse);
  });

  test('TotpCryptoService AES-256-GCM and PBKDF2 key wrap round-trip', () async {
    final dek = TotpCryptoService.generateVaultKeyBase64();
    final now = DateTime.now().toUtc();
    final acc = TotpAccount(
      id: 'acc_1',
      issuer: 'Cloudflare',
      accountName: 'admin@rexonspace.in',
      secret: 'JBSWY3DPEHPK3PXP',
      createdAt: now,
      updatedAt: now,
    );

    final encrypted = await TotpCryptoService.encryptAccount(
      account: acc,
      vaultKeyBase64: dek,
    );
    expect(encrypted.ct.contains('JBSWY3DPEHPK3PXP'), isFalse);
    expect(encrypted.ct.contains('Cloudflare'), isFalse);

    final decrypted = await TotpCryptoService.decryptAccount(
      encrypted: encrypted,
      vaultKeyBase64: dek,
    );
    expect(decrypted.issuer, 'Cloudflare');
    expect(decrypted.secret, 'JBSWY3DPEHPK3PXP');

    final wrapped = await TotpCryptoService.wrapVaultKey(
      vaultKeyBase64: dek,
      passphrase: 'strong-passphrase-42',
    );
    final unwrapped = await TotpCryptoService.unwrapVaultKey(
      wrapped: wrapped,
      passphrase: 'strong-passphrase-42',
    );
    expect(unwrapped, dek);

    await expectLater(
      TotpCryptoService.unwrapVaultKey(
        wrapped: wrapped,
        passphrase: 'wrong-passphrase',
      ),
      throwsException,
    );
  });

  test('TotpAccount.tryParseMigrationUri decodes Google Authenticator exports',
      () {
    // Build valid MigrationPayload protobuf:
    // Param 1: secret="Hello!" (Base32 JBSWY3DPEHPK3PXP -> Hello!\xde\xad\xbe\xef? Actually raw bytes of JBSWY3DPEHPK3PXP),
    // name="GitHub:kolassrexon", issuer="GitHub", alg=SHA256(2), digits=SIX(1), type=TOTP(2)
    List<int> lenField(int fieldNum, List<int> bytes) => [
          (fieldNum << 3) | 2,
          bytes.length,
          ...bytes,
        ];
    List<int> varField(int fieldNum, int val) => [
          (fieldNum << 3) | 0,
          val,
        ];

    final secret1 = TotpEngine.decodeBase32('JBSWY3DPEHPK3PXP');
    final otp1 = <int>[
      ...lenField(1, secret1),
      ...lenField(2, utf8.encode('GitHub:kolassrexon')),
      ...lenField(3, utf8.encode('GitHub')),
      ...varField(4, 2), // SHA256
      ...varField(5, 1), // SIX
      ...varField(6, 2), // TOTP
    ];
    final otp2Hotp = <int>[
      ...lenField(1, secret1),
      ...lenField(2, utf8.encode('Legacy:hotp')),
      ...varField(6, 1), // HOTP -> skipped
    ];
    final payload = <int>[
      ...lenField(1, otp1),
      ...lenField(1, otp2Hotp),
      ...varField(2, 1), // version
      ...varField(3, 2), // batch_size = 2
      ...varField(4, 0), // batch_index = 0
    ];

    final uri =
        'otpauth-migration://offline?data=${Uri.encodeComponent(base64Encode(payload))}';
    final res = TotpAccount.tryParseMigrationUri(uri);
    expect(res, isNotNull);
    expect(res!.batchSize, 2);
    expect(res.batchIndex, 0);
    expect(res.skippedHotpCount, 1);
    expect(res.accounts.length, 1);
    expect(res.accounts.first.issuer, 'GitHub');
    expect(res.accounts.first.accountName, 'kolassrexon');
    expect(res.accounts.first.secret, 'JBSWY3DPEHPK3PXP');
    expect(res.accounts.first.algorithm, TotpAlgorithm.sha256);
    expect(res.accounts.first.digits, 6);
  });

  testWidgets('ServiceLogoAvatar renders Brand SVGs for Google, Amazon, Twitter, Epic Games',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const Scaffold(
          body: Row(
            children: [
              ServiceLogoAvatar(
                issuer: 'Google',
                accountName: 'user@gmail.com',
                fallbackTitle: 'Google',
              ),
              ServiceLogoAvatar(
                issuer: 'Amazon',
                accountName: 'shop@example.com',
                fallbackTitle: 'Amazon',
              ),
              ServiceLogoAvatar(
                issuer: 'Twitter',
                accountName: '@handle',
                fallbackTitle: 'Twitter',
              ),
              ServiceLogoAvatar(
                issuer: 'Epic Games',
                accountName: 'player@gmail.com',
                fallbackTitle: 'Epic Games',
              ),
              ServiceLogoAvatar(
                issuer: 'Binance.com',
                accountName: 'raniv2057@gmail.com',
                fallbackTitle: 'Binance.com',
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byType(SvgPicture), findsNWidgets(4));
    final epicPicture = tester.widget<SvgPicture>(find.byType(SvgPicture).last);
    expect(
      (epicPicture.bytesLoader as SvgAssetLoader).assetName,
      'assets/logos/epic_games.svg',
    );
    expect(find.text('BI'), findsOneWidget);
  });

  test('DriveQuotaInfo & DriveFileItem parse Drive v3 responses and export specs',
      () {
    final quota = DriveQuotaInfo.fromAboutJson({
      'user': {
        'displayName': 'Kolassrexon J',
        'emailAddress': 'raniv2057@gmail.com',
      },
      'storageQuota': {
        'limit': '16106127360',
        'usage': '4026531840',
        'usageInDrive': '3500000000',
        'usageInDriveTrash': '1024',
      },
    });
    expect(quota.limitBytes, 16106127360);
    expect(quota.usageBytes, 4026531840);
    expect(quota.usedRatio, closeTo(0.25, 0.001));
    expect(quota.userEmail, 'raniv2057@gmail.com');

    final folder = DriveFileItem.fromJson({
      'id': 'fld_1',
      'name': 'Backups',
      'mimeType': kDriveFolderMime,
      'starred': true,
    });
    expect(folder.isFolder, isTrue);
    expect(folder.isGoogleWorkspaceDoc, isFalse);
    expect(folder.typeLabel, 'Folder');

    final sheet = DriveFileItem.fromJson({
      'id': 'doc_1',
      'name': 'Budget: 2026/Q4',
      'mimeType': kGoogleSheetMime,
      'modifiedTime': '2026-12-17T10:00:00Z',
    });
    expect(sheet.isGoogleWorkspaceDoc, isTrue);
    expect(sheet.defaultExportSpec?.extension, '.xlsx');
    expect(sheet.localDownloadFilename(), 'Budget_ 2026_Q4.xlsx');
    expect(
      sheet.directShareUrl,
      'https://drive.google.com/file/d/doc_1/view',
    );
  });

  test('resolveRootDestination enforces Google login before entering app', () {
    expect(
      resolveRootDestination(
        settingsLoaded: false,
        onboardingCompleted: true,
        authRestoring: false,
        isSignedIn: true,
      ),
      RootDestination.loading,
    );
    expect(
      resolveRootDestination(
        settingsLoaded: true,
        onboardingCompleted: true,
        authRestoring: true,
        isSignedIn: false,
      ),
      RootDestination.loading,
    );
    // Even if onboardingCompleted was cached true, signed-out users stay on onboarding.
    expect(
      resolveRootDestination(
        settingsLoaded: true,
        onboardingCompleted: true,
        authRestoring: false,
        isSignedIn: false,
      ),
      RootDestination.onboarding,
    );
    expect(
      resolveRootDestination(
        settingsLoaded: true,
        onboardingCompleted: false,
        authRestoring: false,
        isSignedIn: true,
      ),
      RootDestination.onboarding,
    );
    expect(
      resolveRootDestination(
        settingsLoaded: true,
        onboardingCompleted: true,
        authRestoring: false,
        isSignedIn: true,
      ),
      RootDestination.home,
    );
  });

  test('FirebaseSyncService.hasUserDataSnapshot detects existing cloud data', () {
    expect(FirebaseSyncService.hasUserDataSnapshot(), isFalse);
    expect(
      FirebaseSyncService.hasUserDataSnapshot(
        chatData: {'sessions': []},
        sftpData: {'profiles': []},
        totpData: {'entries': []},
      ),
      isFalse,
    );
    expect(
      FirebaseSyncService.hasUserDataSnapshot(
        chatData: {
          'sessions': [
            {'id': 's1'},
          ],
        },
      ),
      isTrue,
    );
    expect(
      FirebaseSyncService.hasUserDataSnapshot(
        sftpData: {
          'profiles': [
            {'host': 'homeserver.rexonspace.in'},
          ],
        },
      ),
      isTrue,
    );
    expect(
      FirebaseSyncService.hasUserDataSnapshot(
        totpData: {
          'wrappedDek': {'salt': 'abc'},
        },
      ),
      isTrue,
    );
  });

  test('EmailMessage.fromGmailJson parses nested MIME parts & HTML body', () {
    final encodedPlain = encodeBase64UrlBytes(utf8.encode('Hello Rexon!'));
    final encodedHtml = encodeBase64UrlBytes(
      utf8.encode(
        '<style>p{color:red}</style><p>Hello <b>Rexon</b>!</p><a href="https://rexonspace.in">Open site</a>',
      ),
    );
    final msg = EmailMessage.fromGmailJson({
      'id': 'msg_1',
      'threadId': 'thr_1',
      'labelIds': ['INBOX', 'UNREAD', 'STARRED'],
      'internalDate': '1797500000000',
      'snippet': 'Hello Rexon!',
      'payload': {
        'headers': [
          {'name': 'From', 'value': '"Kolassrexon" <raniv2057@gmail.com>'},
          {'name': 'To', 'value': 'me@rexonspace.in'},
          {'name': 'Subject', 'value': 'Test Brief'},
        ],
        'mimeType': 'multipart/mixed',
        'parts': [
          {
            'mimeType': 'multipart/alternative',
            'parts': [
              {
                'mimeType': 'text/plain',
                'body': {'data': encodedPlain},
              },
              {
                'mimeType': 'text/html',
                'body': {'data': encodedHtml},
              },
            ],
          },
          {
            'filename': 'report.pdf',
            'mimeType': 'application/pdf',
            'body': {'attachmentId': 'att_42', 'size': 4096},
          },
        ],
      },
    });

    expect(msg.isUnread, isTrue);
    expect(msg.isStarred, isTrue);
    expect(msg.senderDisplayName, 'Kolassrexon');
    expect(msg.senderEmail, 'raniv2057@gmail.com');
    expect(msg.plainBody, 'Hello Rexon!');
    expect(msg.displayMarkdownBody, contains('**Rexon**'));
    expect(msg.displayMarkdownBody, contains('[Open site](https://rexonspace.in)'));
    expect(msg.attachments.length, 1);
    expect(msg.attachments.first.filename, 'report.pdf');
  });

  test('EmailMessage resolves inline CID images & HTML document wrapper', () {
    final htmlB64 = encodeBase64UrlBytes(
      utf8.encode('<p>Logo:</p><img src="cid:logo_01@rexon">'),
    );
    final msg = EmailMessage.fromGmailJson({
      'id': 'm_cid',
      'threadId': 't_cid',
      'payload': {
        'mimeType': 'multipart/related',
        'headers': [
          {'name': 'Subject', 'value': 'CID Demo'},
          {'name': 'From', 'value': 'Rexon <hello@rexonspace.in>'},
        ],
        'parts': [
          {
            'mimeType': 'text/html',
            'body': {'data': htmlB64},
          },
          {
            'filename': 'logo.png',
            'mimeType': 'image/png',
            'headers': [
              {'name': 'Content-ID', 'value': '<logo_01@rexon>'},
              {'name': 'Content-Disposition', 'value': 'inline'},
            ],
            'body': {'attachmentId': 'att_cid', 'size': 256},
          },
        ],
      },
    });

    expect(msg.hasHtmlContent, isTrue);
    expect(msg.visibleAttachments, isEmpty);
    expect(msg.attachments.first.contentId, 'logo_01@rexon');
    expect(msg.attachments.first.isInline, isTrue);

    final resolvedHtml = msg.htmlWithResolvedCids({
      'logo_01@rexon': 'data:image/png;base64,AAAA',
    });
    expect(resolvedHtml, contains('src="data:image/png;base64,AAAA"'));

    final docFit = buildEmailWebDocument(rawHtml: resolvedHtml, darkMode: false);
    expect(docFit, contains('id="rexon-stage"'));
    expect(docFit, contains('RexonHeight'));
    expect(docFit, contains('src="data:image/png;base64,AAAA"'));

    final docDark = buildEmailWebDocument(rawHtml: resolvedHtml, darkMode: true);
    expect(docDark, contains('invert(0.90)'));

    final thread = EmailThread(id: 't_cid', messages: [msg]);
    final restored = EmailThread.fromCacheJson(thread.toCacheJson());
    expect(restored.id, 't_cid');
    expect(restored.messages.first.htmlBody, msg.htmlBody);
  });

  test('YT Music auth SAPISIDHASH signing and datasync id normalization', () {
    const cookie = 'PREF=tz=Asia.Calcutta; __Secure-3PAPISID=abc123token; SID=xyz';
    expect(extractSapisidFromCookie(cookie), 'abc123token');
    expect(hasSapisidCookie(cookie), isTrue);
    expect(hasSapisidCookie('PREF=1; SID=xyz'), isFalse);

    final hash = computeSapisidHash('abc123token', timestampSeconds: 1700000000);
    expect(hash, startsWith('SAPISIDHASH 1700000000_'));
    expect(hash.length, greaterThan(45));

    expect(normalizeDataSyncId('syncA||syncB'), 'syncA');
    expect(normalizeDataSyncId('||onlySecond'), 'onlySecond');
  });

  test('Music queue tiers keep user queued items ahead of context and autoplay', () {
    final baseQueue = [
      const MusicTrack(id: 't1', title: 'Track 1', queueTier: QueueTier.context),
      const MusicTrack(id: 't2', title: 'Track 2', queueTier: QueueTier.context),
      const MusicTrack(id: 'r1', title: 'Radio 1', queueTier: QueueTier.autoplay),
    ];
    final afterQueue = insertIntoTieredQueue(
      queue: baseQueue,
      currentIndex: 0,
      track: const MusicTrack(id: 'u1', title: 'User 1'),
    );
    expect(afterQueue.map((e) => e.id).toList(), ['t1', 'u1', 't2', 'r1']);

    final afterSecond = insertIntoTieredQueue(
      queue: afterQueue,
      currentIndex: 0,
      track: const MusicTrack(id: 'u2', title: 'User 2'),
    );
    expect(afterSecond.map((e) => e.id).toList(), ['t1', 'u1', 'u2', 't2', 'r1']);

    final afterPlayNext = insertIntoTieredQueue(
      queue: afterSecond,
      currentIndex: 0,
      track: const MusicTrack(id: 'next', title: 'Play Next'),
      playNext: true,
    );
    expect(afterPlayNext.map((e) => e.id).toList(), ['t1', 'next', 'u1', 'u2', 't2', 'r1']);
  });

  test('Innertube home feed parser extracts chips and song shelves', () {
    final sample = {
      'contents': {
        'singleColumnBrowseResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'header': {
                      'chipCloudRenderer': {
                        'chips': [
                          {
                            'chipCloudChipRenderer': {
                              'text': {'runs': [{'text': 'Focus'}]},
                              'isSelected': false,
                              'navigationEndpoint': {
                                'browseEndpoint': {'params': 'chip_focus_p'},
                              },
                            },
                          },
                        ],
                      },
                    },
                    'contents': [
                      {
                        'musicCarouselShelfRenderer': {
                          'header': {
                            'musicCarouselShelfBasicHeaderRenderer': {
                              'title': {'runs': [{'text': 'Quick picks'}]},
                            },
                          },
                          'contents': [
                            {
                              'musicResponsiveListItemRenderer': {
                                'overlay': {
                                  'musicItemThumbnailOverlayRenderer': {
                                    'content': {
                                      'musicPlayButtonRenderer': {
                                        'playNavigationEndpoint': {
                                          'watchEndpoint': {'videoId': 'dQw4w9WgXcQ'},
                                        },
                                      },
                                    },
                                  },
                                },
                                'flexColumns': [
                                  {
                                    'musicResponsiveListItemFlexColumnRenderer': {
                                      'text': {'runs': [{'text': 'Midnight Signal'}]},
                                    },
                                  },
                                  {
                                    'musicResponsiveListItemFlexColumnRenderer': {
                                      'text': {
                                        'runs': [
                                          {
                                            'text': 'Synth Artist',
                                            'navigationEndpoint': {
                                              'browseEndpoint': {'browseId': 'UC_artist_1'},
                                            },
                                          },
                                        ],
                                      },
                                    },
                                  },
                                ],
                              },
                            },
                          ],
                        },
                      },
                    ],
                  },
                },
              },
            },
          ],
        },
      },
    };

    final feed = parseMusicHomeFeed(sample);
    expect(feed.chips.length, 1);
    expect(feed.chips.first.title, 'Focus');
    expect(feed.shelves.length, 1);
    expect(feed.shelves.first.isQuickPicks, isTrue);
    expect(feed.shelves.first.items.first.track?.id, 'dQw4w9WgXcQ');
    expect(feed.shelves.first.items.first.track?.artistText, 'Synth Artist');
  });

  test('Lyrics LRC, Enhanced LRC word timing, and TTML parsing', () {
    final lrc = parseLrcLyrics('[00:12.50][00:45.00]Chorus line\n[00:20.00]');
    expect(lrc.length, 3);
    expect(lrc.first.timeMs, 12500);
    expect(lrc.first.text, 'Chorus line');
    expect(lrc[1].isInstrumental, isTrue);
    expect(lrc.last.timeMs, 45000);

    final enhanced = parseEnhancedLrcLyrics(
      '[00:05.00]<00:05.00>Hello <00:05.40>world &amp; stars',
    );
    expect(enhanced.length, 1);
    expect(enhanced.first.words.length, 2);
    expect(enhanced.first.words.first.timeMs, 5000);
    expect(enhanced.first.words.last.text, 'world & stars');

    final ttml = parseTtmlLyrics(
      '<p begin="00:10.500" end="00:13.000"><span begin="00:10.500" end="00:11.000">Wake</span> <span begin="00:11.200" end="00:12.000">up</span></p>',
    );
    expect(ttml.length, 1);
    expect(ttml.first.timeMs, 10500);
    expect(ttml.first.words.length, 2);
    expect(ttml.first.text, 'Wake up');

    final eq5 = MusicEqualizerPreset.presets[1].sampleForBandCount(5);
    expect(eq5.length, 5);
    expect(eq5.first, 6.0);
  });

  test('High-res album art upscaling and fallback matches BitChord rules', () {
    expect(
      artworkAt('https://lh3.googleusercontent.com/cover=w120-h120-l90-rj', px: 1200),
      'https://lh3.googleusercontent.com/cover=w1200-h1200-l90-rj',
    );
    expect(
      artworkAt('https://yt3.ggpht.com/ytc/avatar=s88-c', px: 544),
      'https://yt3.ggpht.com/ytc/avatar=s544-c',
    );
    expect(
      artworkAt('https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg?sqp=abc&rs=xyz', px: 1200),
      'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
    );
    expect(
      youTubeThumbnailFallback('https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg'),
      'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
    );
    expect(
      youTubeThumbnailFallback('https://lh3.googleusercontent.com/x=w544-h544'),
      isNull,
    );
  });

  testWidgets('MarqueeText and BitChord transport controls render without overflow on 320px screen', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: Column(
              children: [
                const MarqueeText(
                  'Ultra Lengthy Song Title With Featured Artists And Extended Remix Edition Label',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    BitchordSkipButton(
                      isNext: false,
                      onPressed: () {},
                      color: Colors.white,
                    ),
                    BitchordPlayPauseButton(
                      isPlaying: true,
                      isBuffering: false,
                      onPressed: () {},
                      iconColor: Colors.black,
                    ),
                    BitchordSkipButton(
                      isNext: true,
                      onPressed: () {},
                      color: Colors.white,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(MarqueeText), findsOneWidget);
    expect(find.byType(BitchordPlayPauseButton), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('MusicStreamProxy handles >1MB chunking, upstream retries, and 416 EOF ranges', () async {
    final prevOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      // Create a 1.2 MB deterministic payload.
      final payload = List<int>.generate(1200 * 1024, (i) => i & 0xFF);
      var rangeRequests = 0;
      var injectedTransientError = false;
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      upstream.listen((req) async {
        final range = req.headers.value(HttpHeaders.rangeHeader);
        if (range != null && range.startsWith('bytes=')) {
          rangeRequests++;
          final spec = range.substring(6).split('-');
          final start = int.parse(spec[0]);
          final end = spec[1].isEmpty
              ? payload.length - 1
              : min(int.parse(spec[1]), payload.length - 1);
          // Fail once on the 2nd chunk (>512KB) to verify proxy retry continuity.
          if (start >= 512 * 1024 && !injectedTransientError) {
            injectedTransientError = true;
            req.response.statusCode = HttpStatus.serviceUnavailable;
            await req.response.close();
            return;
          }
          req.response.statusCode = HttpStatus.partialContent;
          req.response.contentLength = end - start + 1;
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-$end/${payload.length}',
          );
          req.response.add(payload.sublist(start, end + 1));
          await req.response.close();
        } else {
          req.response.statusCode = HttpStatus.ok;
          req.response.contentLength = payload.length;
          req.response.add(payload);
          await req.response.close();
        }
      });

      final proxy = MusicStreamProxy();
      final client = HttpClient();
      try {
        final proxyUrl = await proxy.registerStream(
          StreamResolutionInfo(
            videoId: 'test_chunk',
            url: 'http://127.0.0.1:${upstream.port}/audio?clen=${payload.length}',
            kbps: 128,
            mimeType: 'audio/mp4',
            clientName: 'VISIONOS',
            contentLength: payload.length,
            resolvedAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );

        // Full range fetch over multiple 512KB proxy chunks + 1 retry
        final req = await client.getUrl(Uri.parse(proxyUrl));
        req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-');
        final resp = await req.close();
        expect(resp.statusCode, HttpStatus.partialContent);
        final received = <int>[];
        await for (final b in resp) {
          received.addAll(b);
        }
        expect(received.length, payload.length);
        expect(received[0], payload[0]);
        expect(received[512 * 1024], payload[512 * 1024]);
        expect(received.last, payload.last);
        expect(injectedTransientError, isTrue);
        expect(rangeRequests, greaterThanOrEqualTo(4));

        // EOF out-of-range must cleanly return 416 Range Not Satisfiable
        final eofReq = await client.getUrl(Uri.parse(proxyUrl));
        eofReq.headers.set(HttpHeaders.rangeHeader, 'bytes=${payload.length}-');
        final eofResp = await eofReq.close();
        await eofResp.drain<void>();
        expect(eofResp.statusCode, HttpStatus.requestedRangeNotSatisfiable);
      } finally {
        client.close(force: true);
        await proxy.close();
        await upstream.close(force: true);
      }

      const detail = MusicBrowseDetail(
        browseId: 'VLtest',
        title: 'Playlist',
        type: MusicBrowseType.playlist,
        continuation: 'tok1',
      );
      expect(detail.copyWith(clearContinuation: true).continuation, isNull);
    } finally {
      HttpOverrides.global = prevOverrides;
    }
  });

  test('All 12 lyric providers, custom ordering, settings, Karaoke LRC & Genius HTML parse cleanly', () {
    expect(MusicLyricsSource.values.length, 12);

    // Custom ordering keeps user priority first and appends any newly added sources safely
    final customOrder = MusicLyricsSource.ordered(['lrclib', 'genius', 'unknown']);
    expect(customOrder[0], MusicLyricsSource.lrclib);
    expect(customOrder[1], MusicLyricsSource.genius);
    expect(customOrder.length, MusicLyricsSource.values.length);

    final settings = const MusicSettings(
      lyricsSourceOrder: ['kugou', 'lrclib'],
      enabledLyricsSources: {'kugou', 'lrclib', 'genius'},
      prioritizeSyllableSync: true,
    );
    final roundTrip = MusicSettings.fromJsonString(settings.toJsonString());
    expect(roundTrip.lyricsSourceOrder, ['kugou', 'lrclib']);
    expect(roundTrip.enabledLyricsSources, {'kugou', 'lrclib', 'genius'});
    expect(roundTrip.prioritizeSyllableSync, isTrue);

    final karaoke = parseKaraokeLrcLyrics(
      '[1000,1500](1000,400)Hel(1400,500)lo (1900,600)world',
    );
    expect(karaoke.length, 1);
    expect(karaoke.first.words.length, 3);
    expect(karaoke.first.text, 'Hello world');

    final genius = parseGeniusHtml(
      '<div data-lyrics-container="true">[Verse 1]<br>Line one<br>Line two123Embed</div>'
      '<div data-lyrics-container="true">You might also like<br>Chorus line</div>',
    );
    expect(genius.map((l) => l.text).toList(), [
      '[Verse 1]',
      'Line one',
      'Line two',
      'Chorus line',
    ]);
  });

  test('JioSaavn DES-ECB decryption, conditional 320kbps selection & MusicAudioQuality tiers', () {
    // Verified OpenSSL DES-ECB ciphertext with key "38346591"
    const cipher = 'iPPGVzyogeiPwpro65A0eUaQggN+8+J4mELBR5ZydMKU+KewMUhPxQ==';
    final decrypted = JioSaavnService.decryptMediaUrl(cipher);
    expect(decrypted, 'http://aac.saavncdn.com/123/test_96.mp4');

    // Only upgrade _96 -> _320 when more_info["320kbps"] == "true"
    final upgraded320 = JioSaavnService.selectBestSaavnStream({
      'more_info': {'encrypted_media_url': cipher, '320kbps': 'true'},
    });
    expect(upgraded320?.url, 'https://aac.saavncdn.com/123/test_320.mp4');
    expect(upgraded320?.bitrateKbps, 320);

    // Without 320kbps == "true", upgrade cleanly to 160 without forging a 403 _320 URL
    final capped160 = JioSaavnService.selectBestSaavnStream({
      'more_info': {'encrypted_media_url': cipher, '320kbps': 'false'},
    });
    expect(capped160?.url, 'https://aac.saavncdn.com/123/test_160.mp4');
    expect(capped160?.bitrateKbps, 160);

    expect(MusicAudioQuality.lossless.permitsAddons, isTrue);
    expect(MusicAudioQuality.lossless.permitsJioSaavn, isTrue);
    expect(MusicAudioQuality.high.permitsAddons, isFalse);
    expect(MusicAudioQuality.high.permitsJioSaavn, isTrue);
    expect(MusicAudioQuality.medium.permitsJioSaavn, isFalse);
    expect(MusicAudioQuality.low.permitsJioSaavn, isFalse);
  });

  test('TrackMatcher matches soundtrack packaging, rejects remixes/live takes & parses addons', () {
    const target = MusicTrack(
      id: 'yt1',
      title: 'Aeroplane (From "Think Indie")',
      artists: [MusicArtistRef(name: 'Paal Dabba')],
      durationSeconds: 168,
    );
    const cleanMatch = MusicTrack(
      id: 'saavn1',
      title: 'Aeroplane',
      artists: [MusicArtistRef(name: 'Paal Dabba')],
      album: 'Think Indie',
      durationSeconds: 168,
    );
    const remixMismatch = MusicTrack(
      id: 'saavn2',
      title: 'Aeroplane (Remix)',
      artists: [MusicArtistRef(name: 'Paal Dabba')],
      durationSeconds: 168,
    );
    const runtimeMismatch = MusicTrack(
      id: 'saavn3',
      title: 'Aeroplane',
      artists: [MusicArtistRef(name: 'Paal Dabba')],
      durationSeconds: 260,
    );

    expect(TrackMatcher.score(target, cleanMatch), isNotNull);
    expect(TrackMatcher.score(target, remixMismatch), isNull);
    expect(TrackMatcher.score(target, runtimeMismatch), isNull);
    expect(TrackMatcher.buildQueries(target).first, 'Aeroplane Paal Dabba');

    final manifest = AddonManifest.fromJson(
      {'name': 'HiRes Lossless Node', 'capabilities': ['lossless'], 'maxBitDepth': 24},
      'https://lossless.example.com',
    );
    expect(manifest.name, 'HiRes Lossless Node');
    expect(manifest.lossless, isTrue);
    expect(manifest.maxBitDepth, 24);
  });

  testWidgets('BitChord On Wi-Fi picker & NowPlaying Player/Lyrics/Queue render cleanly without overflow', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final track = const MusicTrack(
      id: 'demo_track',
      title: 'Aeroplane (From "Think Indie")',
      artists: [MusicArtistRef(name: 'Paal Dabba')],
      album: 'Think Indie',
      durationSeconds: 168,
    );

    final container = ProviderContainer(
      overrides: [
        musicPlayerProvider.overrideWith(() => _TestMusicController(track)),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const BitChordQualityPickerScreen(isWifi: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('On Wi-Fi'), findsOneWidget);
    expect(find.text('Lossless'), findsOneWidget);
    expect(find.text('High'), findsOneWidget);
    expect(find.text('Medium'), findsOneWidget);
    expect(find.text('Low'), findsOneWidget);
    expect(find.text('While on wi-fi'), findsOneWidget);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const NowPlayingScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Aeroplane (From "Think Indie")'), findsAtLeastNWidgets(1));
    expect(find.text('Paal Dabba'), findsOneWidget);
    expect(find.text('Hi-Res Lossless'), findsOneWidget);

    // Switch to Lyrics mode via bottom live lyric preview / quote icon
    await tester.tap(find.text('Naanum poneno'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Lyrics by lrc.red'), findsOneWidget);

    // Switch to Queue mode via Queue button
    await tester.tap(find.byType(BitChordQueueStatusIcon));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Continue Playing'), findsOneWidget);
    expect(find.text('From AutoPlay'), findsOneWidget);

    const tile = MoodGenreTile(
      title: 'Chill',
      browseId: 'FEmusic_moods_and_genres_category',
      stripeColor: 0xFF6A88B0,
    );
    final withArt = tile.copyWith(thumbnailUrl: 'https://example.com/chill.jpg');
    expect(withArt.thumbnailUrl, 'https://example.com/chill.jpg');
    const feed = MusicExploreFeed(moodsAndGenres: [tile]);
    expect(feed.copyWith(moodsAndGenres: [withArt]).moodsAndGenres.first.thumbnailUrl,
        'https://example.com/chill.jpg');

    final podcastDetail = parseMusicBrowseDetail('MPSPP_paari', {
      'contents': {
        'twoColumnBrowseResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': [
                      {
                        'musicResponsiveHeaderRenderer': {
                          'title': {'runs': [{'text': "Paari's Voice"}]},
                          'straplineTextOne': {'runs': [{'text': 'Vallal Media'}]},
                        }
                      }
                    ]
                  }
                }
              }
            }
          ],
          'secondaryContents': {
            'sectionListRenderer': {
              'contents': [
                {
                  'musicShelfRenderer': {
                    'contents': [
                      {
                        'musicMultiRowListItemRenderer': {
                          'title': {'runs': [{'text': 'Episode 1: Intro'}]},
                          'onTap': {'watchEndpoint': {'videoId': 'podEp123'}},
                          'playbackProgress': {
                            'musicPlaybackProgressRenderer': {
                              'durationText': {'runs': [{'text': '1 hr 12 min'}]}
                            }
                          }
                        }
                      }
                    ]
                  }
                }
              ]
            }
          }
        }
      }
    });
    expect(podcastDetail.title, "Paari's Voice");
    expect(podcastDetail.tracks.length, 1);
    expect(podcastDetail.tracks.first.id, 'podEp123');
    expect(podcastDetail.tracks.first.isPodcast, isTrue);
    expect(podcastDetail.tracks.first.durationSeconds, 4320);
    expect(podcastDetail.tracks.first.artistText, "Paari's Voice");
  });

  testWidgets('NowPlayingScreen dismisses on a single vertical swipe down', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const track = MusicTrack(
      id: 'demo_track',
      title: 'Aeroplane (From "Think Indie")',
      artists: [MusicArtistRef(name: 'Paal Dabba')],
      album: 'Think Indie',
      durationSeconds: 168,
    );

    final container = ProviderContainer(
      overrides: [
        musicPlayerProvider.overrideWith(() => _TestMusicController(track)),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => unawaited(showNowPlayingModal(ctx)),
                  child: const Text('Open Player'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Open Player'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(NowPlayingScreen), findsOneWidget);

    // Single downward swipe in the upper player area must dismiss in one gesture.
    await tester.drag(
      find.text('Playing from Recents'),
      const Offset(0, 240),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byType(NowPlayingScreen), findsNothing);
    expect(find.text('Open Player'), findsOneWidget);
  });
}

class _TestMusicController extends MusicController {
  final MusicTrack _track;
  _TestMusicController(this._track);

  @override
  MusicPlayerState build() {
    return MusicPlayerState(
      queue: [
        _track,
        const MusicTrack(
          id: 'next_1',
          title: 'Aasa Pulla',
          artists: [MusicArtistRef(name: 'G. V. Prakash Kumar')],
          durationSeconds: 195,
          queueTier: QueueTier.autoplay,
        ),
      ],
      currentIndex: 0,
      isPlaying: true,
      position: const Duration(seconds: 84),
      duration: const Duration(seconds: 168),
      streamInfo: const StreamResolutionInfo(
        videoId: 'demo_track',
        url: 'https://example.com/audio.flac',
        kbps: 1411,
        mimeType: 'audio/flac',
        sourceKind: MusicStreamSourceKind.addon,
        sourceLabel: 'Test Lossless',
        isLossless: true,
        sampleRateHz: 48000,
        bitDepth: 24,
        resolvedAtMs: 1,
      ),
      lyrics: const LyricsResult(
        source: 'lrc.red',
        sourceType: MusicLyricsSource.lrcRed,
        isSynced: true,
        lines: [
          LyricLine(timeMs: 80000, text: 'Naanum poneno'),
          LyricLine(timeMs: 90000, text: 'Namma aeroplane-la ponom'),
        ],
      ),
      outputDeviceName: "Rexon's Phone",
    );
  }
}
