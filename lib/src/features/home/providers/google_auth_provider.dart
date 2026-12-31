import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:rexon_home/src/core/services/firebase_sync_service.dart';
import 'package:rexon_home/src/core/services/image_cache_service.dart';
import 'package:rexon_home/src/features/home/services/background_sync_service.dart';

const String kFirebaseWebClientId =
    '598240187955-nicf7dmprv7bsaphpq7u47q2c2jg1f2t.apps.googleusercontent.com';

const List<String> kGoogleApiScopes = <String>[
  'https://www.googleapis.com/auth/calendar.readonly',
  'https://www.googleapis.com/auth/gmail.readonly',
];

const List<String> kGoogleDriveScopes = <String>[
  'https://www.googleapis.com/auth/drive',
];

const List<String> kGmailModifyScopes = <String>[
  'https://www.googleapis.com/auth/gmail.modify',
];

const List<String> kGoogleContactsScopes = <String>[
  'https://www.googleapis.com/auth/contacts.readonly',
  'https://www.googleapis.com/auth/contacts.other.readonly',
];

const List<String> kAllGoogleScopes = <String>[
  ...kGoogleApiScopes,
  ...kGoogleDriveScopes,
  ...kGmailModifyScopes,
  ...kGoogleContactsScopes,
];

class GoogleAuthState {
  final GoogleSignInAccount? user;
  final String? email;
  final String? displayName;
  final String? userId;
  final String? photoUrl;
  final String? firebaseUid;
  final bool hasScopes;
  final bool hasDriveScope;
  final bool hasGmailModifyScope;
  final bool hasContactsScope;
  final bool isBusy;
  final bool isRestoring;
  final String? error;

  const GoogleAuthState({
    this.user,
    this.email,
    this.displayName,
    this.userId,
    this.photoUrl,
    this.firebaseUid,
    this.hasScopes = false,
    this.hasDriveScope = false,
    this.hasGmailModifyScope = false,
    this.hasContactsScope = false,
    this.isBusy = false,
    this.isRestoring = true,
    this.error,
  });

  bool get isSignedIn =>
      user != null || (email != null && email!.isNotEmpty);

  bool get isFirebaseLinked =>
      firebaseUid != null && firebaseUid!.isNotEmpty;

  String get effectiveEmail => user?.email ?? email ?? '';

  String? get effectiveDisplayName => user?.displayName ?? displayName;

  String? get effectivePhotoUrl => user?.photoUrl ?? photoUrl;

