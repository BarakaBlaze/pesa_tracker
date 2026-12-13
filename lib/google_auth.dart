// Google account handling with the official google_sign_in package (7.x API: initialize / authenticate / events).
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'google_config.dart';

/// What the screens show about the signed-in person.
class GoogleProfile {
  const GoogleProfile({required this.name, required this.email, this.photoUrl});
  final String name;
  final String email;
  final String? photoUrl;
}

class GoogleAuth extends ChangeNotifier {
  GoogleAuth._();
  static final GoogleAuth instance = GoogleAuth._();

  static const _channel = MethodChannel('pesa/platform');
  static const _kName = 'g_name', _kEmail = 'g_email', _kPhoto = 'g_photo';

  SharedPreferences? _prefs;
  bool _ready = false;
  StreamSubscription<GoogleSignInAuthenticationEvent>? _sub;
  GoogleProfile? profile;
  String? lastError;

  bool get signedIn => profile != null;

  /// Call once at start. Restores the previous login silently, so the user stays signed in after reopening the app.
  Future<void> init(SharedPreferences prefs) async {
    _prefs = prefs;
    // Show the last known profile at once (also works offline); the silent sign-in below confirms it.
    final email = prefs.getString(_kEmail);
    if (email != null && email.isNotEmpty) {
      profile = GoogleProfile(name: prefs.getString(_kName) ?? email, email: email, photoUrl: prefs.getString(_kPhoto));
    }
    if (!googleConfigured) return;
    try {
      await GoogleSignIn.instance.initialize(serverClientId: kGoogleServerClientId);
      _ready = true;
      _sub = GoogleSignIn.instance.authenticationEvents.listen(_onEvent, onError: (Object e) {
        lastError = _explain(e);
        notifyListeners();
      });
      await GoogleSignIn.instance.attemptLightweightAuthentication();
    } catch (e) {
      lastError = _explain(e);
    }
    notifyListeners();
  }

  void _onEvent(GoogleSignInAuthenticationEvent event) {
    if (event is GoogleSignInAuthenticationEventSignIn) {
      _remember(event.user);
    } else if (event is GoogleSignInAuthenticationEventSignOut) {
      _forget();
    }
  }

  void _remember(GoogleSignInAccount u) {
    profile = GoogleProfile(name: (u.displayName ?? '').isEmpty ? u.email : u.displayName!, email: u.email, photoUrl: u.photoUrl);
    _prefs?.setString(_kName, profile!.name);
    _prefs?.setString(_kEmail, u.email);
    if (u.photoUrl != null) {
      _prefs?.setString(_kPhoto, u.photoUrl!);
    } else {
      _prefs?.remove(_kPhoto);
    }
    // The background backup job reads the e-mail from the Android side.
    _channel.invokeMethod<void>('gSetAccount', {'email': u.email}).catchError((Object _) {});
    notifyListeners();
  }

  void _forget() {
    profile = null;
    _prefs?.remove(_kName);
    _prefs?.remove(_kEmail);
    _prefs?.remove(_kPhoto);
    _channel.invokeMethod<void>('gSetAccount', {'email': ''}).catchError((Object _) {});
    notifyListeners();
  }

  /// Opens Google's account chooser.
  /// Returns the profile, or null if the person cancelled. Throws a readable message on failure.
  Future<GoogleProfile?> signIn() async {
    if (!googleConfigured) {
      throw 'The Web client ID is not set. Paste it into lib/google_config.dart (see README).';
    }
    if (!_ready) {
      await GoogleSignIn.instance.initialize(serverClientId: kGoogleServerClientId);
      _ready = true;
    }
    try {
      final user = await GoogleSignIn.instance.authenticate(); // no Drive permission asked here
      _remember(user);
      lastError = null;
      return profile;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      throw _explain(e);
    } catch (e) {
      throw _explain(e);
    }
  }

  /// Access token for the hidden Drive folder (scope drive.appdata only). Google shows its permission screen the
  /// first time; afterwards this is silent. Only called when the person taps backup, restore or automatic backup.
  Future<String> driveToken({bool refresh = false}) async {
    if (profile == null) throw 'Connect Google Drive first.';
    if (!_ready) {
      if (!googleConfigured) throw 'The Web client ID is not set. Paste it into lib/google_config.dart (see README).';
      await GoogleSignIn.instance.initialize(serverClientId: kGoogleServerClientId);
      _ready = true;
    }
    try {
      final client = GoogleSignIn.instance.authorizationClient;
      var a = await client.authorizationForScopes(kGoogleScopes);
      a ??= await client.authorizeScopes(kGoogleScopes);
      return a.accessToken;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) throw 'Permission to use Google Drive was not given.';
      throw _explain(e);
    }
  }

  Future<void> signOut() async {
    try {
      if (_ready) await GoogleSignIn.instance.signOut();
    } catch (_) {}
    _forget();
  }

  String _explain(Object e) {
    if (e is GoogleSignInException) {
      switch (e.code) {
        case GoogleSignInExceptionCode.canceled:
          return 'Sign-in was cancelled.';
        case GoogleSignInExceptionCode.interrupted:
          return 'Sign-in was interrupted. Try again.';
        default:
          return 'Google sign-in failed (${e.code.name}). Check the Google Cloud setup in the README.';
      }
    }
    return e.toString();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
