import 'dart:convert';
import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/main.dart';
import 'package:rexon_home/src/core/services/firebase_sync_service.dart';
import 'package:rexon_home/src/core/services/home_widget_bridge.dart';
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
import 'package:rexon_home/src/features/email/providers/email_provider.dart';
import 'package:rexon_home/src/features/email/services/sender_photo_service.dart';
import 'package:rexon_home/src/features/email/widgets/html_email_view.dart';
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

    final thread = EmailThread(
      id: 't_cid',
      messages: [
        msg.copyWith(
          attachments: const [
            EmailAttachment(
              attachmentId: 'att_cid',
              filename: 'logo.png',
              mimeType: 'image/png',
              sizeBytes: 256,
              contentId: 'logo_01@rexon',
              isInline: true,
              inlineDataBase64Url: 'AAAA',
            ),
          ],
        ),
      ],
    );
    final restored = EmailThread.fromCacheJson(thread.toCacheJson());
    expect(restored.id, 't_cid');
    expect(restored.messages.first.htmlBody, msg.htmlBody);
    expect(restored.messages.first.attachments.first.inlineDataBase64Url, 'AAAA');
  });

  test('EmailNotifier disk cache persists folders and >140KB threads across sessions', () async {
    final tempDir = await Directory.systemTemp.createTemp('rexon_mail_cache_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final hugeHtml = '<p>${'Rexon newsletter ' * 12000}</p>';
    expect(hugeHtml.length, greaterThan(150 * 1024));

    final sampleThread = EmailThread(
      id: 'thread_huge_1',
      messages: [
        EmailMessage(
          id: 'msg_huge_1',
          threadId: 'thread_huge_1',
          subject: 'Big Newsletter',
          from: 'News <news@example.com>',
          snippet: 'Weekly digest',
          htmlBody: hugeHtml,
          labelIds: const ['INBOX', 'UNREAD'],
          receivedAt: DateTime(2026, 12, 31, 10, 0),
        ),
      ],
    );

    final c1 = ProviderContainer(
      overrides: [
        emailProvider.overrideWith(
          (ref) => EmailNotifier(ref, cacheDir: tempDir),
        ),
      ],
    );
    final n1 = c1.read(emailProvider.notifier);
    await n1.loadCachedThread('nonexistent');
    await n1.persistThreadForTest(sampleThread);
    await n1.persistFolderForTest(EmailFolder.inbox, sampleThread.messages);
    c1.dispose();

    final c2 = ProviderContainer(
      overrides: [
        emailProvider.overrideWith(
          (ref) => EmailNotifier(ref, cacheDir: tempDir),
        ),
      ],
    );
    addTearDown(c2.dispose);
    final n2 = c2.read(emailProvider.notifier);
    final restoredThread = await n2.loadCachedThread('thread_huge_1');
    expect(restoredThread, isNotNull);
    expect(restoredThread!.messages.first.htmlBody.length, hugeHtml.length);
    expect(c2.read(emailProvider).messages.length, 1);
    expect(c2.read(emailProvider).messages.first.id, 'msg_huge_1');
  });

  test('ServiceLogoAvatar root domain extraction and ImageCacheService image validation', () {
    expect(ServiceLogoAvatar.extractRootDomain('jobalert.indeed.com'), 'indeed.com');
    expect(ServiceLogoAvatar.extractRootDomain('bounce.linkedin.com'), 'linkedin.com');
    expect(ServiceLogoAvatar.extractRootDomain('alerts.company.co.in'), 'company.co.in');
    expect(ServiceLogoAvatar.extractRootDomain('www.rexonspace.in'), 'rexonspace.in');

    // Rejects HTML 301/404/error payloads, accepts valid PNG & ICO signatures.
    expect(ImageCacheService.isValidRasterImageBytes('<HTML><TITLE>301</TITLE>'.codeUnits), isFalse);
    expect(ImageCacheService.isValidRasterImageBytes([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 1]), isTrue);
    expect(ImageCacheService.isValidRasterImageBytes([0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x10, 0x10, 0, 0, 0, 0]), isTrue);

    // People API photo extraction skips default monogram URLs and picks non-default primary photo.
    expect(
      SenderPhotoService.extractPersonPhotoUrl({
        'photos': [
          {'url': 'https://lh3.googleusercontent.com/default', 'default': true},
          {'url': 'https://lh3.googleusercontent.com/real_photo', 'metadata': {'primary': true}},
        ],
      }),
      'https://lh3.googleusercontent.com/real_photo',
    );
    expect(
      SenderPhotoService.extractPersonPhotoUrl({
        'photos': [
          {'url': 'https://lh3.googleusercontent.com/default_only', 'default': true},
        ],
      }),
      isNull,
    );
  });

  test('Security helpers: HTML sanitization, path confinement, scheme filtering, CRLF stripping, and crypto hardening', () async {
    // 1. HTML email sanitization strips script/iframe/handlers/javascript/meta-refresh.
    final dirty = '''
      <html><head>
        <meta http-equiv="refresh" content="0;url=https://evil.test">
        <base href="https://evil.test/">
      </head><body>
        <script>alert(1)</script>
        <iframe src="https://evil.test"></iframe>
        <p onclick="steal()">Hello <a href="JavaScript:alert(2)">click</a>
        <a href="https://example.com/ok">safe</a></p>
        <img src="x" onerror=alert(3)>
      </body></html>
    ''';
    final clean = sanitizeEmailHtml(dirty);
    expect(clean.toLowerCase(), isNot(contains('<script')));
    expect(clean.toLowerCase(), isNot(contains('<iframe')));
    expect(clean.toLowerCase(), isNot(contains('<base')));
    expect(clean.toLowerCase(), isNot(contains('http-equiv')));
    expect(clean.toLowerCase(), isNot(contains('onclick')));
    expect(clean.toLowerCase(), isNot(contains('onerror')));
    expect(clean.toLowerCase(), isNot(contains('javascript:')));
    expect(clean, contains('https://example.com/ok'));

    // 2. Markdown HTML fallback strips case-insensitive dangerous schemes.
    final md = htmlToReadableMarkdown('<a href="JaVaScRiPt:alert(1)">Bad</a>');
    expect(md.toLowerCase(), isNot(contains('javascript:')));

    // 3. RFC-2822 header injection CRLF sanitization.
    final rawEncoded = await buildRawRfc2822Email(
      fromEmail: 'user@example.com\r\nBcc: spy@evil.test',
      to: 'dest@example.com\nCc: spy2@evil.test',
      subject: 'Hello\r\nX-Injected: 1',
      body: 'Body',
    );
    final rawMail = utf8.decode(base64Url.decode(base64Url.normalize(rawEncoded)));
    expect(rawMail.contains('\nBcc:'), isFalse);
    expect(rawMail.contains('\rBcc:'), isFalse);
    expect(rawMail.contains('\nCc:'), isFalse);
    expect(rawMail.contains('\nX-Injected:'), isFalse);

    // 4. Path sanitization & confinement.
    final traversalSanitized = Formatters.sanitizePathSegment('../../etc/passwd');
    expect(traversalSanitized.contains('/'), isFalse);
    expect(traversalSanitized.contains('..'), isFalse);
    expect(Formatters.sanitizePathSegment('..'), 'file');
    expect(Formatters.sanitizePathSegment('a/b\\c:d*e'), 'a_b_c_d_e');
    expect(
      Formatters.isPathWithin('/storage/emulated/0/Download',
          '/storage/emulated/0/Download/report.pdf'),
      isTrue,
    );
    expect(
      Formatters.isPathWithin('/storage/emulated/0/Download',
          '/storage/emulated/0/Download/../../data/secret'),
      isFalse,
    );
    expect(
      Formatters.isPathWithin('/data/dir', '/data/dir_other/file'),
      isFalse,
    );

    // 5. External URL allowlist + constant-time string comparison.
    expect(Formatters.isSafeExternalUri(Uri.parse('https://rexonspace.in')), isTrue);
    expect(Formatters.isSafeExternalUri(Uri.parse('mailto:hello@example.com')), isTrue);
    expect(Formatters.isSafeExternalUri(Uri.parse('javascript:alert(1)')), isFalse);
    expect(Formatters.isSafeExternalUri(Uri.parse('file:///etc/passwd')), isFalse);
    expect(Formatters.constantTimeEquals('1234', '1234'), isTrue);
    expect(Formatters.constantTimeEquals('1234', '1235'), isFalse);
    expect(Formatters.constantTimeEquals('1234', '12345'), isFalse);

    // 6. TOTP PBKDF2 clamping & KDF check + 7-digit TOTP formatting.
    expect(
      () => WrappedVaultKey.fromJson({
        'salt': base64Encode([1, 2, 3]),
        'iv': base64Encode([1, 2, 3]),
        'ciphertext': base64Encode([1, 2, 3]),
        'mac': base64Encode([1, 2, 3]),
        'kdf': 'md5',
      }),
      throwsFormatException,
    );
    final wrappedLowIter = WrappedVaultKey.fromJson({
      'salt': base64Encode([1, 2, 3]),
      'iv': base64Encode([1, 2, 3]),
      'ciphertext': base64Encode([1, 2, 3]),
      'mac': base64Encode([1, 2, 3]),
      'kdf': 'pbkdf2-sha256',
      'iterations': 1,
    });
    expect(wrappedLowIter.iterations, 100000);

    final acct7 = TotpAccount(
      id: 't7',
      issuer: 'Test',
      accountName: 'user@test.com',
      secret: 'JBSWY3DPEHPK3PXP',
      digits: 7,
      period: 30,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final code7 = TotpEngine.generateCode(acct7, at: DateTime.utc(2026, 1, 1, 0, 0, 30));
    expect(code7.length, 7);
    expect(TotpEngine.formatCode('1234567'), '123 4567');

    // 7. Notification route request parsing for direct in-app EmailDetailScreen navigation.
    final emailRoute = WidgetRouteRequest.fromDynamic({
      'route': 'email_detail',
      'mailId': 'msg_123',
      'mailThreadId': 'thr_456',
      'mailFrom': 'Alice <alice@example.com>',
      'mailSubject': 'Deployment Ready',
      'mailSnippet': 'Build succeeded on main',
    });
    expect(emailRoute.route, 'email_detail');
    expect(emailRoute.mailId, 'msg_123');
    expect(emailRoute.mailThreadId, 'thr_456');
    expect(emailRoute.mailFrom, 'Alice <alice@example.com>');
    expect(emailRoute.mailSubject, 'Deployment Ready');
    expect(emailRoute.mailSnippet, 'Build succeeded on main');
  });
}