  GoogleAuthState copyWith({
    GoogleSignInAccount? user,
    bool clearUser = false,
    String? email,
    String? displayName,
    String? userId,
    String? photoUrl,
    String? firebaseUid,
    bool? hasScopes,
    bool? hasDriveScope,
    bool? hasGmailModifyScope,
    bool? hasContactsScope,
    bool? isBusy,
    bool? isRestoring,
    String? error,
    bool clearError = false,
  }) {
    return GoogleAuthState(
      user: clearUser ? null : (user ?? this.user),
      email: clearUser ? null : (email ?? this.email),
      displayName: clearUser ? null : (displayName ?? this.displayName),
      userId: clearUser ? null : (userId ?? this.userId),
      photoUrl: clearUser ? null : (photoUrl ?? this.photoUrl),
      firebaseUid: clearUser ? null : (firebaseUid ?? this.firebaseUid),
      hasScopes: hasScopes ?? this.hasScopes,
      hasDriveScope: clearUser ? false : (hasDriveScope ?? this.hasDriveScope),
      hasGmailModifyScope: clearUser
          ? false
          : (hasGmailModifyScope ?? this.hasGmailModifyScope),
      hasContactsScope:
          clearUser ? false : (hasContactsScope ?? this.hasContactsScope),
      isBusy: isBusy ?? this.isBusy,
      isRestoring: isRestoring ?? this.isRestoring,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class GoogleAuthNotifier extends StateNotifier<GoogleAuthState> {
  static const _storage = FlutterSecureStorage();
  static const _savedAccountKey = 'rexon_home_google_account_v1';

  StreamSubscription<GoogleSignInAuthenticationEvent>? _authSub;
  bool _initialized = false;

  GoogleAuthNotifier() : super(const GoogleAuthState()) {
    _init();
  }

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await GoogleSignIn.instance.initialize(
      serverClientId: kFirebaseWebClientId,
    );
    _authSub ??= GoogleSignIn.instance.authenticationEvents.listen(
      _onAuthEvent,
      onError: (_) {},
    );
    _initialized = true;
  }

  Future<void> _init() async {
    try {
      // Read saved session first so UI can render cached data without flashing
      // a "Connect Google" prompt while Play Services initializes.
      final raw = await _storage.read(key: _savedAccountKey);
      String? savedEmail;
      String? savedName;
      String? savedId;
      String? savedPhotoUrl;
      var savedDriveScope = false;
      var savedGmailModifyScope = false;
      var savedContactsScope = false;
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          savedEmail = decoded['email'] as String?;
          savedName = decoded['displayName'] as String?;
          savedId = decoded['id'] as String?;
          savedPhotoUrl = decoded['photoUrl'] as String?;
          savedPhotoUrl ??= FirebaseSyncService.currentPhotoUrl;
          savedDriveScope = decoded['hasDriveScope'] == true;
          savedGmailModifyScope = decoded['hasGmailModifyScope'] == true;
          savedContactsScope = decoded['hasContactsScope'] == true;
          if (savedEmail != null && savedEmail.isNotEmpty) {
            state = GoogleAuthState(
              email: savedEmail,
              displayName: savedName,
              userId: savedId,
              photoUrl: savedPhotoUrl,
              firebaseUid: FirebaseSyncService.currentUid,
              hasScopes: true,
              hasDriveScope: savedDriveScope,
              hasGmailModifyScope: savedGmailModifyScope,
              hasContactsScope: savedContactsScope,
              isRestoring: false,
            );
          }
        }
      }

      await _ensureInitialized();
      if (savedEmail == null || savedEmail.isEmpty) {
        state = state.copyWith(
          firebaseUid: FirebaseSyncService.currentUid,
          isRestoring: false,
        );
        return;
      }

      final accessToken = await _fetchAccessToken(
        email: savedEmail,
        userId: savedId,
        promptIfUnauthorized: false,
      );

      String? driveToken;
      try {
        driveToken = await _fetchAccessToken(
          email: savedEmail,
          userId: savedId,
          scopes: kGoogleDriveScopes,
          promptIfUnauthorized: false,
        );
      } catch (_) {}
      final driveGranted =
          (driveToken != null && driveToken.isNotEmpty) || savedDriveScope;

      String? gmailModifyToken;
      try {
        gmailModifyToken = await _fetchAccessToken(
          email: savedEmail,
          userId: savedId,
          scopes: kGmailModifyScopes,
          promptIfUnauthorized: false,
        );
      } catch (_) {}
      final gmailModifyGranted =
          (gmailModifyToken != null && gmailModifyToken.isNotEmpty) ||
              savedGmailModifyScope;

      String? contactsToken;
      try {
        contactsToken = await _fetchAccessToken(
          email: savedEmail,
          userId: savedId,
          scopes: kGoogleContactsScopes,
          promptIfUnauthorized: false,
        );
      } catch (_) {}
      final contactsGranted =
          (contactsToken != null && contactsToken.isNotEmpty) ||
              savedContactsScope;

      var fbUid = FirebaseSyncService.currentUid;
      if (fbUid == null && accessToken != null && accessToken.isNotEmpty) {
        fbUid = await FirebaseSyncService.signInWithGoogleTokens(
          accessToken: accessToken,
        );
      }

      var resolvedPhoto = savedPhotoUrl ?? FirebaseSyncService.currentPhotoUrl;
      if ((resolvedPhoto == null || resolvedPhoto.isEmpty) &&
          accessToken != null &&
          accessToken.isNotEmpty) {
        resolvedPhoto = await _fetchGoogleProfilePicture(accessToken);
      }
      if (resolvedPhoto != null &&
          resolvedPhoto.isNotEmpty &&
          resolvedPhoto != savedPhotoUrl) {
        await _persistAccount(
          email: savedEmail,
          displayName: savedName,
          userId: savedId,
          photoUrl: resolvedPhoto,
        );
      }
      if (resolvedPhoto != null && resolvedPhoto.isNotEmpty) {
        unawaited(ImageCacheService.getOrFetch(resolvedPhoto));
      }

      state = GoogleAuthState(
        email: savedEmail,
        displayName: savedName,
        userId: savedId,
        photoUrl: resolvedPhoto,
        firebaseUid: fbUid,
        hasScopes: accessToken != null,
        hasDriveScope: driveGranted,
        hasGmailModifyScope: gmailModifyGranted,
        hasContactsScope: contactsGranted,
        isRestoring: false,
      );
    } catch (_) {
      state = state.copyWith(isRestoring: false);
    }
  }

