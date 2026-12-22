import 'dart:convert';

import 'package:dhara/core/net/safe_http_client.dart';

/// The Google Cloud client the app signs in as: the id and the secret of a
/// client of the kind "TVs and Limited Input devices", from the user's own
/// Google Cloud project. Neither is written into the repository. The
/// secret is one in name only (every copy of the app carries it): nothing
/// of anybody's can be read with it without that person's own sign-in.
class GoogleApp {
  const GoogleApp({required this.id, required this.secret});

  final String id;
  final String secret;
}

/// Why Google did not give what it was asked for.
enum GoogleFailure {
  /// Google could not be reached, did not answer in time, or cannot
  /// answer now. Asking again later may go through.
  unreachable,

  /// Google answered with something this app does not take: not what the
  /// documentation says, or too large.
  unexpected,

  /// Google does not let the client the app signs in as do this: it is
  /// not allowed to sign in this way, or what it asks Google for is
  /// switched off in its project.
  appRefused,

  /// Google does not know a client of this id that may sign in with a
  /// code: the id is wrong, or the client is of another kind.
  clientUnknown,

  /// Google knows the client, and its secret is another one.
  secretRefused,

  /// Google does not let a client that signs in with a code ask for what
  /// the app asks for.
  scopeRefused,

  /// The user said no on Google's page, or their organisation does.
  denied,

  /// The code was not typed in before it ran out.
  codeExpired,

  /// There is no sign-in, or Google no longer takes it: it was removed in
  /// the Google account, ran out, or was not used for half a year.
  signInEnded,

  /// The sign-in could not be kept on this PC, or read from where it is
  /// kept.
  notKept,

  /// The user's Drive has no room left.
  driveFull,

  /// A file is larger than Drive takes in one piece, or than the app
  /// reads.
  tooLarge,
}

/// Says why, and nothing else: no address, no code and no token is in it.
class GoogleException implements Exception {
  const GoogleException(this.failure);

  final GoogleFailure failure;

  @override
  String toString() => 'GoogleException(${failure.name})';
}

/// What the user needs to sign in: they open [address] in a browser of
/// their own and type [userCode] there.
class GoogleCode {
  const GoogleCode({
    required this.userCode,
    required this.address,
    required this.deviceCode,
    required this.validFor,
    required this.interval,
  });

  /// What the user types on Google's page: letters, digits, "-" and
  /// spaces only.
  final String userCode;

  /// Google's page for it. Always https and on `www.google.com`.
  final Uri address;

  /// What the app asks with whether the user has typed the code. Never
  /// shown and never kept.
  final String deviceCode;

  /// How long the code can be typed in.
  final Duration validFor;

  /// How long to wait between two times of asking.
  final Duration interval;
}

/// What Google gives once the user agreed, and whenever the sign-in is
/// renewed.
class GoogleToken {
  const GoogleToken({
    required this.access,
    required this.validFor,
    this.refresh,
  });

  /// Goes along with every request to Drive. Good for [validFor], and
  /// kept in memory only.
  final String access;
  final Duration validFor;

  /// What a new [access] is asked for with, later: the sign-in itself.
  /// Always there after a sign-in; after a renewal only if Google gave
  /// another one.
  final String? refresh;
}

/// What Google says when asked whether the user has typed the code.
sealed class GoogleAnswer {
  const GoogleAnswer();
}

/// Not yet. With [slowDown] the app is asking too often.
class GoogleWaiting extends GoogleAnswer {
  const GoogleWaiting({this.slowDown = false});

  final bool slowDown;
}

/// The user agreed.
class GoogleGranted extends GoogleAnswer {
  const GoogleGranted(this.token);

  final GoogleToken token;
}

/// Signs in to Google the way a device without a browser does (BRIEF
/// section 7, Network): the app asks for a code ([requestCode]), the user
/// types it on Google's page in a browser of their own, and the app asks
/// until Google says that they did ([ask]). The app opens no page, listens
/// on no port and never sees a password.
///
/// - Talks to `oauth2.googleapis.com` over https only, through a
///   [SafeHttpClient]: no cookies, a time limit and a size limit, and no
///   redirect is followed, so a code or a token reaches Google and nobody
///   else.
/// - Asks for one scope, [scope]: the files the app itself made in the
///   user's Drive.
/// - Google's answers are untrusted input: each is taken apart strictly,
///   and one that is not what is expected is a
///   [GoogleFailure.unexpected].
///
/// Every method may throw a [GoogleException], and nothing else.
class GoogleAuth {
  GoogleAuth({required GoogleApp app, SafeHttpClient? http, Uri? endpoint})
    : _app = app,
      _ownsHttp = http == null,
      _http =
          http ??
          SafeHttpClient(
            isAllowedHost: (name) => name == (endpoint?.host ?? host),
            maxBytes: 64 * 1024,
          ),
      _endpoint = endpoint ?? Uri.https(host);

