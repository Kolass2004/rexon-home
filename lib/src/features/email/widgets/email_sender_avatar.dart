import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/services/image_cache_service.dart';
import 'package:rexon_home/src/features/authenticator/widgets/service_logo_avatar.dart';
import 'package:rexon_home/src/features/email/models/email_models.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';

/// Circular email sender avatar supporting:
/// 1. Signed-in user Google photo
/// 2. Gravatar profile photo (for any email address)
/// 3. Company/organization brand SVGs & domain favicons via [ServiceLogoAvatar]
/// 4. Colored One UI monogram fallback
class EmailSenderAvatar extends ConsumerStatefulWidget {
  final String fromRaw;
  final double size;

  const EmailSenderAvatar({
    super.key,
    required this.fromRaw,
    this.size = 42,
  });

  @override
  ConsumerState<EmailSenderAvatar> createState() => _EmailSenderAvatarState();
}

class _EmailSenderAvatarState extends ConsumerState<EmailSenderAvatar> {
  static final Set<String> _missedGravatarEmails = <String>{};

  static const _personalWebmailDomains = <String>{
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

  static const _palette = [
    Color(0xFF3E82F7),
    Color(0xFF1DB974),
    Color(0xFFE58E26),
    Color(0xFF8B6AF8),
    Color(0xFF00A8B5),
    Color(0xFFE05263),
  ];

  File? _photoFile;
  String? _activeKey;

  @override
  void initState() {
    super.initState();
    unawaited(_resolveAvatar());
  }

  @override
  void didUpdateWidget(covariant EmailSenderAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fromRaw != widget.fromRaw) {
      _photoFile = null;
      unawaited(_resolveAvatar());
    }
  }

  Future<void> _resolveAvatar() async {
    final senderEmail = parseSenderEmail(widget.fromRaw).toLowerCase();
    final key = '${widget.fromRaw}::$senderEmail';
    _activeKey = key;

    if (senderEmail.isEmpty || !senderEmail.contains('@')) return;

    // 1. Self Google account photo if sender matches user's own address
    final auth = ref.read(googleAuthProvider);
    if (auth.effectiveEmail.trim().toLowerCase() == senderEmail) {
      final selfUrl = auth.effectivePhotoUrl;
      if (selfUrl != null && selfUrl.startsWith('http')) {
        final mem = ImageCacheService.getMemoryCached(selfUrl);
        if (mem != null && mem.existsSync()) {
          if (mounted && _activeKey == key) setState(() => _photoFile = mem);
          return;
        }
        final fetched = await ImageCacheService.getOrFetch(selfUrl);
        if (mounted && _activeKey == key && fetched != null) {
          setState(() => _photoFile = fetched);
          return;
        }
      }
    }

    // 2. Gravatar profile photo (`d=404` returns cleanly without placeholder)
    if (!_missedGravatarEmails.contains(senderEmail)) {
      final hash = md5.convert(utf8.encode(senderEmail)).toString();
      final gravatarUrl = 'https://www.gravatar.com/avatar/$hash?d=404&s=128';
      final mem = ImageCacheService.getMemoryCached(gravatarUrl);
      if (mem != null && mem.existsSync()) {
        if (mounted && _activeKey == key) setState(() => _photoFile = mem);
        return;
      }
      final fetched = await ImageCacheService.getOrFetch(gravatarUrl);
      if (!mounted || _activeKey != key) return;
      if (fetched != null) {
        setState(() => _photoFile = fetched);
        return;
      } else {
        _missedGravatarEmails.add(senderEmail);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final senderName = parseSenderName(widget.fromRaw);
    final senderEmail = parseSenderEmail(widget.fromRaw).toLowerCase();

    if (_photoFile != null) {
      return ClipOval(
        child: Image.file(
          _photoFile!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => _buildFallback(senderName, senderEmail),
        ),
      );
    }

    return _buildFallback(senderName, senderEmail);
  }

  Widget _buildFallback(String senderName, String senderEmail) {
    final size = widget.size;
    final atIdx = senderEmail.lastIndexOf('@');
    final domain = (atIdx >= 0 && atIdx + 1 < senderEmail.length)
        ? senderEmail.substring(atIdx + 1)
        : '';

    // For company / custom domains (GitHub, Google, Stripe, etc.), delegate to
    // ServiceLogoAvatar inside a clean circle to display brand SVGs & favicons.
    if (domain.isNotEmpty && !_personalWebmailDomains.contains(domain)) {
      return ServiceLogoAvatar(
        issuer: senderName,
        accountName: senderEmail,
        fallbackTitle: senderName.isNotEmpty ? senderName : domain,
        size: size,
        circular: true,
      );
    }

    final letter = senderName.isNotEmpty ? senderName[0].toUpperCase() : '?';
    final color = _palette[senderName.hashCode.abs() % _palette.length];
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
