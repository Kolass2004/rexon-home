import 'dart:async';
import 'dart:io';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/services/image_cache_service.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';

class ServiceLogoAvatar extends StatefulWidget {
  final String issuer;
  final String accountName;
  final String fallbackTitle;
  final double size;
  final bool circular;

  const ServiceLogoAvatar({
    super.key,
    required this.issuer,
    required this.accountName,
    required this.fallbackTitle,
    this.size = 44,
    this.circular = false,
  });

  static const _multiPartTlds = <String>{
    'co.uk',
    'org.uk',
    'me.uk',
    'co.in',
    'org.in',
    'net.in',
    'ac.in',
    'gov.in',
    'com.au',
    'net.au',
    'org.au',
    'co.jp',
    'ne.jp',
    'or.jp',
    'com.br',
    'com.mx',
    'co.nz',
    'co.za',
    'com.sg',
    'com.hk',
    'com.tw',
  };

  /// Extracts the registrable root domain (e.g. `jobalert.indeed.com` -> `indeed.com`).
  static String extractRootDomain(String host) {
    final clean = host.trim().toLowerCase().replaceAll(RegExp(r'^www\.'), '');
    final parts = clean.split('.').where((p) => p.isNotEmpty).toList();
    if (parts.length <= 2) return clean;
    final lastTwo = '${parts[parts.length - 2]}.${parts.last}';
    if (_multiPartTlds.contains(lastTwo) && parts.length >= 3) {
      return '${parts[parts.length - 3]}.$lastTwo';
    }
    return lastTwo;
  }

  @override
  State<ServiceLogoAvatar> createState() => _ServiceLogoAvatarState();
}

class _ServiceLogoAvatarState extends State<ServiceLogoAvatar> {
  static const _badgePalette = <Color>[
    Color(0xFF3E7BFA),
    Color(0xFF10B981),
    Color(0xFFF59E0B),
    Color(0xFFEC4899),
    Color(0xFF8B5CF6),
    Color(0xFF06B6D4),
  ];

  static const _genericMailDomains = <String>{
    'gmail.com',
    'googlemail.com',
    'outlook.com',
    'hotmail.com',
    'live.com',
    'msn.com',
    'yahoo.com',
    'ymail.com',
    'icloud.com',
    'me.com',
    'mac.com',
    'proton.me',
    'protonmail.com',
    'pm.me',
    'zoho.com',
    'aol.com',
    'gmx.com',
    'mail.com',
  };

  static const Map<String, String> _knownServiceDomains = {
    'openai': 'openai.com',
    'chatgpt': 'chatgpt.com',
    'claude': 'claude.ai',
    'anthropic': 'anthropic.com',
    'supabase': 'supabase.com',
    'vercel': 'vercel.com',
    'netlify': 'netlify.com',
    'digitalocean': 'digitalocean.com',
    'coinbase': 'coinbase.com',
    'binance': 'binance.com',
    'kraken': 'kraken.com',
    'bybit': 'bybit.com',
    'tailscale': 'tailscale.com',
    'hetzner': 'hetzner.com',
    'vultr': 'vultr.com',
    'linode': 'linode.com',
    'akamai': 'akamai.com',
    'namecheap': 'namecheap.com',
    'hostinger': 'hostinger.com',
    'godaddy': 'godaddy.com',
    'porkbun': 'porkbun.com',
    'render': 'render.com',
    'railway': 'railway.app',
    'heroku': 'heroku.com',
    'mongodb': 'mongodb.com',
    'datadog': 'datadoghq.com',
    'sentry': 'sentry.io',
    '1password': '1password.com',
    'dashlane': 'dashlane.com',
    'lastpass': 'lastpass.com',
    'roblox': 'roblox.com',
    'nintendo': 'nintendo.com',
    'playstation': 'playstation.com',
    'epicgames': 'epicgames.com',
    'epic games': 'epicgames.com',
    'ubisoft': 'ubisoft.com',
    'rockstar': 'rockstargames.com',
    'nvidia': 'nvidia.com',
    'samsung': 'samsung.com',
    'linear': 'linear.app',
    'obsidian': 'obsidian.md',
    'cursor': 'cursor.com',
    'huggingface': 'huggingface.co',
    'hugging face': 'huggingface.co',
    'cursor.sh': 'cursor.com',
    'zoho': 'zoho.com',
    'zerodha': 'zerodha.com',
    'groww': 'groww.in',
    'flipkart': 'flipkart.com',
  };

