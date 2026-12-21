import 'dart:async';

import 'package:dhara/core/secrets/secret_store.dart';
import 'package:dhara/features/google/google_auth.dart';
import 'package:dhara/features/google/google_drive.dart';
import 'package:dhara/features/google/google_sign_in.dart';
import 'package:dhara/features/sync/sync_controller.dart';
import 'package:flutter/widgets.dart';

/// Why a client could not be saved or removed.
enum GoogleAppProblem { notAnId, notASecret, storage }

/// The user's Google account in this copy of the app, for the sync through
/// Drive: the client the app signs in as, the sign-in itself, and what
/// Settings shows of both.
///
/// The client is the OAuth client of the user's own Google Cloud project.
/// Its id and its secret are typed in Settings and kept in the secure
/// storage of the system, like the sign-in; neither is shown again. A
/// production build is given them when it is built instead ([builtIn]):
/// then nothing is typed, and the storage holds the sign-in alone.
///
/// Signing in hands the [SyncController] the app's folder on the user's
/// Drive and switches syncing through it on; signing out takes both away.
/// Without a sign-in Google is never asked anything.
class GoogleAccountController extends ChangeNotifier {
  GoogleAccountController({
    required SecretStore secrets,
    required SyncController sync,
    GoogleApp? builtIn,
    GoogleAuth Function(GoogleApp app)? newAuth,
    GoogleDrive Function(GoogleAccess access)? newDrive,
    DateTime Function() clock = DateTime.now,
    Future<void> Function(Duration)? wait,
  }) : _secrets = secrets,
       _sync = sync,
       _builtIn = builtIn,
       _newAuth = newAuth ?? _auth,
       _newDrive = newDrive ?? _driveOf,
       _clock = clock,
       _wait = wait {
    _sync.addListener(_onSync);
  }

  /// The names the client is kept under in the secure storage.
  static const appIdName = 'google-client-id';
  static const appSecretName = 'google-client-secret';

  /// Longer than any id or secret Google gives; what is longer is none.
  static const _maxLength = 256;

  /// The client of [id] and [secret], if the two can be one's: what a
  /// build was given is taken only then.
  static GoogleApp? appOf(String id, String secret) =>
      _isPart(id) && _isPart(secret) ? GoogleApp(id: id, secret: secret) : null;

  static GoogleAuth _auth(GoogleApp app) => GoogleAuth(app: app);
  static GoogleDrive _driveOf(GoogleAccess access) =>
      GoogleDrive(access: access);

  final SecretStore _secrets;
  final SyncController _sync;
  final GoogleApp? _builtIn;
  final GoogleAuth Function(GoogleApp app) _newAuth;
  final GoogleDrive Function(GoogleAccess access) _newDrive;
  final DateTime Function() _clock;
  final Future<void> Function(Duration)? _wait;

  GoogleAuth? _client;
  GoogleSignIn? _signIn;
  GoogleDrive? _drive;

  var _loaded = false;
  var _unreadable = false;
  var _signedIn = false;
  var _busy = false;
  var _signingOut = false;
  var _unheard = false;
  var _disposed = false;
  GoogleCode? _code;
  GoogleFailure? _failure;

  /// Counts the tries to sign in, so that one the user gave up, or one
  /// another has replaced, changes nothing when its answer comes.
  var _attempt = 0;

  /// The secure storage has been asked what is kept.
  bool get isLoaded => _loaded;

  /// The secure storage could not be read.
  bool get unreadable => _unreadable;

  /// There is a client to sign in as: one is saved, or this build was
  /// given one.
  bool get hasApp => _signIn != null;

  /// The client is the one this build was given: none is typed, saved or
  /// removed here.
  bool get appIsBuiltIn => _builtIn != null;

  /// Whether what is kept is still there after the app was closed.
  bool get keptAfterRestart => _secrets.keepsSecrets;

  /// There is a sign-in on this PC that Google has not been found to
  /// have ended.
  bool get isSignedIn => _signedIn;

  /// The code the user is to type on Google's page, while the app waits
  /// for them to do so; `null` if it does not wait.
  GoogleCode? get code => _code;

  /// Google is being asked for a code, or told that the sign-in is over.
  bool get isBusy => _busy;

  /// Why the last try to sign in or out did not go through.
  GoogleFailure? get failure => _failure;

  /// The user signed out here, and Google could not be told: the app is
  /// still listed in their Google account.
  bool get signedOutUnheard => _unheard;

  /// Reads what is kept, once as the app starts. A sign-in that is there
  /// gives the sync its Drive back. Never throws, and asks Google nothing.
  Future<void> load() async {
    try {
      var app = _builtIn;
      if (app == null) {
        final id = await _secrets.read(appIdName);
        final secret = await _secrets.read(appSecretName);
        if (_disposed) return;
        if (_isPart(id) && _isPart(secret)) {
          app = GoogleApp(id: id!, secret: secret!);
        }
      }
      if (app != null) {
        _use(app);
        _signedIn = await _signIn!.isSignedIn();
      }
    } on SecretStoreException {
      _unreadable = true;
    } on GoogleException {
      _unreadable = true;
    }
    if (_disposed) return;
    if (_signedIn) _handDrive();
    _loaded = true;
    _notify();
  }

