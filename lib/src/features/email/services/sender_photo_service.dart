import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:rexon_home/src/core/services/image_cache_service.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';

/// Incremented whenever new sender profile photos are resolved so avatars rebuild.
final senderPhotoVersionProvider = StateProvider<int>((ref) => 0);

/// Resolves real profile pictures for email senders via:
/// 1. Android local/Google-synced Contacts (`ContactsContract`) when granted
/// 2. Google People API (`people/me/connections` + `otherContacts`) when granted
class SenderPhotoService {
  SenderPhotoService._();
  static final SenderPhotoService instance = SenderPhotoService._();

  static const _contactsChannel = MethodChannel('rexon_home/contacts');
  static const _peopleBase = 'https://people.googleapis.com/v1';

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
    ),
  );

  final Map<String, String> _remotePhotoUrls = {};
  final Map<String, String> _devicePhotoPaths = {};
  final Set<String> _checkedDeviceEmails = {};
  final Set<String> _lookedUpPeopleEmails = {};
  bool _cacheLoaded = false;
  bool _peopleBulkSynced = false;
  bool _peopleWarmedUp = false;
  bool _peopleApiUnavailable = false;
  bool? _deviceContactsPermGranted;
  bool _syncing = false;

  bool get peopleApiUnavailable => _peopleApiUnavailable;

  File? getLocalPhotoFileSync(String email) {
    final norm = email.trim().toLowerCase();
    final path = _devicePhotoPaths[norm];
    if (path == null || path.isEmpty) return null;
    final f = File(path);
    return f.existsSync() ? f : null;
  }

  String? getRemotePhotoUrlSync(String email) {
    final norm = email.trim().toLowerCase();
    return _remotePhotoUrls[norm];
  }

  Future<void> _ensureDiskLoaded() async {
    if (_cacheLoaded) return;
    _cacheLoaded = true;
    try {
      final support = await getApplicationSupportDirectory();
      final file = File('${support.path}/email_cache_v2/sender_photos.json');
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map<String, dynamic>) {
        final urls = decoded['urls'];
        if (urls is Map) {
          for (final entry in urls.entries) {
            final k = entry.key.toString().trim().toLowerCase();
            final v = entry.value.toString().trim();
            if (k.contains('@') && v.startsWith('http')) {
              _remotePhotoUrls[k] = v;
            }
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _saveDiskCache() async {
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory('${support.path}/email_cache_v2');
      if (!await dir.exists()) await dir.create(recursive: true);
      final file = File('${dir.path}/sender_photos.json');
      await file.writeAsString(
        jsonEncode({'urls': _remotePhotoUrls}),
        flush: false,
      );
    } catch (_) {}
  }

  Future<bool> hasAnyContactsAccess(GoogleAuthState auth) async {
    if (auth.hasContactsScope && !_peopleApiUnavailable) return true;
    try {
      return await Permission.contacts.isGranted;
    } catch (_) {
      return false;
    }
  }

  /// Extracts non-default photo URL from a People API `Person` object.
  @visibleForTesting
  static String? extractPersonPhotoUrl(Map<String, dynamic> person) {
    final photos = person['photos'] as List<dynamic>? ?? const [];
    String? fallbackUrl;
    for (final raw in photos) {
      if (raw is! Map) continue;
      final url = (raw['url'] as String? ?? '').trim();
      if (!url.startsWith('http')) continue;
      if (raw['default'] == true) continue;
      final meta = raw['metadata'];
      if (meta is Map && meta['primary'] == true) {
        return url;
      }
      fallbackUrl ??= url;
    }
    return fallbackUrl;
  }

  void _ingestPeopleList(List<dynamic> people, bool Function(String) onNew) {
    for (final p in people) {
      if (p is! Map) continue;
      final person = Map<String, dynamic>.from(p);
      final url = extractPersonPhotoUrl(person);
      if (url == null || url.isEmpty) continue;
      final emails = person['emailAddresses'] as List<dynamic>? ?? const [];
      for (final e in emails) {
        if (e is! Map) continue;
        final val = (e['value'] as String? ?? '').trim().toLowerCase();
        if (val.contains('@')) {
          if (_remotePhotoUrls[val] != url) {
            _remotePhotoUrls[val] = url;
            onNew(val);
          }
        }
      }
    }
  }

  Future<void> prefetchFromRef(WidgetRef ref, List<String> rawEmails) async {
    final notifier = ref.read(googleAuthProvider.notifier);
    final auth = ref.read(googleAuthProvider);
    void bump() {
      try {
        ref.read(senderPhotoVersionProvider.notifier).state++;
      } catch (_) {}
    }
    await prefetch(
      emails: rawEmails,
      authState: auth,
      getContactsHeaders: ({bool promptIfUnauthorized = false}) =>
          notifier.getContactsAuthHeaders(
        promptIfUnauthorized: promptIfUnauthorized,
      ),
      onUpdated: bump,
    );
  }

  /// Requests Google Contacts and/or Android Contacts permission and refreshes photos.
  Future<bool> requestAccessAndSync(
    WidgetRef ref, {
    required List<String> visibleEmails,
  }) async {
    final authCtrl = ref.read(googleAuthProvider.notifier);
    var anyGranted = false;

    try {
      final okGoogle = await authCtrl.authorizeContacts();
      if (okGoogle) anyGranted = true;
    } catch (_) {}

    try {
      final perm = await Permission.contacts.request();
      if (perm.isGranted) anyGranted = true;
    } catch (_) {}

    if (anyGranted) {
      _peopleApiUnavailable = false;
      _peopleBulkSynced = false;
      _checkedDeviceEmails.clear();
      _deviceContactsPermGranted = null;
      _lookedUpPeopleEmails.clear();
      await prefetchFromRef(ref, visibleEmails);
    }
    return anyGranted;
  }

  Future<void> prefetch({
    required List<String> emails,
    required GoogleAuthState authState,
    required Future<Map<String, String>?> Function({bool promptIfUnauthorized})
        getContactsHeaders,
    required VoidCallback onUpdated,
  }) async {
    if (_syncing) return;
    _syncing = true;
    var changed = false;
    try {
      await _ensureDiskLoaded();
      final cleaned = emails
          .map((e) => e.trim().toLowerCase())
          .where((e) => e.contains('@'))
          .toSet()
          .toList();
      if (cleaned.isEmpty) return;

      // 1. Device local/Google-synced Contacts (works immediately when granted).
      try {
        final missingLocal = cleaned
            .where((e) =>
                !_devicePhotoPaths.containsKey(e) &&
                !_checkedDeviceEmails.contains(e))
            .toList();
        if (missingLocal.isNotEmpty) {
          _deviceContactsPermGranted ??= await Permission.contacts.isGranted;
        }
        if (missingLocal.isNotEmpty && _deviceContactsPermGranted == true) {
          _checkedDeviceEmails.addAll(missingLocal);
          final res = await _contactsChannel.invokeMapMethod<String, dynamic>(
            'lookupEmailPhotos',
            {'emails': missingLocal},
          );
          if (res != null) {
            for (final entry in res.entries) {
              final k = entry.key.trim().toLowerCase();
              final v = entry.value?.toString() ?? '';
              if (k.isNotEmpty && v.isNotEmpty && _devicePhotoPaths[k] != v) {
                _devicePhotoPaths[k] = v;
                changed = true;
              }
            }
          }
        }
      } catch (_) {}

      // 2. Google People API (connections + otherContacts with READ_SOURCE_TYPE_PROFILE).
      if (authState.isSignedIn &&
          authState.hasContactsScope &&
          !_peopleApiUnavailable) {
        final headers = await getContactsHeaders(promptIfUnauthorized: false);
        if (headers != null) {
          if (!_peopleBulkSynced) {
            _peopleBulkSynced = true;
            await _syncPeopleLists(headers, (_) => changed = true);
          }
          // Search individually for any unresolved emails not in bulk lists.
          final unresolved = cleaned
              .where((e) =>
                  !_devicePhotoPaths.containsKey(e) &&
                  !_remotePhotoUrls.containsKey(e) &&
                  !_lookedUpPeopleEmails.contains(e))
              .take(12)
              .toList();
          if (unresolved.isNotEmpty) {
            await _searchUnresolvedPeople(
              headers,
              unresolved,
              (_) => changed = true,
            );
          }
        }
      }

      if (changed) {
        unawaited(_saveDiskCache());
        for (final url in _remotePhotoUrls.values.take(25)) {
          unawaited(ImageCacheService.getOrFetch(url));
        }
        onUpdated();
      }
    } finally {
      _syncing = false;
    }
  }

  Future<void> _syncPeopleLists(
    Map<String, String> headers,
    void Function(String email) markChanged,
  ) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '$_peopleBase/people/me/connections',
        queryParameters: const {
          'personFields': 'emailAddresses,photos',
          'sources': ['READ_SOURCE_TYPE_CONTACT', 'READ_SOURCE_TYPE_PROFILE'],
          'pageSize': 300,
        },
        options: Options(headers: headers),
      );
      final conns = res.data?['connections'] as List<dynamic>? ?? const [];
      _ingestPeopleList(conns, (email) {
        markChanged(email);
        return true;
      });
    } on DioException catch (e) {
      if (e.response?.statusCode == 403) {
        _peopleApiUnavailable = true;
        return;
      }
    } catch (_) {}

    if (_peopleApiUnavailable) return;

    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '$_peopleBase/otherContacts',
        queryParameters: const {
          'readMask': 'emailAddresses,photos',
          'sources': ['READ_SOURCE_TYPE_CONTACT', 'READ_SOURCE_TYPE_PROFILE'],
          'pageSize': 300,
        },
        options: Options(headers: headers),
      );
      final others = res.data?['otherContacts'] as List<dynamic>? ?? const [];
      _ingestPeopleList(others, (email) {
        markChanged(email);
        return true;
      });
    } on DioException catch (e) {
      if (e.response?.statusCode == 403) {
        _peopleApiUnavailable = true;
      }
    } catch (_) {}
  }

  Future<void> _searchUnresolvedPeople(
    Map<String, String> headers,
    List<String> emails,
    void Function(String email) markChanged,
  ) async {
    if (!_peopleWarmedUp) {
      _peopleWarmedUp = true;
      try {
        await _dio.get<Map<String, dynamic>>(
          '$_peopleBase/otherContacts:search',
          queryParameters: const {'query': '', 'readMask': 'emailAddresses,photos'},
          options: Options(headers: headers),
        );
      } catch (_) {}
    }

    for (final email in emails) {
      if (_peopleApiUnavailable) break;
      _lookedUpPeopleEmails.add(email);
      try {
        final res = await _dio.get<Map<String, dynamic>>(
          '$_peopleBase/people:searchContacts',
          queryParameters: {
            'query': email,
            'readMask': 'emailAddresses,photos',
            'sources': const ['READ_SOURCE_TYPE_CONTACT', 'READ_SOURCE_TYPE_PROFILE'],
          },
          options: Options(headers: headers),
        );
        final results = res.data?['results'] as List<dynamic>? ?? const [];
        for (final r in results) {
          if (r is Map && r['person'] is Map) {
            _ingestPeopleList([r['person']], (e) {
              markChanged(e);
              return true;
            });
          }
        }
      } on DioException catch (e) {
        if (e.response?.statusCode == 403) {
          _peopleApiUnavailable = true;
          break;
        }
      } catch (_) {}

      if (_remotePhotoUrls.containsKey(email) || _peopleApiUnavailable) continue;
      try {
        final res = await _dio.get<Map<String, dynamic>>(
          '$_peopleBase/otherContacts:search',
          queryParameters: {
            'query': email,
            'readMask': 'emailAddresses,photos',
          },
          options: Options(headers: headers),
        );
        final results = res.data?['results'] as List<dynamic>? ?? const [];
        for (final r in results) {
          if (r is Map && r['person'] is Map) {
            _ingestPeopleList([r['person']], (e) {
              markChanged(e);
              return true;
            });
          }
        }
      } catch (_) {}
    }
  }
}