  static const host = 'oauth2.googleapis.com';

  /// The one thing the app asks for: the files it made itself in the
  /// user's Drive, and none of the user's other files. (The scope for a
  /// folder nobody else sees, `drive.appdata`, is in Google's list of
  /// what a sign-in with a code may ask for, and its service refuses it:
  /// found on 2026-12-22 with a real client.)
  static const scope = 'https://www.googleapis.com/auth/drive.file';

  /// Where the user types the code, if Google's answer names no such
  /// address of its own.
  static final signInAddress = Uri.parse('https://www.google.com/device');

  static const _deviceGrant = 'urn:ietf:params:oauth:grant-type:device_code';

  final GoogleApp _app;
  final SafeHttpClient _http;
  final bool _ownsHttp;
  final Uri _endpoint;

  /// Drops the connections, if this made them itself.
  void close() {
    if (_ownsHttp) _http.close();
  }

  /// Asks Google for a code the user can sign in with.
  Future<GoogleCode> requestCode() async {
    final (status, answer) = await _post('/device/code', {
      'client_id': _app.id,
      'scope': scope,
    });
    if (status != 200) {
      // Only the id was sent: it is the id that Google does not know.
      throw _refusal(
        answer,
        GoogleFailure.unexpected,
        invalidClient: GoogleFailure.clientUnknown,
      );
    }

    final deviceCode = _opaque(answer['device_code'], 2048);
    final userCode = answer['user_code'];
    final validFor = _seconds(answer['expires_in'], most: 3600);
    final interval = answer.containsKey('interval')
        ? _seconds(answer['interval'], most: 60)
        : const Duration(seconds: 5);
    if (deviceCode == null ||
        userCode is! String ||
        !_shown.hasMatch(userCode) ||
        validFor == null ||
        interval == null) {
      throw const GoogleException(GoogleFailure.unexpected);
    }
    return GoogleCode(
      userCode: userCode,
      address: _addressOf(answer['verification_url']),
      deviceCode: deviceCode,
      validFor: validFor,
      interval: interval,
    );
  }

  /// Asks whether the user has typed [code] and agreed.
  Future<GoogleAnswer> ask(GoogleCode code) async {
    final (status, answer) = await _post('/token', {
      'client_id': _app.id,
      'client_secret': _app.secret,
      'device_code': code.deviceCode,
      'grant_type': _deviceGrant,
    });
    if (status != 200) {
      return switch (answer['error']) {
        'authorization_pending' => const GoogleWaiting(),
        'slow_down' => const GoogleWaiting(slowDown: true),
        // A code Google no longer knows is one that ran out.
        _ => throw _refusal(answer, GoogleFailure.codeExpired),
      };
    }
    final token = _tokenOf(answer);
    // Without it the sign-in would end within the hour, and with another
    // scope it would not be the one that was asked for.
    final scopes = switch (answer['scope']) {
      final String granted => granted.split(' '),
      _ => const <String>[],
    };
    if (token.refresh == null || !scopes.contains(scope)) {
      throw const GoogleException(GoogleFailure.unexpected);
    }
    return GoogleGranted(token);
  }

  /// Asks for a new [GoogleToken.access] with the sign-in [refresh].
  /// A [GoogleFailure.signInEnded] says that Google no longer takes it.
  Future<GoogleToken> renew(String refresh) async {
    final (status, answer) = await _post('/token', {
      'client_id': _app.id,
      'client_secret': _app.secret,
      'refresh_token': refresh,
      'grant_type': 'refresh_token',
    });
    if (status != 200) throw _refusal(answer, GoogleFailure.signInEnded);
    return _tokenOf(answer);
  }

