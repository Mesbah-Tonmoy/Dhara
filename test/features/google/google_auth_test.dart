// Against a stand-in for Google's sign-in service on the loopback
// interface: what the app sends is what Google's documentation asks for,
// and what comes back is taken apart as untrusted input.
import 'dart:io';

import 'package:dhara/core/net/safe_http_client.dart';
import 'package:dhara/features/google/google_auth.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/stand_in_google.dart';

void main() {
  late StandInGoogle google;
  late GoogleAuth auth;

  final code = GoogleCode(
    userCode: 'GQVQ-JKEC',
    address: GoogleAuth.signInAddress,
    deviceCode: 'device-1',
    validFor: const Duration(minutes: 30),
    interval: const Duration(seconds: 5),
  );

  Matcher fails(GoogleFailure failure) => throwsA(
    isA<GoogleException>().having((e) => e.failure, 'failure', failure),
  );

  setUp(() async {
    google = await StandInGoogle.start();
    auth = google.auth();
    addTearDown(auth.close);
    addTearDown(google.close);
  });

  group('asking for a code', () {
    test('sends the client and the one scope, and nothing else', () async {
      google.answer(StandInGoogle.codePath, [(200, StandInGoogle.code)]);

      final got = await auth.requestCode();

      final request = google.server.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.path, '/device/code');
      expect(request.uri.hasQuery, isFalse);
      expect(
        request.headers.value(HttpHeaders.contentTypeHeader),
        'application/x-www-form-urlencoded',
      );
      expect(google.asked.single.$2, {
        'client_id': 'client-1',
        'scope': 'https://www.googleapis.com/auth/drive.file',
      });
      expect(got.userCode, 'GQVQ-JKEC');
      expect(got.address, Uri.parse('https://www.google.com/device'));
      expect(got.deviceCode, StandInGoogle.code['device_code']);
      expect(got.validFor, const Duration(minutes: 30));
      expect(got.interval, const Duration(seconds: 5));
    });

    test('asks every five seconds if Google names no time', () async {
      google.answer(StandInGoogle.codePath, [
        (200, {...StandInGoogle.code}..remove('interval')),
      ]);

      expect((await auth.requestCode()).interval, const Duration(seconds: 5));
    });

    test('shows an address only if it is Google\'s page for the code, '
        'else the one the app knows', () async {
      Future<Uri> addressFor(Object? named) async {
        google.answer(StandInGoogle.codePath, [
          (200, {...StandInGoogle.code, 'verification_url': named}),
        ]);
        return (await auth.requestCode()).address;
      }

      expect(
        await addressFor('https://www.google.com/device?hl=bn'),
        Uri.parse('https://www.google.com/device?hl=bn'),
      );
      for (final named in [
        'http://www.google.com/device',
        'https://google.com.evil.test/device',
        'https://www.google.com.evil.test/device',
        'https://evil.test/www.google.com/device',
        'https://www.google.com@evil.test/device',
        'https://user:pw@www.google.com/device',
        'https://www.google.com:8443/device',
        'https://www.google.com/device#x',
        // Another page of Google's, which sends the browser on.
        'https://www.google.com/url?q=https://evil.test/',
        'https://www.google.com/',
        'https://www.google.com/device/x',
        'javascript:alert(1)',
        'file:///C:/Windows/a.html',
        'https://www.google.com/${'a' * 200}',
        '',
        42,
        null,
      ]) {
        expect(
          await addressFor(named),
          GoogleAuth.signInAddress,
          reason: '$named',
        );
      }
      expect(GoogleAuth.signInAddress.scheme, 'https');
      expect(GoogleAuth.signInAddress.host, 'www.google.com');
    });

    test('takes no answer that is not what Google documents', () async {
      for (final answer in <Object?>[
        {...StandInGoogle.code}..remove('device_code'),
        {...StandInGoogle.code, 'device_code': ''},
        {...StandInGoogle.code, 'device_code': 'a b'},
        {...StandInGoogle.code, 'device_code': 'a\r\nb'},
        {...StandInGoogle.code, 'device_code': 'a' * 2049},
        {...StandInGoogle.code, 'device_code': 7},
        {...StandInGoogle.code}..remove('user_code'),
        {...StandInGoogle.code, 'user_code': ''},
        {...StandInGoogle.code, 'user_code': '<b>GQVQ</b>'},
        {...StandInGoogle.code, 'user_code': 'GQVQ\nJKEC'},
        {...StandInGoogle.code, 'user_code': 'A' * 33},
        {...StandInGoogle.code}..remove('expires_in'),
        {...StandInGoogle.code, 'expires_in': 0},
        {...StandInGoogle.code, 'expires_in': -5},
        {...StandInGoogle.code, 'expires_in': '1800'},
        {...StandInGoogle.code, 'expires_in': 1800.5},
        {...StandInGoogle.code, 'expires_in': 1 << 40},
        {...StandInGoogle.code, 'interval': 0},
        {...StandInGoogle.code, 'interval': 100000},
        {...StandInGoogle.code, 'interval': 'soon'},
        [StandInGoogle.code],
        'not json',
        '',
        '"text"',
      ]) {
        google.answer(StandInGoogle.codePath, [(200, answer)]);
        await expectLater(
          auth.requestCode(),
          fails(GoogleFailure.unexpected),
          reason: '$answer',
        );
      }
    });

    test('says why Google gave none', () async {
      for (final (status, body, failure) in <(int, Object?, GoogleFailure)>[
        (401, {'error': 'invalid_client'}, GoogleFailure.clientUnknown),
        (400, {'error': 'invalid_scope'}, GoogleFailure.scopeRefused),
        (400, {'error': 'unauthorized_client'}, GoogleFailure.appRefused),
        (403, {'error_code': 'rate_limit_exceeded'}, GoogleFailure.unreachable),
        (403, {'error': 'org_internal'}, GoogleFailure.denied),
        (400, {'error': 'something_new'}, GoogleFailure.unexpected),
        (400, {'error': 7}, GoogleFailure.unexpected),
        (500, 'Internal error', GoogleFailure.unreachable),
        (503, {'error': 'invalid_client'}, GoogleFailure.unreachable),
        (429, '', GoogleFailure.unreachable),
        (404, '<html>Not found</html>', GoogleFailure.unexpected),
      ]) {
        google.answer(StandInGoogle.codePath, [(status, body)]);
        await expectLater(
          auth.requestCode(),
          fails(failure),
          reason: '$status $body',
        );
      }
    });

    test('an answer that is too large is not read', () async {
      google.answer(StandInGoogle.codePath, [
        (200, {...StandInGoogle.code, 'padding': 'x' * (5 * 1024 * 1024)}),
      ]);
      // The limit is the one of the client the app makes for Google.
      final small = GoogleAuth(
        app: StandInGoogle.app,
        http: SafeHttpClient(
          isAllowedHost: (host) => host == '127.0.0.1',
          maxBytes: 64 * 1024,
        ),
        endpoint: google.server.url('/'),
      );
      addTearDown(small.close);

      await expectLater(small.requestCode(), fails(GoogleFailure.unexpected));
    });
  });

  group('asking whether the user agreed', () {
    test('sends the client, its secret and the code', () async {
      google.answer(StandInGoogle.tokenPath, [StandInGoogle.pending]);

      final answer = await auth.ask(code);

      expect(google.server.requests.single.uri.path, '/token');
      expect(google.asked.single.$2, {
        'client_id': 'client-1',
        'client_secret': 'client-secret-1',
        'device_code': 'device-1',
        'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
      });
      expect(
        answer,
        isA<GoogleWaiting>().having((a) => a.slowDown, 'slowDown', isFalse),
      );
    });

    test('hears that it asks too often', () async {
      google.answer(StandInGoogle.tokenPath, [
        (403, {'error': 'slow_down'}),
      ]);

      expect(
        await auth.ask(code),
        isA<GoogleWaiting>().having((a) => a.slowDown, 'slowDown', isTrue),
      );
    });

    test('gives the sign-in once the user agreed', () async {
      google.answer(StandInGoogle.tokenPath, [(200, StandInGoogle.granted)]);

      final answer = await auth.ask(code);

      final token = (answer as GoogleGranted).token;
      expect(token.access, 'access-1');
      expect(token.refresh, 'refresh-1');
      expect(token.validFor, const Duration(seconds: 3599));
    });

    test('says why there is none', () async {
      for (final (status, error, failure) in const [
        (403, 'access_denied', GoogleFailure.denied),
        (400, 'expired_token', GoogleFailure.codeExpired),
        (400, 'invalid_grant', GoogleFailure.codeExpired),
        (401, 'invalid_client', GoogleFailure.secretRefused),
        (400, 'unsupported_grant_type', GoogleFailure.appRefused),
        (403, 'admin_policy_enforced', GoogleFailure.denied),
        (400, 'never_heard_of', GoogleFailure.unexpected),
      ]) {
        google.answer(StandInGoogle.tokenPath, [
          (status, {'error': error}),
        ]);
        await expectLater(auth.ask(code), fails(failure), reason: error);
      }
    });

    test('takes no sign-in that is not the one asked for', () async {
      const granted = StandInGoogle.granted;
      for (final answer in <Object?>[
        // It would end within the hour.
        {...granted}..remove('refresh_token'),
        {...granted, 'refresh_token': ''},
        {...granted, 'refresh_token': 'a b'},
        {...granted, 'refresh_token': 'a' * 1025},
        {...granted, 'refresh_token': 7},
        // Another scope, more scopes, or none said.
        {...granted, 'scope': 'https://www.googleapis.com/auth/drive'},
        {...granted, 'scope': '${GoogleAuth.scope}.x'},
        {...granted, 'scope': ''},
        {...granted, 'scope': 7},
        {...granted}..remove('scope'),
        {...granted, 'token_type': 'mac'},
        {...granted}..remove('token_type'),
        {...granted}..remove('access_token'),
        {...granted, 'access_token': 'a\r\nX-Injected: 1'},
        {...granted, 'access_token': 'a b'},
        {...granted, 'access_token': 'a' * 4097},
        {...granted, 'expires_in': 0},
        {...granted, 'expires_in': '3599'},
        {...granted}..remove('expires_in'),
        [granted],
        'not json',
      ]) {
        google.answer(StandInGoogle.tokenPath, [(200, answer)]);
        await expectLater(
          auth.ask(code),
          fails(GoogleFailure.unexpected),
          reason: '$answer',
        );
      }
    });

    test('a sign-in may come with other scopes beside the one', () async {
      google.answer(StandInGoogle.tokenPath, [
        (
          200,
          {...StandInGoogle.granted, 'scope': 'openid ${GoogleAuth.scope}'},
        ),
      ]);

      expect(await auth.ask(code), isA<GoogleGranted>());
    });
  });

  group('renewing', () {
    test('sends the client, its secret and the sign-in', () async {
      google.answer(StandInGoogle.tokenPath, [
        (200, StandInGoogle.renewed('access-2')),
      ]);

      final token = await auth.renew('refresh-1');

      expect(google.asked.single.$2, {
        'client_id': 'client-1',
        'client_secret': 'client-secret-1',
        'refresh_token': 'refresh-1',
        'grant_type': 'refresh_token',
      });
      expect(token.access, 'access-2');
      expect(token.refresh, isNull);
    });

    test('hands on another sign-in if Google gives one', () async {
      google.answer(StandInGoogle.tokenPath, [
        (200, {...StandInGoogle.renewed('access-2'), 'refresh_token': 'r-2'}),
      ]);

      expect((await auth.renew('refresh-1')).refresh, 'r-2');
    });

    test('says that the sign-in is over, or that Google cannot say', () async {
      for (final (status, body, failure) in <(int, Object?, GoogleFailure)>[
        (400, {'error': 'invalid_grant'}, GoogleFailure.signInEnded),
        (401, {'error': 'invalid_client'}, GoogleFailure.secretRefused),
        (500, {'error': 'invalid_grant'}, GoogleFailure.unreachable),
        (400, {'error': 'server_error'}, GoogleFailure.unreachable),
        (200, {'access_token': 'a'}, GoogleFailure.unexpected),
      ]) {
        google.answer(StandInGoogle.tokenPath, [(status, body)]);
        await expectLater(
          auth.renew('refresh-1'),
          fails(failure),
          reason: '$status $body',
        );
      }
    });
  });

  group('ending a sign-in', () {
    test('sends the sign-in and nothing else', () async {
      google.answer(StandInGoogle.revokePath, [(200, '')]);

      expect(await auth.revoke('refresh-1'), isTrue);
      expect(google.server.requests.single.uri.path, '/revoke');
      expect(google.asked.single.$2, {'token': 'refresh-1'});
    });

    test('one Google no longer knows is over already', () async {
      google.answer(StandInGoogle.revokePath, [
        (400, {'error': 'invalid_token'}),
      ]);

      expect(await auth.revoke('refresh-1'), isTrue);
    });

    test('says so, without failing, when Google did not hear it', () async {
      google.answer(StandInGoogle.revokePath, [(503, '')]);
      expect(await auth.revoke('refresh-1'), isFalse);

      await google.close();
      expect(await auth.revoke('refresh-1'), isFalse);
    });
  });

  test('Google that cannot be reached is said to be so', () async {
    await google.close();

    await expectLater(auth.requestCode(), fails(GoogleFailure.unreachable));
    await expectLater(auth.ask(code), fails(GoogleFailure.unreachable));
    await expectLater(auth.renew('r'), fails(GoogleFailure.unreachable));
  });

  test('nothing is sent on to where Google points', () async {
    final seen = <String>[];
    google.server.routes['/elsewhere'] = (request) async {
      seen.add(request.uri.path);
      await request.response.close();
    };
    for (final path in const ['/device/code', '/token', '/revoke']) {
      google.server.routes[path] = (request) async {
        seen.add(request.uri.path);
        await request.drain<void>();
        request.response
          ..statusCode = HttpStatus.temporaryRedirect
          ..headers.set(HttpHeaders.locationHeader, '/elsewhere');
        await request.response.close();
      };
    }

    await expectLater(auth.requestCode(), fails(GoogleFailure.unexpected));
    await expectLater(auth.ask(code), fails(GoogleFailure.unexpected));
    await expectLater(auth.renew('r'), fails(GoogleFailure.unexpected));
    expect(await auth.revoke('r'), isFalse);
    expect(seen, ['/device/code', '/token', '/token', '/revoke']);
  });

  test('no cookie is kept between two requests', () async {
    google.answer(StandInGoogle.tokenPath, [StandInGoogle.pending]);

    await auth.ask(code);
    await auth.ask(code);

    expect(google.server.requests, hasLength(2));
    for (final request in google.server.requests) {
      expect(request.headers.value(HttpHeaders.cookieHeader), isNull);
      expect(request.cookies, isEmpty);
    }
  });

  test('the app\'s own client talks to Google\'s sign-in host only, over '
      'https', () async {
    expect(GoogleAuth.host, 'oauth2.googleapis.com');
    // The stand-in is not Google: asking it is refused before anything
    // is sent.
    final other = GoogleAuth(
      app: StandInGoogle.app,
      http: SafeHttpClient(isAllowedHost: (host) => host == GoogleAuth.host),
      endpoint: google.server.url('/'),
    );
    addTearDown(other.close);
    await expectLater(other.requestCode(), fails(GoogleFailure.unexpected));
    expect(google.server.requests, isEmpty);
  });

  test('what an error says names no code, token or secret', () {
    for (final failure in GoogleFailure.values) {
      expect(
        GoogleException(failure).toString(),
        'GoogleException(${failure.name})',
      );
    }
  });
}