  /// Saves the client the app signs in as: [id] and [secret] as the
  /// Google Cloud project shows them. Not while signed in, which was done
  /// as the client that is saved, and not in a build that was given its
  /// client. Returns what was wrong, if anything.
  Future<GoogleAppProblem?> saveApp(String id, String secret) async {
    if (_signedIn || appIsBuiltIn) return GoogleAppProblem.storage;
    id = id.trim();
    secret = secret.trim();
    if (!_isPart(id)) return GoogleAppProblem.notAnId;
    if (!_isPart(secret)) return GoogleAppProblem.notASecret;
    cancel();
    try {
      await _secrets.write(appIdName, id);
      await _secrets.write(appSecretName, secret);
    } on SecretStoreException {
      return GoogleAppProblem.storage;
    }
    if (_disposed) return null;
    _use(GoogleApp(id: id, secret: secret));
    _failure = null;
    _unreadable = false;
    _notify();
    return null;
  }

  /// Removes the saved client. Not while signed in: sign out first. The
  /// client a build was given cannot be removed.
  Future<GoogleAppProblem?> removeApp() async {
    if (_signedIn || appIsBuiltIn) return GoogleAppProblem.storage;
    cancel();
    try {
      await _secrets.delete(appIdName);
      await _secrets.delete(appSecretName);
    } on SecretStoreException {
      return GoogleAppProblem.storage;
    }
    _client?.close();
    _client = null;
    _signIn = null;
    _failure = null;
    _notify();
    return null;
  }

  /// Asks Google for a code, shows it ([code]) and waits until the user
  /// has typed it on Google's page, in a browser of their own, and agreed
  /// there; then syncs through Drive. Never throws: [failure] says what
  /// stood in the way.
  Future<void> signIn() async {
    final signIn = _signIn;
    if (signIn == null || _signedIn || _busy || _code != null) return;
    final attempt = ++_attempt;
    bool given() => _disposed || attempt != _attempt;
    _failure = null;
    _unheard = false;
    _busy = true;
    _notify();
    try {
      final code = await signIn.begin();
      if (given()) return;
      _code = code;
      _busy = false;
      _notify();
      if (!await signIn.waitFor(code, stopped: given)) return;
      _signedIn = true;
      _code = null;
      _handDrive();
      _notify();
      await _sync.setDrive(true);
    } on GoogleException catch (error) {
      if (!given()) _failure = error.failure;
    } finally {
      if (!given()) {
        _code = null;
        _busy = false;
        _notify();
      }
    }
  }

  /// Gives up a try to sign in. If the user agrees on Google's page all
  /// the same, that sign-in is handed back to Google and not kept.
  void cancel() {
    if (!_busy && _code == null) return;
    if (_signingOut) return;
    _attempt++;
    _code = null;
    _busy = false;
    _notify();
  }

  /// Signs out: the sign-in is removed from this PC, Google is told that
  /// it is over, and nothing is synced through Drive any more. The file
  /// on Drive stays, for the user's other PCs. Never throws.
  Future<void> signOut() async {
    final signIn = _signIn;
    if (signIn == null || _busy || _code != null) return;
    _busy = true;
    _signingOut = true;
    _failure = null;
    _unheard = false;
    _notify();
    try {
      final heard = await signIn.signOut();
      _signedIn = false;
      _unheard = !heard;
      final drive = _drive;
      _drive = null;
      _sync.drive = null;
      await _sync.setDrive(false);
      // A sync that was under way with it ends before it is closed.
      if (_sync.isSyncing) await _sync.syncNow();
      drive?.close();
    } on GoogleException catch (error) {
      // Still kept on this PC, so still signed in.
      _failure = error.failure;
    } finally {
      _busy = false;
      _signingOut = false;
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _sync.removeListener(_onSync);
    _client?.close();
    _drive?.close();
    super.dispose();
  }

  /// Signs in as [app] from now on.
  void _use(GoogleApp app) {
    _client?.close();
    final client = _client = _newAuth(app);
    _signIn = GoogleSignIn(
      auth: client,
      secrets: _secrets,
      clock: _clock,
      wait: _wait,
    );
  }

  /// Gives the sync the app's folder on the Drive of whoever signed in.
  void _handDrive() {
    _drive?.close();
    _sync.drive = _drive = _newDrive(_signIn!.accessToken);
  }

  /// The sync found that Google has ended the sign-in (it was not used
  /// for long, or the user took the app off in their Google account): it
  /// is over here too, and nothing is asked of Drive until the user has
  /// signed in again. That Drive is synced through stays switched on.
  void _onSync() {
    if (!_signedIn || _signingOut) return;
    if (_sync.driveProblem != GoogleFailure.signInEnded) return;
    _signedIn = false;
    final drive = _drive;
    _drive = null;
    _sync.drive = null;
    drive?.close();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Whether [text] can be a client's id or its secret: some visible
  /// characters, without a blank among them.
  static bool _isPart(String? text) =>
      text != null &&
      text.isNotEmpty &&
      text.length <= _maxLength &&
      text.codeUnits.every((unit) => unit > 0x20 && unit < 0x7f);
}

/// Makes a [GoogleAccountController] available to the widgets below.
class GoogleAccountScope extends InheritedNotifier<GoogleAccountController> {
  const GoogleAccountScope({
    super.key,
    required GoogleAccountController controller,
    required super.child,
  }) : super(notifier: controller);

  /// The controller, if there is one above; the calling widget rebuilds
  /// whenever it changes.
  static GoogleAccountController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<GoogleAccountScope>()
      ?.notifier;
}
