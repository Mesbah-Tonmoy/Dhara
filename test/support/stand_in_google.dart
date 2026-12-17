import 'dart:convert';
import 'dart:io';

import 'package:dhara/features/google/google_auth.dart';

import 'local_server.dart';

/// Stands in for Google's sign-in service (`oauth2.googleapis.com`) on the
/// loopback interface: notes every form it is sent and answers what a test
/// told it to.
class StandInGoogle {
  StandInGoogle._(this.server) {
    for (final path in const [codePath, tokenPath, revokePath]) {
      server.routes[path] = (request) async {
        asked.add((
          path,
          Uri.splitQueryString(await utf8.decodeStream(request)),
        ));
        final waiting = _answers[path] ?? const [];
        final (status, body) = switch (waiting.length) {
          0 => (HttpStatus.notFound, null),
          1 => waiting.first,
          _ => waiting.removeAt(0),
        };
        request.response
          ..statusCode = status
          ..headers.set(
            HttpHeaders.contentTypeHeader,
            'application/json; charset=utf-8',
          )
          ..headers.set(HttpHeaders.setCookieHeader, 'seen=1')
          ..write(body is String ? body : jsonEncode(body ?? const {}));
        await request.response.close();
      };
    }
  }

  static Future<StandInGoogle> start() async =>
      StandInGoogle._(await LocalServer.start());

  static const codePath = '/device/code';
  static const tokenPath = '/token';
  static const revokePath = '/revoke';

  /// The client the app signs in as, in tests.
  static const app = GoogleApp(id: 'client-1', secret: 'client-secret-1');

  /// What Google answers when asked for a code, as its documentation
  /// shows it.
  static const code = <String, Object?>{
    'device_code': '4/4-GMMhmHCXhWEzkobqIHGG_EnNYYsAkukHspeYUk9E8',
    'user_code': 'GQVQ-JKEC',
    'verification_url': 'https://www.google.com/device',
    'expires_in': 1800,
    'interval': 5,
  };

  /// What Google answers once the user agreed.
  static const granted = <String, Object?>{
    'access_token': 'access-1',
    'expires_in': 3599,
    'refresh_token': 'refresh-1',
    'scope': GoogleAuth.scope,
    'token_type': 'Bearer',
  };

  /// What Google answers when a sign-in is renewed.
  static Map<String, Object?> renewed(String access) => {
    'access_token': access,
    'expires_in': 3599,
    'scope': GoogleAuth.scope,
    'token_type': 'Bearer',
  };

  static const pending = (428, {'error': 'authorization_pending'});

  final LocalServer server;

  /// The forms that were sent, oldest first: the path, and the fields.
  final asked = <(String, Map<String, String>)>[];

  final _answers = <String, List<(int, Object?)>>{};

  /// What [path] answers from now on: one of [answers] after the other,
  /// and the last of them for ever. A text is sent as it is, anything
  /// else as JSON.
  void answer(String path, List<(int, Object?)> answers) =>
      _answers[path] = [...answers];

  /// Signs in here and nowhere else.
  GoogleAuth auth() =>
      GoogleAuth(app: app, http: server.client(), endpoint: server.url('/'));

  /// The fields of every form sent to [path].
  List<Map<String, String>> formsTo(String path) => [
    for (final (to, fields) in asked)
      if (to == path) fields,
  ];

  Future<void> close() => server.close();
}