  /// Tells Google that the sign-in [refresh] is over. Returns whether
  /// Google heard it; never throws.
  Future<bool> revoke(String refresh) async {
    try {
      final response = await _http.postForm(
        _endpoint.replace(path: '/revoke'),
        {'token': refresh},
      );
      // "400" is what Google says of a token it no longer knows: over
      // already.
      return response.statusCode == 200 || response.statusCode == 400;
    } on SafeHttpException {
      return false;
    }
  }

  Future<(int, Map<String, Object?>)> _post(
    String path,
    Map<String, String> fields,
  ) async {
    final SafeHttpResponse response;
    try {
      response = await _http.postForm(_endpoint.replace(path: path), fields);
    } on SafeHttpException catch (error) {
      throw GoogleException(switch (error.failure) {
        SafeHttpFailure.network ||
        SafeHttpFailure.timeout => GoogleFailure.unreachable,
        _ => GoogleFailure.unexpected,
      });
    }
    if (response.statusCode >= 500 || response.statusCode == 429) {
      throw const GoogleException(GoogleFailure.unreachable);
    }
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      decoded = null;
    }
    if (decoded is! Map<String, Object?>) {
      throw const GoogleException(GoogleFailure.unexpected);
    }
    return (response.statusCode, decoded);
  }

  /// Why Google said no, from what its answer calls the error.
  /// [invalidGrant] is what "this code or sign-in is not good" means for
  /// the question that was asked, and [invalidClient] what "this client
  /// is not good" means for it: where the secret went along, and the id
  /// was taken before, it is the secret.
  static GoogleException _refusal(
    Map<String, Object?> answer,
    GoogleFailure invalidGrant, {
    GoogleFailure invalidClient = GoogleFailure.secretRefused,
  }) => GoogleException(switch (answer['error'] ?? answer['error_code']) {
    'access_denied' ||
    'admin_policy_enforced' ||
    'org_internal' => GoogleFailure.denied,
    'expired_token' => GoogleFailure.codeExpired,
    'invalid_grant' => invalidGrant,
    'invalid_client' => invalidClient,
    'invalid_scope' => GoogleFailure.scopeRefused,
    'unauthorized_client' ||
    'unsupported_grant_type' => GoogleFailure.appRefused,
    'rate_limit_exceeded' ||
    'temporarily_unavailable' ||
    'server_error' => GoogleFailure.unreachable,
    _ => GoogleFailure.unexpected,
  });

  static GoogleToken _tokenOf(Map<String, Object?> answer) {
    final access = _opaque(answer['access_token'], 4096);
    final validFor = _seconds(answer['expires_in'], most: 24 * 3600);
    final type = answer['token_type'];
    // Well within what the secure storage holds (`maxSecretBytes`).
    final refresh = _opaque(answer['refresh_token'], 1024);
    if (access == null ||
        validFor == null ||
        type is! String ||
        type.toLowerCase() != 'bearer' ||
        (refresh == null && answer['refresh_token'] != null)) {
      throw const GoogleException(GoogleFailure.unexpected);
    }
    return GoogleToken(access: access, validFor: validFor, refresh: refresh);
  }

  /// The address Google's answer names for typing the code, if it is one
  /// of Google's own page for that; else the one the app knows.
  static Uri _addressOf(Object? named) {
    if (named is! String || named.length > 200) return signInAddress;
    final url = Uri.tryParse(named);
    final good =
        url != null &&
        url.scheme == 'https' &&
        url.host == signInAddress.host &&
        // That host also has pages that send a browser on elsewhere.
        url.path == signInAddress.path &&
        url.userInfo.isEmpty &&
        !url.hasPort &&
        !url.hasFragment;
    return good ? url : signInAddress;
  }

  /// [value] if it is a code or a token: visible ASCII signs without a
  /// space, at most [most] of them. Else `null`.
  static String? _opaque(Object? value, int most) =>
      value is String &&
          value.isNotEmpty &&
          value.length <= most &&
          _visible.hasMatch(value)
      ? value
      : null;

  /// [value] as a time, if it is a whole number of seconds from 1 to
  /// [most]. Else `null`.
  static Duration? _seconds(Object? value, {required int most}) =>
      value is int && value >= 1 && value <= most
      ? Duration(seconds: value)
      : null;

  static final _visible = RegExp(r'^[\x21-\x7E]+$');
  static final _shown = RegExp(r'^[A-Za-z0-9][A-Za-z0-9 -]{0,31}$');
}
