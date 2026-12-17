import 'package:dhara/core/secrets/secret_store.dart';
import 'package:dhara/features/google/google_auth.dart';

/// The user's sign-in to Google on this PC: makes one ([begin], then
/// [waitFor]), gives what a request to Drive needs ([accessToken]), and
/// ends it ([signOut]).
///
/// What is kept is one token, the sign-in itself, in the secure storage of
/// the operating system ([SecretStore]) and nowhere else: not in the
/// settings, not in the library, not in a log. What goes along with a
/// request is kept in memory, for the hour it is good for.
///
/// Every method may throw a [GoogleException], and nothing else.
class GoogleSignIn {
  GoogleSignIn({
    required GoogleAuth auth,
    required SecretStore secrets,
    DateTime Function() clock = DateTime.now,
    Future<void> Function(Duration)? wait,
  }) : _auth = auth,
       _secrets = secrets,
       _clock = clock,
       _wait = wait ?? Future<void>.delayed;

  /// The name the sign-in is kept under in the secure storage.
  static const tokenName = 'google';

  /// A token is asked for anew this long before it runs out, so that none
  /// runs out on its way to Drive.
  static const _early = Duration(minutes: 1);

  final GoogleAuth _auth;
  final SecretStore _secrets;
  final DateTime Function() _clock;
  final Future<void> Function(Duration) _wait;

  String? _access;
  DateTime? _accessUntil;
  Future<String>? _renewing;

  /// Counts the sign-ins and sign-outs, so that an answer that was on its
  /// way while the user signed out is not taken for the new state.
  var _generation = 0;

  /// Whether there is a sign-in on this PC. Google may have ended it all
  /// the same: [accessToken] finds out.
  Future<bool> isSignedIn() async => await _kept() != null;

  /// Asks Google for a code: the user opens [GoogleCode.address] in a
  /// browser of their own and types [GoogleCode.userCode] there, while
  /// [waitFor] waits for it.
  Future<GoogleCode> begin() => _auth.requestCode();

  /// Waits until the user has typed [code] and agreed, and keeps the
  /// sign-in. Returns `true` then, and `false` if [stopped] said that
  /// nobody is waiting any more. A [GoogleException] says that the user
  /// said no, that the code ran out, or what else stood in the way.
  Future<bool> waitFor(GoogleCode code, {bool Function()? stopped}) async {
    final until = _clock().add(code.validFor);
    var interval = code.interval;
    var reached = true;
    for (;;) {
      await _wait(interval);
      if (stopped?.call() ?? false) return false;
      if (!_clock().isBefore(until)) {
        throw GoogleException(
          reached ? GoogleFailure.codeExpired : GoogleFailure.unreachable,
        );
      }
      final GoogleAnswer answer;
      try {
        answer = await _auth.ask(code);
      } on GoogleException catch (error) {
        // A connection that is gone for a moment does not end the wait.
        if (error.failure != GoogleFailure.unreachable) rethrow;
        reached = false;
        continue;
      }
      reached = true;
      switch (answer) {
        case GoogleWaiting(:final slowDown):
          if (slowDown) interval += const Duration(seconds: 5);
        case GoogleGranted(:final token):
          if (stopped?.call() ?? false) {
            // Nobody wants it any more: it is not kept, and Google is
            // told so.
            await _auth.revoke(token.refresh!);
            return false;
          }
          try {
            await _keep(token.refresh!);
          } on GoogleException {
            // A sign-in this PC cannot keep is of no use: it ends here.
            await _auth.revoke(token.refresh!);
            rethrow;
          }
          _generation++;
          _remember(token);
          return true;
      }
    }
  }

  /// What goes along with a request to Drive, asked for anew if the one
  /// in memory has run out, or if [fresh] says that Drive did not take
  /// it. A [GoogleFailure.signInEnded] says that the user has to sign in
  /// (again); the sign-in is then no longer kept.
  Future<String> accessToken({bool fresh = false}) {
    final access = _access;
    final until = _accessUntil;
    if (!fresh && access != null && until != null && _clock().isBefore(until)) {
      return Future.value(access);
    }
    return _renewing ??= _renew().whenComplete(() => _renewing = null);
  }

  /// Ends the sign-in: it is removed from this PC, and Google is told
  /// that it is over. Returns whether Google heard it (if not, the
  /// sign-in is still listed in the Google account, where the user can
  /// remove it); `true` also if there was none.
  Future<bool> signOut() async {
    final refresh = await _kept();
    _generation++;
    _access = null;
    _accessUntil = null;
    if (refresh == null) return true;
    await _forget();
    return _auth.revoke(refresh);
  }

  Future<String> _renew() async {
    final generation = _generation;
    final refresh = await _kept();
    if (refresh == null) {
      throw const GoogleException(GoogleFailure.signInEnded);
    }
    final GoogleToken token;
    try {
      token = await _auth.renew(refresh);
    } on GoogleException catch (error) {
      if (error.failure == GoogleFailure.signInEnded &&
          generation == _generation) {
        // Google no longer takes it: nothing is gained by keeping it.
        _access = null;
        _accessUntil = null;
        await _forget();
      }
      rethrow;
    }
    if (generation != _generation) {
      // The user signed out, or in again, while Google was asked.
      throw const GoogleException(GoogleFailure.signInEnded);
    }
    final next = token.refresh;
    if (next != null && next != refresh) await _keep(next);
    _remember(token);
    return token.access;
  }

  void _remember(GoogleToken token) {
    _access = token.access;
    final early = token.validFor > _early * 2 ? _early : Duration.zero;
    _accessUntil = _clock().add(token.validFor - early);
  }

  Future<String?> _kept() async {
    try {
      final kept = await _secrets.read(tokenName);
      return kept == null || kept.isEmpty ? null : kept;
    } on SecretStoreException {
      throw const GoogleException(GoogleFailure.notKept);
    }
  }

  Future<void> _keep(String refresh) async {
    try {
      await _secrets.write(tokenName, refresh);
    } on SecretStoreException {
      throw const GoogleException(GoogleFailure.notKept);
    }
  }

  Future<void> _forget() async {
    try {
      await _secrets.delete(tokenName);
    } on SecretStoreException {
      throw const GoogleException(GoogleFailure.notKept);
    }
  }
}
