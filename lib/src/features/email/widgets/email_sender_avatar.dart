import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/services/image_cache_service.dart';
import 'package:rexon_home/src/features/authenticator/widgets/service_logo_avatar.dart';
import 'package:rexon_home/src/features/email/models/email_models.dart';
import 'package:rexon_home/src/features/email/services/sender_photo_service.dart';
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
  String? _photoUrl;
  String? _activeKey;
  String? _lastAuthEmail;
  String? _lastAuthPhotoUrl;

  int _lastPhotoVersion = -1;

  @override
  void initState() {
    super.initState();
    _seedMemoryAvatar();
    unawaited(_resolveAvatar());
  }

  @override
  void didUpdateWidget(covariant EmailSenderAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fromRaw != widget.fromRaw) {
      _photoFile = null;
      _photoUrl = null;
      _seedMemoryAvatar();
      unawaited(_resolveAvatar());
    }
  }

  void _seedMemoryAvatar() {
    final senderEmail = parseSenderEmail(widget.fromRaw).toLowerCase();
    if (senderEmail.isEmpty || !senderEmail.contains('@')) return;

    final deviceFile =
        SenderPhotoService.instance.getLocalPhotoFileSync(senderEmail);
    if (deviceFile != null) {
      _photoFile = deviceFile;
      _photoUrl = null;
      return;
    }

    final contactUrl =
        SenderPhotoService.instance.getRemotePhotoUrlSync(senderEmail);
    if (contactUrl != null) {
      final mem = ImageCacheService.getMemoryCached(contactUrl);
      if (mem != null && mem.existsSync()) {
        _photoFile = mem;
        _photoUrl = contactUrl;
        return;
      }
    }

    final auth = ref.read(googleAuthProvider);
    if (auth.effectiveEmail.trim().toLowerCase() == senderEmail) {
      final selfUrl = auth.effectivePhotoUrl;
      if (selfUrl != null && selfUrl.startsWith('http')) {
        final mem = ImageCacheService.getMemoryCached(selfUrl);
        if (mem != null && mem.existsSync()) {
          _photoFile = mem;
          _photoUrl = selfUrl;
          return;
        }
      }
    }
    final hash = md5.convert(utf8.encode(senderEmail)).toString();
    final gravatarUrl = 'https://www.gravatar.com/avatar/$hash?d=404&s=128';
    final mem = ImageCacheService.getMemoryCached(gravatarUrl);
    if (mem != null && mem.existsSync()) {
      _photoFile = mem;
      _photoUrl = gravatarUrl;
    }
  }

  Future<void> _resolveAvatar() async {
    final senderEmail = parseSenderEmail(widget.fromRaw).toLowerCase();
    final key = '${widget.fromRaw}::$senderEmail';
    _activeKey = key;

    if (senderEmail.isEmpty || !senderEmail.contains('@')) return;

    // 1. Device contact photo (ContactsContract)
    final deviceFile =
        SenderPhotoService.instance.getLocalPhotoFileSync(senderEmail);
    if (deviceFile != null) {
      if (mounted && _activeKey == key) {
        setState(() {
          _photoFile = deviceFile;
          _photoUrl = null;
        });
      }
      return;
    }

    // 2. Google People API resolved contact/correspondent photo URL
    final contactUrl =
        SenderPhotoService.instance.getRemotePhotoUrlSync(senderEmail);
    if (contactUrl != null && contactUrl.startsWith('http')) {
      final mem = ImageCacheService.getMemoryCached(contactUrl);
      if (mem != null && mem.existsSync()) {
        if (mounted && _activeKey == key) {
          setState(() {
            _photoFile = mem;
            _photoUrl = contactUrl;
          });
        }
        return;
      }
      final res = await ImageCacheService.getOrFetchWithStatus(contactUrl);
      if (mounted && _activeKey == key && res.file != null) {
        setState(() {
          _photoFile = res.file;
          _photoUrl = contactUrl;
        });
        return;
      }
    }

    // 3. Self Google account photo if sender matches user's own address
    final auth = ref.read(googleAuthProvider);
    _lastAuthEmail = auth.effectiveEmail;
    _lastAuthPhotoUrl = auth.effectivePhotoUrl;
    if (auth.effectiveEmail.trim().toLowerCase() == senderEmail) {
      final selfUrl = auth.effectivePhotoUrl;
      if (selfUrl != null && selfUrl.startsWith('http')) {
        final mem = ImageCacheService.getMemoryCached(selfUrl);
        if (mem != null && mem.existsSync()) {
          if (mounted && _activeKey == key) {
            setState(() {
              _photoFile = mem;
              _photoUrl = selfUrl;
            });
          }
          return;
        }
        final res = await ImageCacheService.getOrFetchWithStatus(selfUrl);
        if (mounted && _activeKey == key && res.file != null) {
          setState(() {
            _photoFile = res.file;
            _photoUrl = selfUrl;
          });
          return;
        }
      }
    }

    // 4. Gravatar profile photo (`d=404` returns cleanly without placeholder)
    if (!_missedGravatarEmails.contains(senderEmail)) {
      final hash = md5.convert(utf8.encode(senderEmail)).toString();
      final gravatarUrl = 'https://www.gravatar.com/avatar/$hash?d=404&s=128';
      final mem = ImageCacheService.getMemoryCached(gravatarUrl);
      if (mem != null && mem.existsSync()) {
        if (mounted && _activeKey == key) {
          setState(() {
            _photoFile = mem;
            _photoUrl = gravatarUrl;
          });
        }
        return;
      }
      final res = await ImageCacheService.getOrFetchWithStatus(gravatarUrl);
      if (!mounted || _activeKey != key) return;
      if (res.file != null) {
        setState(() {
          _photoFile = res.file;
          _photoUrl = gravatarUrl;
        });
        return;
      } else if (res.status == ImageFetchStatus.notFound) {
        // Only suppress retries on genuine 404, never on transient offline failures.
        _missedGravatarEmails.add(senderEmail);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authEmail =
        ref.watch(googleAuthProvider.select((s) => s.effectiveEmail));
    final authPhoto =
        ref.watch(googleAuthProvider.select((s) => s.effectivePhotoUrl));
    final photoVer = ref.watch(senderPhotoVersionProvider);
    if (authEmail != _lastAuthEmail ||
        authPhoto != _lastAuthPhotoUrl ||
        photoVer != _lastPhotoVersion) {
      _lastAuthEmail = authEmail;
      _lastAuthPhotoUrl = authPhoto;
      _lastPhotoVersion = photoVer;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_resolveAvatar());
      });
    }

    final size = widget.size;
    final senderName = parseSenderName(widget.fromRaw);
    final senderEmail = parseSenderEmail(widget.fromRaw).toLowerCase();

    if (_photoFile != null) {
      final activeUrl = _photoUrl;
      return ClipOval(
        child: Image.file(
          _photoFile!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) {
            if (activeUrl != null) {
              unawaited(ImageCacheService.invalidateUrl(activeUrl));
            }
            return _buildFallback(senderName, senderEmail);
          },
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