  static final Set<String> _missedFaviconDomains = <String>{};

  File? _faviconFile;
  String? _faviconUrl;
  String? _resolveKey;

  @override
  void initState() {
    super.initState();
    _resolveFaviconIfNeeded();
  }

  @override
  void didUpdateWidget(ServiceLogoAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.issuer != widget.issuer ||
        oldWidget.accountName != widget.accountName) {
      _faviconFile = null;
      _faviconUrl = null;
      _resolveFaviconIfNeeded();
    }
  }

  String? _resolveBrandAsset() {
    final issuer = widget.issuer.trim().toLowerCase();
    final account = widget.accountName.trim().toLowerCase();

    bool hasToken(String text, String token) =>
        RegExp('(^|[^a-z0-9])${RegExp.escape(token)}([^a-z0-9]|\$)')
            .hasMatch(text);

    String? matchServiceText(String text, {bool allowEmailDomains = false}) {
      if (text.isEmpty) return null;

      // Specific ecosystems first.
      if (text.contains('amazon web services') ||
          hasToken(text, 'aws') ||
          text.contains('amazonaws')) {
        return 'assets/logos/aws.svg';
      }
      if (text.contains('google cloud') || hasToken(text, 'gcp')) {
        return 'assets/logos/google_cloud.svg';
      }
      if (text.contains('firebase')) return 'assets/logos/firebase.svg';
      if (text.contains('google play')) return 'assets/logos/google_play.svg';
      if (text.contains('google')) return 'assets/logos/google.svg';
      if (allowEmailDomains &&
          (text.contains('gmail.com') ||
              text.contains('googlemail.com') ||
              hasToken(text, 'gmail'))) {
        return 'assets/logos/google.svg';
      }

      if (text.contains('amazon')) return 'assets/logos/amazon.svg';
      if (text.contains('twitter')) return 'assets/logos/twitter.svg';
      if (hasToken(text, 'x') || text.contains('x.com')) {
        return 'assets/logos/x.svg';
      }
      if (text.contains('github')) return 'assets/logos/github.svg';
      if (text.contains('gitlab')) return 'assets/logos/gitlab.svg';
      if (text.contains('bitbucket')) return 'assets/logos/bitbucket.svg';
      if (text.contains('cloudflare')) return 'assets/logos/cloudflare.svg';
      if (text.contains('azure')) return 'assets/logos/azure.svg';
      if (text.contains('xbox')) return 'assets/logos/xbox.svg';
      if (text.contains('microsoft') ||
          text.contains('office 365') ||
          text.contains('office365')) {
        return 'assets/logos/microsoft.svg';
      }
      if (allowEmailDomains &&
          (text.contains('outlook.') ||
              text.contains('hotmail.') ||
              text.contains('live.com'))) {
        return 'assets/logos/microsoft.svg';
      }
      if (text.contains('apple') ||
          (allowEmailDomains &&
              (text.contains('icloud') || text.contains('@me.com')))) {
        return 'assets/logos/apple.svg';
      }

      // Gaming platforms.
      if (text.contains('epic') || text.contains('fortnite')) {
        return 'assets/logos/epic_games.svg';
      }
      if (text.contains('riot') ||
          text.contains('valorant') ||
          text.contains('league of legends')) {
        return 'assets/logos/riot_games.svg';
      }
      if (text.contains('ubisoft') || text.contains('uplay')) {
        return 'assets/logos/ubisoft.svg';
      }
      if (text.contains('playstation') || hasToken(text, 'psn')) {
        return 'assets/logos/playstation.svg';
      }
      if (text.contains('nintendo')) return 'assets/logos/nintendo.svg';
      if (text.contains('roblox')) return 'assets/logos/roblox.svg';
      if (text.contains('nvidia')) return 'assets/logos/nvidia.svg';
      if (text.contains('rockstar')) return 'assets/logos/rockstar.svg';
      if (text.contains('battle.net') || text.contains('blizzard')) {
        return 'assets/logos/battlenet.svg';
      }
      if (hasToken(text, 'gog') || text.contains('gog.com')) {
        return 'assets/logos/gog.svg';
      }
      if (text.contains('steam')) return 'assets/logos/steam.svg';
      if (text.contains('twitch')) return 'assets/logos/twitch.svg';

      // Social, dev, cloud, productivity & security.
      if (text.contains('discord')) return 'assets/logos/discord.svg';
      if (text.contains('instagram')) return 'assets/logos/instagram.svg';
      if (text.contains('facebook') || hasToken(text, 'meta')) {
        return 'assets/logos/facebook.svg';
      }
      if (text.contains('linkedin')) return 'assets/logos/linkedin.svg';
      if (text.contains('reddit')) return 'assets/logos/reddit.svg';
      if (text.contains('paypal')) return 'assets/logos/paypal.svg';
      if (text.contains('stripe')) return 'assets/logos/stripe.svg';
      if (text.contains('spotify')) return 'assets/logos/spotify.svg';
      if (text.contains('dropbox')) return 'assets/logos/dropbox.svg';
      if (text.contains('slack')) return 'assets/logos/slack.svg';
      if (text.contains('telegram')) return 'assets/logos/telegram.svg';
      if (text.contains('whatsapp')) return 'assets/logos/whatsapp.svg';
      if (text.contains('figma')) return 'assets/logos/figma.svg';
      if (text.contains('notion')) return 'assets/logos/notion.svg';
      if (text.contains('proton')) return 'assets/logos/proton.svg';
      if (text.contains('docker')) return 'assets/logos/docker.svg';
      if (hasToken(text, 'npm') || text.contains('npmjs')) {
        return 'assets/logos/npm.svg';
      }
      if (text.contains('heroku')) return 'assets/logos/heroku.svg';
      if (text.contains('wordpress')) return 'assets/logos/wordpress.svg';
      if (text.contains('netflix')) return 'assets/logos/netflix.svg';
      if (text.contains('shopify')) return 'assets/logos/shopify.svg';
      if (text.contains('bitwarden')) return 'assets/logos/bitwarden.svg';
      if (text.contains('lastpass')) return 'assets/logos/lastpass.svg';
      if (text.contains('zoom')) return 'assets/logos/zoom.svg';
      if (text.contains('airbnb')) return 'assets/logos/airbnb.svg';
      if (text.contains('uber')) return 'assets/logos/uber.svg';
      if (text.contains('oracle')) return 'assets/logos/oracle.svg';
      if (text.contains('yahoo')) return 'assets/logos/yahoo.svg';
      if (text.contains('tiktok')) return 'assets/logos/tiktok.svg';
      if (text.contains('snapchat')) return 'assets/logos/snapchat.svg';
      if (text.contains('pinterest')) return 'assets/logos/pinterest.svg';
      if (text.contains('jira')) return 'assets/logos/jira.svg';
      if (text.contains('trello')) return 'assets/logos/trello.svg';
      if (text.contains('confluence') || text.contains('atlassian')) {
        return 'assets/logos/atlassian.svg';
      }
      if (text.contains('adobe')) return 'assets/logos/adobe.svg';
      if (text.contains('xiaomi')) return 'assets/logos/xiaomi.svg';
      return null;
    }

    // Match issuer first so accounts like Binance (user@gmail.com) resolve to Binance, not Google.
    final fromIssuer = matchServiceText(issuer, allowEmailDomains: true);
    if (fromIssuer != null) return fromIssuer;

    // Only infer from accountName email domains if issuer is empty/generic.
    if (issuer.isEmpty || issuer == 'account') {
      return matchServiceText(account, allowEmailDomains: true);
    }
    return matchServiceText(account, allowEmailDomains: false);
  }

  String? _resolveFallbackDomain() {
    final issuerLower = widget.issuer.trim().toLowerCase();
    final accountLower = widget.accountName.trim().toLowerCase();
    final combined = '$issuerLower $accountLower';

    for (final entry in _knownServiceDomains.entries) {
      if (combined.contains(entry.key)) {
        return entry.value;
      }
    }

    // Check if issuer looks like a domain (e.g. "rexonspace.in" or "auth.example.com").
    final domainMatch = RegExp(
      r'([a-z0-9\-]+\.[a-z]{2,}(?:\.[a-z]{2,})?)',
    ).firstMatch(issuerLower);
    if (domainMatch != null) {
      return domainMatch.group(1);
    }

    // Fall back to email domain if it's not a generic consumer email host.
    final atIdx = accountLower.lastIndexOf('@');
    if (atIdx >= 0 && atIdx + 1 < accountLower.length) {
      final emailDomain = accountLower.substring(atIdx + 1).trim();
      if (emailDomain.contains('.') &&
          !_genericMailDomains.contains(emailDomain)) {
        return emailDomain;
      }
    }
    return null;
  }

  Future<void> _resolveFaviconIfNeeded() async {
    final key = '${widget.issuer}::${widget.accountName}';
    _resolveKey = key;

    if (_resolveBrandAsset() != null) {
      if (_faviconFile != null || _faviconUrl != null) {
        if (mounted) {
          setState(() {
            _faviconFile = null;
            _faviconUrl = null;
          });
        }
      }
      return;
    }

    final domain = _resolveFallbackDomain();
    if (domain == null) {
      if (_faviconFile != null || _faviconUrl != null) {
        if (mounted) {
          setState(() {
            _faviconFile = null;
            _faviconUrl = null;
          });
        }
      }
      return;
    }

    final rootDomain = ServiceLogoAvatar.extractRootDomain(domain);
    final domains = <String>[
      rootDomain,
      if (domain != rootDomain) domain,
    ];
    final candidateUrls = <String>[
      for (final d in domains) ...[
        'https://www.google.com/s2/favicons?domain=$d&sz=128',
        'https://icon.horse/icon/$d',
        'https://icons.duckduckgo.com/ip3/$d.ico',
      ],
    ];

    for (final url in candidateUrls) {
      final mem = ImageCacheService.getMemoryCached(url);
      if (mem != null && mem.existsSync()) {
        if (mounted && _resolveKey == key) {
          setState(() {
            _faviconUrl = url;
            _faviconFile = mem;
          });
        }
        return;
      }
    }

    if (_missedFaviconDomains.contains(domain)) return;

    var sawTransientError = false;
    for (final url in candidateUrls) {
      final res = await ImageCacheService.getOrFetchWithStatus(url);
      if (!mounted || _resolveKey != key) return;
      if (res.file != null) {
        setState(() {
          _faviconUrl = url;
          _faviconFile = res.file;
        });
        return;
      }
      if (res.status == ImageFetchStatus.transientError) {
        sawTransientError = true;
        break;
      }
    }

    if (!sawTransientError) {
      _missedFaviconDomains.add(domain);
    }
  }

  Color _badgeColor() {
    var hash = 0;
    for (final c in widget.fallbackTitle.codeUnits) {
      hash = (hash * 31 + c) & 0x7fffffff;
    }
    return _badgePalette[hash % _badgePalette.length];
  }

  String _initials() {
    final parts = widget.fallbackTitle
        .trim()
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '2F';
    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isDark = context.isDark;
    final brandAsset = _resolveBrandAsset();
    final boxRadius = BorderRadius.circular(widget.size * 0.32);

    if (brandAsset != null) {
      // Crisp light container ensures both multi-color and dark monochrome brand SVGs stay sharp in dark & light themes.
      return Container(
        width: widget.size,
        height: widget.size,
        padding: EdgeInsets.all(widget.size * 0.16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFFF3F4F6) : Colors.white,
          shape: widget.circular ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: widget.circular ? null : boxRadius,
          border: Border.all(
            color: rx.border.withValues(alpha: isDark ? 0.25 : 0.7),
            width: 0.8,
          ),
        ),
        child: Center(
          child: SvgPicture.asset(
            brandAsset,
            width: widget.size * 0.66,
            height: widget.size * 0.66,
            fit: BoxFit.contain,
          ),
        ),
      );
    }

    if (_faviconFile != null) {
      final activeUrl = _faviconUrl;
      return Container(
        width: widget.size,
        height: widget.size,
        padding: EdgeInsets.all(widget.size * 0.16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFFF3F4F6) : Colors.white,
          shape: widget.circular ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: widget.circular ? null : boxRadius,
          border: Border.all(
            color: rx.border.withValues(alpha: isDark ? 0.25 : 0.7),
            width: 0.8,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(
            widget.circular ? widget.size * 0.4 : widget.size * 0.18,
          ),
          child: Image.file(
            _faviconFile!,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) {
              if (activeUrl != null) {
                unawaited(ImageCacheService.invalidateUrl(activeUrl));
              }
              return _buildMonogramBadge(boxRadius);
            },
          ),
        ),
      );
    }

    return _buildMonogramBadge(boxRadius);
  }

  Widget _buildMonogramBadge(BorderRadius boxRadius) {
    final badge = _badgeColor();
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: badge.withValues(alpha: 0.14),
        shape: widget.circular ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: widget.circular ? null : boxRadius,
      ),
      alignment: Alignment.center,
      child: Text(
        _initials(),
        style: TextStyle(
          fontFamily: AppTheme.headerFont,
          fontSize: widget.size * 0.34,
          fontWeight: FontWeight.w700,
          color: badge,
        ),
      ),
    );
  }
}