  Future<String?> _fetchGoogleProfilePicture(String accessToken) async {
    try {
      final res = await Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 6),
        ),
      ).get<Map<String, dynamic>>(
        'https://www.googleapis.com/oauth2/v2/userinfo',
        options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
      );
      final pic = res.data?['picture'] as String?;
      return (pic != null && pic.trim().isNotEmpty) ? pic.trim() : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistAccount({
    required String email,
    String? displayName,
    String? userId,
    String? photoUrl,
    bool? hasDriveScope,
    bool? hasGmailModifyScope,
    bool? hasContactsScope,
  }) async {
    try {
      await _storage.write(
        key: _savedAccountKey,
        value: jsonEncode({
          'email': email,
          'displayName': displayName,
          'id': userId,
          if (photoUrl != null && photoUrl.isNotEmpty) 'photoUrl': photoUrl,
          'hasDriveScope': hasDriveScope ?? state.hasDriveScope,
          'hasGmailModifyScope':
              hasGmailModifyScope ?? state.hasGmailModifyScope,
          'hasContactsScope': hasContactsScope ?? state.hasContactsScope,
        }),
      );
    } catch (_) {}
  }

  Future<String?> _fetchAccessToken({
    String? email,
    String? userId,
    List<String> scopes = kGoogleApiScopes,
    required bool promptIfUnauthorized,
  }) async {
    final tokens = await GoogleSignInPlatform.instance
        .clientAuthorizationTokensForScopes(
      ClientAuthorizationTokensForScopesParameters(
        request: AuthorizationRequestDetails(
          scopes: scopes,
          userId: userId,
          email: email,
          promptIfUnauthorized: promptIfUnauthorized,
        ),
      ),
    );
    return tokens?.accessToken;
  }

  Future<void> _onAuthEvent(GoogleSignInAuthenticationEvent event) async {
    final user = switch (event) {
      GoogleSignInAuthenticationEventSignIn() => event.user,
      GoogleSignInAuthenticationEventSignOut() => null,
    };

    if (user == null) {
      await _storage.delete(key: _savedAccountKey);
      state = const GoogleAuthState(isRestoring: false);
      return;
    }

    await _persistAccount(
      email: user.email,
      displayName: user.displayName,
      userId: user.id,
      photoUrl: user.photoUrl ?? FirebaseSyncService.currentPhotoUrl,
    );

    var granted = false;
    var driveGranted = false;
    var gmailModifyGranted = false;
    var contactsGranted = false;
    String? accessToken;
    try {
      final auth =
          await user.authorizationClient.authorizationForScopes(kGoogleApiScopes);
      accessToken = auth?.accessToken;
      granted = auth != null;
    } catch (_) {}
    try {
      final driveAuth = await user.authorizationClient
          .authorizationForScopes(kGoogleDriveScopes);
      driveGranted = driveAuth != null;
    } catch (_) {}
    try {
      final mailModAuth = await user.authorizationClient
          .authorizationForScopes(kGmailModifyScopes);
      gmailModifyGranted = mailModAuth != null;
    } catch (_) {}
    try {
      final contactsAuth = await user.authorizationClient
          .authorizationForScopes(kGoogleContactsScopes);
      contactsGranted = contactsAuth != null;
    } catch (_) {}

    final fbUid = await FirebaseSyncService.signInWithGoogleTokens(
      idToken: user.authentication.idToken,
      accessToken: accessToken,
    );

    final photo = user.photoUrl ?? FirebaseSyncService.currentPhotoUrl;
    if (photo != null && photo.isNotEmpty) {
      unawaited(ImageCacheService.getOrFetch(photo));
    }

    state = state.copyWith(
      user: user,
      email: user.email,
      displayName: user.displayName,
      userId: user.id,
      photoUrl: photo,
      firebaseUid: fbUid ?? FirebaseSyncService.currentUid,
      hasScopes: granted,
      hasDriveScope: driveGranted,
      hasGmailModifyScope: gmailModifyGranted,
      hasContactsScope: contactsGranted,
      isBusy: false,
      clearError: true,
    );
  }

  Future<void> signIn() async {
    state = state.copyWith(isBusy: true, clearError: true);
    try {
      await _ensureInitialized();

      final account = await GoogleSignIn.instance.authenticate(
        scopeHint: kAllGoogleScopes,
      );
      await _persistAccount(
        email: account.email,
        displayName: account.displayName,
        userId: account.id,
        photoUrl: account.photoUrl,
      );

      var granted = false;
      var driveGranted = false;
      var gmailModifyGranted = false;
      var contactsGranted = false;
      String? accessToken;
      try {
        final existing = await account.authorizationClient
            .authorizationForScopes(kAllGoogleScopes);
        if (existing != null) {
          accessToken = existing.accessToken;
          granted = true;
          driveGranted = true;
          gmailModifyGranted = true;
          contactsGranted = true;
        } else {
          final auth =
              await account.authorizationClient.authorizeScopes(kAllGoogleScopes);
          accessToken = auth.accessToken;
          granted = true;
          driveGranted = true;
          gmailModifyGranted = true;
          contactsGranted = true;
        }
      } catch (e) {
        final fbUid = await FirebaseSyncService.signInWithGoogleTokens(
          idToken: account.authentication.idToken,
        );
        state = state.copyWith(
          user: account,
          email: account.email,
          displayName: account.displayName,
          userId: account.id,
          photoUrl: account.photoUrl ?? FirebaseSyncService.currentPhotoUrl,
          firebaseUid: fbUid ?? FirebaseSyncService.currentUid,
          hasScopes: false,
          isBusy: false,
          error: _formatError(e),
        );
        return;
      }

      final fbUid = await FirebaseSyncService.signInWithGoogleTokens(
        idToken: account.authentication.idToken,
        accessToken: accessToken,
      );

      final resolvedPhoto =
          account.photoUrl ?? FirebaseSyncService.currentPhotoUrl;
      if (resolvedPhoto != null && resolvedPhoto.isNotEmpty) {
        await _persistAccount(
          email: account.email,
          displayName: account.displayName,
          userId: account.id,
          photoUrl: resolvedPhoto,
        );
        unawaited(ImageCacheService.getOrFetch(resolvedPhoto));
      }

      if ((driveGranted || gmailModifyGranted || contactsGranted) &&
          state.email != null &&
          state.email!.isNotEmpty) {
        await _persistAccount(
          email: account.email,
          displayName: account.displayName,
          userId: account.id,
          photoUrl: resolvedPhoto,
          hasDriveScope: driveGranted,
          hasGmailModifyScope: gmailModifyGranted,
          hasContactsScope: contactsGranted,
        );
      }

      state = state.copyWith(
        user: account,
        email: account.email,
        displayName: account.displayName,
        userId: account.id,
        photoUrl: resolvedPhoto,
        firebaseUid: fbUid ?? FirebaseSyncService.currentUid,
        hasScopes: granted,
        hasDriveScope: driveGranted,
        hasGmailModifyScope: gmailModifyGranted,
        hasContactsScope: contactsGranted,
        isBusy: false,
        isRestoring: false,
        clearError: true,
      );
      if (granted) {
        await BackgroundSyncService.requestNotificationPermission();
      }
    } catch (e) {
      state = state.copyWith(isBusy: false, error: _formatError(e));
    }
  }

  Future<void> authorizeCalendarAndMail() async {
    if (!state.isSignedIn) return;
    state = state.copyWith(isBusy: true, clearError: true);
    try {
      await _ensureInitialized();
      if (state.user != null) {
        await state.user!.authorizationClient.authorizeScopes(kGoogleApiScopes);
      } else {
        final token = await _fetchAccessToken(
          email: state.email,
          userId: state.userId,
          promptIfUnauthorized: true,
        );
        if (token == null) {
          state = state.copyWith(
            isBusy: false,
            error: 'Authorization was not granted.',
          );
          return;
        }
      }
      state = state.copyWith(
        hasScopes: true,
        isBusy: false,
        clearError: true,
      );
      await BackgroundSyncService.requestNotificationPermission();
    } catch (e) {
      state = state.copyWith(isBusy: false, error: _formatError(e));
    }
  }

  Future<bool> _authorizeExtraScopes(
    List<String> scopes, {
    required String denialMessage,
    required void Function() onSuccessState,
  }) async {
    if (!state.isSignedIn) {
      await signIn();
      if (!state.isSignedIn) return false;
    }

    state = state.copyWith(isBusy: true, clearError: true);
    try {
      await _ensureInitialized();
      if (state.user != null) {
        await state.user!.authorizationClient.authorizeScopes(scopes);
      } else {
        final token = await _fetchAccessToken(
          email: state.email,
          userId: state.userId,
          scopes: scopes,
          promptIfUnauthorized: true,
        );
        if (token == null || token.isEmpty) {
          state = state.copyWith(isBusy: false, error: denialMessage);
          return false;
        }
      }
      onSuccessState();
      if (state.email != null && state.email!.isNotEmpty) {
        await _persistAccount(
          email: state.email!,
          displayName: state.effectiveDisplayName,
          userId: state.userId,
          photoUrl: state.effectivePhotoUrl,
        );
      }
      state = state.copyWith(isBusy: false, clearError: true);
      return true;
    } catch (e) {
      state = state.copyWith(isBusy: false, error: _formatError(e));
      return false;
    }
  }

  /// Incrementally requests full Google Drive access (`drive` scope).
  Future<bool> authorizeDrive() {
    if (state.isSignedIn && state.hasDriveScope) return Future.value(true);
    return _authorizeExtraScopes(
      kGoogleDriveScopes,
      denialMessage: 'Google Drive authorization was not granted.',
      onSuccessState: () => state = state.copyWith(hasDriveScope: true),
    );
  }

  /// Incrementally requests Gmail modify/send access (`gmail.modify` scope).
  Future<bool> authorizeGmailModify() {
    if (state.isSignedIn && state.hasGmailModifyScope) {
      return Future.value(true);
    }
    return _authorizeExtraScopes(
      kGmailModifyScopes,
      denialMessage: 'Gmail modify & send permission was not granted.',
      onSuccessState: () => state = state.copyWith(hasGmailModifyScope: true),
    );
  }

  Future<Map<String, String>?> getAuthHeaders() async {
    await _ensureInitialized();
    final user = state.user;
    if (user != null) {
      return user.authorizationClient.authorizationHeaders(kGoogleApiScopes);
    }
    if (state.email == null || state.email!.isEmpty) return null;
    final accessToken = await _fetchAccessToken(
      email: state.email,
      userId: state.userId,
      promptIfUnauthorized: false,
    );
    if (accessToken == null) return null;
    return <String, String>{
      'Authorization': 'Bearer $accessToken',
      'X-Goog-AuthUser': '0',
    };
  }

  Future<Map<String, String>?> _getScopedAuthHeaders(
    List<String> scopes, {
    required bool promptIfUnauthorized,
    required bool currentFlag,
    required void Function() markGranted,
  }) async {
    await _ensureInitialized();
    final user = state.user;
    if (user != null) {
      var auth = await user.authorizationClient.authorizationForScopes(scopes);
      if (auth == null && promptIfUnauthorized) {
        auth = await user.authorizationClient.authorizeScopes(scopes);
      }
      if (auth == null) return null;
      if (!currentFlag) markGranted();
      return <String, String>{
        'Authorization': 'Bearer ${auth.accessToken}',
        'X-Goog-AuthUser': '0',
      };
    }

    if (state.email == null || state.email!.isEmpty) return null;
    final accessToken = await _fetchAccessToken(
      email: state.email,
      userId: state.userId,
      scopes: scopes,
      promptIfUnauthorized: promptIfUnauthorized,
    );
    if (accessToken == null || accessToken.isEmpty) return null;
    if (!currentFlag) {
      markGranted();
      await _persistAccount(
        email: state.email!,
        displayName: state.effectiveDisplayName,
        userId: state.userId,
        photoUrl: state.effectivePhotoUrl,
      );
    }
    return <String, String>{
      'Authorization': 'Bearer $accessToken',
      'X-Goog-AuthUser': '0',
    };
  }

  /// Returns OAuth headers carrying the Google Drive scope.
  Future<Map<String, String>?> getDriveAuthHeaders({
    bool promptIfUnauthorized = false,
  }) {
    return _getScopedAuthHeaders(
      kGoogleDriveScopes,
      promptIfUnauthorized: promptIfUnauthorized,
      currentFlag: state.hasDriveScope,
      markGranted: () => state = state.copyWith(hasDriveScope: true),
    );
  }

  /// Incrementally requests Google Contacts / Other Contacts read access for sender avatars.
  Future<bool> authorizeContacts() {
    if (state.isSignedIn && state.hasContactsScope) return Future.value(true);
    return _authorizeExtraScopes(
      kGoogleContactsScopes,
      denialMessage: 'Google Contacts permission was not granted.',
      onSuccessState: () => state = state.copyWith(hasContactsScope: true),
    );
  }

  /// Returns OAuth headers for Google People API (`contacts.readonly` + `contacts.other.readonly`).
  Future<Map<String, String>?> getContactsAuthHeaders({
    bool promptIfUnauthorized = false,
  }) {
    return _getScopedAuthHeaders(
      kGoogleContactsScopes,
      promptIfUnauthorized: promptIfUnauthorized,
      currentFlag: state.hasContactsScope,
      markGranted: () => state = state.copyWith(hasContactsScope: true),
    );
  }

  /// Returns OAuth headers for Gmail (`gmail.modify` when [requireModify] is
  /// true, otherwise `gmail.readonly`).
  Future<Map<String, String>?> getGmailAuthHeaders({
    bool requireModify = false,
    bool promptIfUnauthorized = false,
  }) {
    if (!requireModify) return getAuthHeaders();
    return _getScopedAuthHeaders(
      kGmailModifyScopes,
      promptIfUnauthorized: promptIfUnauthorized,
      currentFlag: state.hasGmailModifyScope,
      markGranted: () => state = state.copyWith(hasGmailModifyScope: true),
    );
  }

  Future<void> signOut() async {
    state = state.copyWith(isBusy: true, clearError: true);
    try {
      await BackgroundSyncService.configure(email: null, enabled: false);
      await FirebaseSyncService.signOut();
      await _storage.delete(key: _savedAccountKey);
      await _ensureInitialized();
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
    state = const GoogleAuthState(isRestoring: false);
  }

  String _formatError(Object e) {
    if (e is UnimplementedError) {
      return 'Native Google Sign-In plugin not loaded. Stop the app and run a full rebuild (flutter run / reinstall APK).';
    }
    if (e is GoogleSignInException) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return 'Sign-in cancelled.';
      }
      final desc = e.description ?? e.code.name;
      if (e.code == GoogleSignInExceptionCode.clientConfigurationError ||
          desc.contains('serverClientId')) {
        return 'OAuth client missing in google-services.json. Enable Google Sign-In & add SHA-1 (48:7D:81:08:09:D5:EC:35:A8:8C:8E:07:60:F7:25:2C:7A:A7:70:53) in Firebase Console, then replace google-services.json.';
      }
      return desc;
    }
    return e.toString();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }
}

final googleAuthProvider =
    StateNotifierProvider<GoogleAuthNotifier, GoogleAuthState>((ref) {
  return GoogleAuthNotifier();
});

