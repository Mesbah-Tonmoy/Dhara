// The sign-in as the app keeps it, against a stand-in for Google's sign-in
// service. Time is the test's own: waiting moves the clock and takes none.
import 'package:dhara/core/secrets/secret_store.dart';
import 'package:dhara/features/google/google_auth.dart';
import 'package:dhara/features/google/google_sign_in.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/stand_in_google.dart';

/// A secure storage that does not work.
class _BrokenStore implements SecretStore {
  static const _broken = SecretStoreException('It is locked.');

  @override
  bool get keepsSecrets => true;

  @override
  Future<String?> read(String name) async => throw _broken;

  @override
  Future<void> write(String name, String value) async => throw _broken;

  @override
  Future<void> delete(String name) async => throw _broken;
}

void main() {
  late StandInGoogle google;
  late MemorySecretStore secrets;
  late DateTime now;
  late List<Duration> waits;

  GoogleSignIn signInOver(SecretStore store) {
    final auth = google.auth();
    addTearDown(auth.close);
    return GoogleSignIn(
      auth: auth,
      secrets: store,
      clock: () => now,
      wait: (time) async {
        waits.add(time);
        now = now.add(time);
      },
    );
  }

  Matcher fails(GoogleFailure failure) => throwsA(
    isA<GoogleException>().having((e) => e.failure, 'failure', failure),
  );

  /// A sign-in that went through: "refresh-1" is kept, "access-1" is in
  /// memory.
  Future<GoogleSignIn> signedIn() async {
    google
      ..answer(StandInGoogle.codePath, [(200, StandInGoogle.code)])
      ..answer(StandInGoogle.tokenPath, [(200, StandInGoogle.granted)]);
    final signIn = signInOver(secrets);
    expect(await signIn.waitFor(await signIn.begin()), isTrue);
    google.asked.clear();
    waits.clear();
    return signIn;
  }

  setUp(() async {
    google = await StandInGoogle.start();
    addTearDown(google.close);
    secrets = MemorySecretStore();
    now = DateTime(2026, 12, 18, 10);
    waits = [];
  });

  group('signing in', () {
    test('asks until the user agreed, and keeps the sign-in in the secure '
        'storage', () async {
      google
        ..answer(StandInGoogle.codePath, [(200, StandInGoogle.code)])
        ..answer(StandInGoogle.tokenPath, [
          StandInGoogle.pending,
          StandInGoogle.pending,
          (200, StandInGoogle.granted),
        ]);
      final signIn = signInOver(secrets);
      expect(await signIn.isSignedIn(), isFalse);

      final code = await signIn.begin();
      expect(code.userCode, 'GQVQ-JKEC');
      expect(await signIn.isSignedIn(), isFalse);
      final done = await signIn.waitFor(code);

      expect(done, isTrue);
      // Waits before it asks, each time for as long as Google said.
      expect(waits, List.filled(3, const Duration(seconds: 5)));
      expect(google.formsTo(StandInGoogle.tokenPath), hasLength(3));
      expect(await signIn.isSignedIn(), isTrue);
      expect(await secrets.read(GoogleSignIn.tokenName), 'refresh-1');
      // What a request needs is there without asking Google again.
      google.asked.clear();
      expect(await signIn.accessToken(), 'access-1');
      expect(google.asked, isEmpty);
    });

    test('asks less often when Google says so', () async {
      google
        ..answer(StandInGoogle.codePath, [(200, StandInGoogle.code)])
        ..answer(StandInGoogle.tokenPath, [
          (403, {'error': 'slow_down'}),
          StandInGoogle.pending,
          (403, {'error': 'slow_down'}),
          (200, StandInGoogle.granted),
        ]);
      final signIn = signInOver(secrets);

      await signIn.waitFor(await signIn.begin());

      expect(waits, const [
        Duration(seconds: 5),
        Duration(seconds: 10),
        Duration(seconds: 10),
        Duration(seconds: 15),
      ]);
    });

    test('ends when the user said no, and keeps nothing', () async {
      google
        ..answer(StandInGoogle.codePath, [(200, StandInGoogle.code)])
        ..answer(StandInGoogle.tokenPath, [
          StandInGoogle.pending,
          (403, {'error': 'access_denied'}),
        ]);
      final signIn = signInOver(secrets);

      await expectLater(
        signIn.waitFor(await signIn.begin()),
        fails(GoogleFailure.denied),
      );
      expect(await signIn.isSignedIn(), isFalse);
      await expectLater(signIn.accessToken(), fails(GoogleFailure.signInEnded));
    });

    test('ends when the code has run out', () async {
      google
        ..answer(StandInGoogle.codePath, [
          (200, {...StandInGoogle.code, 'expires_in': 60, 'interval': 25}),
        ])
        ..answer(StandInGoogle.tokenPath, [StandInGoogle.pending]);
      final signIn = signInOver(secrets);

      await expectLater(
        signIn.waitFor(await signIn.begin()),
        fails(GoogleFailure.codeExpired),
      );
      // At 25 s and at 50 s; at 75 s the code is over and nothing is asked.
      expect(google.formsTo(StandInGoogle.tokenPath), hasLength(2));
      expect(await signIn.isSignedIn(), isFalse);
    });

    test(
      'a connection that is gone for a moment does not end the wait',
      () async {
        google
          ..answer(StandInGoogle.codePath, [(200, StandInGoogle.code)])
          ..answer(StandInGoogle.tokenPath, [
            (503, ''),
            StandInGoogle.pending,
            (500, ''),
            (200, StandInGoogle.granted),
          ]);
        final signIn = signInOver(secrets);

        expect(await signIn.waitFor(await signIn.begin()), isTrue);
        expect(waits, hasLength(4));
      },
    );

    test(
      'one that stays away is said to be so when the code runs out',
      () async {
        google
          ..answer(StandInGoogle.codePath, [
            (200, {...StandInGoogle.code, 'expires_in': 60, 'interval': 25}),
          ])
          ..answer(StandInGoogle.tokenPath, [(503, '')]);
        final signIn = signInOver(secrets);

        await expectLater(
          signIn.waitFor(await signIn.begin()),
          fails(GoogleFailure.unreachable),
        );
      },
    );

    test('stops asking when nobody waits any more', () async {
      google
        ..answer(StandInGoogle.codePath, [(200, StandInGoogle.code)])
        ..answer(StandInGoogle.tokenPath, [StandInGoogle.pending]);
      final signIn = signInOver(secrets);
      final code = await signIn.begin();

      final done = await signIn.waitFor(code, stopped: () => waits.length > 2);

      expect(done, isFalse);
      expect(google.formsTo(StandInGoogle.tokenPath), hasLength(2));
      expect(await signIn.isSignedIn(), isFalse);
    });

    test('a sign-in that comes when nobody waits any more is not kept, and '
        'Google is told that it is over', () async {
      google
        ..answer(StandInGoogle.codePath, [(200, StandInGoogle.code)])
        ..answer(StandInGoogle.tokenPath, [(200, StandInGoogle.granted)])
        ..answer(StandInGoogle.revokePath, [(200, '')]);
      final signIn = signInOver(secrets);
      final code = await signIn.begin();
      var asked = 0;

      // Still waited for before Google is asked, no longer after.
      final done = await signIn.waitFor(code, stopped: () => asked++ > 0);

      expect(done, isFalse);
      expect(await signIn.isSignedIn(), isFalse);
      expect(google.formsTo(StandInGoogle.revokePath), [
        {'token': 'refresh-1'},
      ]);
      await expectLater(signIn.accessToken(), fails(GoogleFailure.signInEnded));
    });

    test('says so when the sign-in cannot be kept', () async {
      google
        ..answer(StandInGoogle.codePath, [(200, StandInGoogle.code)])
        ..answer(StandInGoogle.tokenPath, [(200, StandInGoogle.granted)]);
      final signIn = signInOver(_BrokenStore());

      await expectLater(signIn.isSignedIn(), fails(GoogleFailure.notKept));
      await expectLater(
        signIn.waitFor(await signIn.begin()),
        fails(GoogleFailure.notKept),
      );
      await expectLater(signIn.accessToken(), fails(GoogleFailure.notKept));
      await expectLater(signIn.signOut(), fails(GoogleFailure.notKept));
    });
  });

  group('what goes along with a request', () {
    test('is asked for anew a minute before it runs out', () async {
      final signIn = await signedIn();
      google.answer(StandInGoogle.tokenPath, [
        (200, StandInGoogle.renewed('access-2')),
      ]);

      now = now.add(const Duration(seconds: 3599 - 61));
      expect(await signIn.accessToken(), 'access-1');
      expect(google.asked, isEmpty);

      now = now.add(const Duration(seconds: 2));
      expect(await signIn.accessToken(), 'access-2');
      expect(google.formsTo(StandInGoogle.tokenPath).single, {
        'client_id': 'client-1',
        'client_secret': 'client-secret-1',
        'refresh_token': 'refresh-1',
        'grant_type': 'refresh_token',
      });
      // The sign-in itself stays the one it was.
      expect(await secrets.read(GoogleSignIn.tokenName), 'refresh-1');
    });

    test('is asked for once, however many wait for it', () async {
      final signIn = await signedIn();
      google.answer(StandInGoogle.tokenPath, [
        (200, StandInGoogle.renewed('access-2')),
      ]);
      now = now.add(const Duration(hours: 2));

      final got = await Future.wait([
        signIn.accessToken(),
        signIn.accessToken(),
        signIn.accessToken(fresh: true),
      ]);

      expect(got, List.filled(3, 'access-2'));
      expect(google.formsTo(StandInGoogle.tokenPath), hasLength(1));
    });

    test('is asked for anew when Drive did not take it', () async {
      final signIn = await signedIn();
      google.answer(StandInGoogle.tokenPath, [
        (200, StandInGoogle.renewed('access-2')),
      ]);

      expect(await signIn.accessToken(fresh: true), 'access-2');
      expect(await signIn.accessToken(), 'access-2');
      expect(google.formsTo(StandInGoogle.tokenPath), hasLength(1));
    });

    test('is there after the app was started again: only the sign-in is '
        'kept', () async {
      await signedIn();
      google.answer(StandInGoogle.tokenPath, [
        (200, StandInGoogle.renewed('access-2')),
      ]);

      final again = signInOver(secrets);

      expect(await again.isSignedIn(), isTrue);
      expect(await again.accessToken(), 'access-2');
    });

    test('another sign-in that Google gives with it is kept in place of the '
        'old one', () async {
      final signIn = await signedIn();
      google.answer(StandInGoogle.tokenPath, [
        (200, {...StandInGoogle.renewed('access-2'), 'refresh_token': 'r-2'}),
      ]);

      await signIn.accessToken(fresh: true);

      expect(await secrets.read(GoogleSignIn.tokenName), 'r-2');
    });

    test('a sign-in Google no longer takes is no longer kept', () async {
      final signIn = await signedIn();
      google.answer(StandInGoogle.tokenPath, [
        (400, {'error': 'invalid_grant'}),
      ]);

      await expectLater(
        signIn.accessToken(fresh: true),
        fails(GoogleFailure.signInEnded),
      );

      expect(await signIn.isSignedIn(), isFalse);
      expect(await secrets.read(GoogleSignIn.tokenName), isNull);
      // And Google is not asked about it again.
      google.asked.clear();
      await expectLater(signIn.accessToken(), fails(GoogleFailure.signInEnded));
      expect(google.asked, isEmpty);
    });

    test('a sign-in stays when Google cannot be reached or answers '
        'something else', () async {
      final signIn = await signedIn();
      for (final (answer, failure) in <((int, Object?), GoogleFailure)>[
        ((503, ''), GoogleFailure.unreachable),
        ((401, {'error': 'invalid_client'}), GoogleFailure.secretRefused),
        ((200, 'not json'), GoogleFailure.unexpected),
      ]) {
        google.answer(StandInGoogle.tokenPath, [answer]);
        await expectLater(signIn.accessToken(fresh: true), fails(failure));
        expect(await secrets.read(GoogleSignIn.tokenName), 'refresh-1');
      }
      // The one in memory is still good for its hour.
      expect(await signIn.accessToken(), 'access-1');
    });

    test('without a sign-in there is none, and Google is not asked', () async {
      final signIn = signInOver(secrets);

      await expectLater(signIn.accessToken(), fails(GoogleFailure.signInEnded));
      expect(google.asked, isEmpty);
    });
  });

  group('signing out', () {
    test('removes the sign-in from this PC and tells Google', () async {
      final signIn = await signedIn();
      google.answer(StandInGoogle.revokePath, [(200, '')]);

      expect(await signIn.signOut(), isTrue);

      expect(await signIn.isSignedIn(), isFalse);
      expect(await secrets.read(GoogleSignIn.tokenName), isNull);
      expect(google.asked, hasLength(1));
      expect(google.formsTo(StandInGoogle.revokePath), [
        {'token': 'refresh-1'},
      ]);
      await expectLater(signIn.accessToken(), fails(GoogleFailure.signInEnded));
    });

    test('removes it also when Google cannot be told, and says so', () async {
      final signIn = await signedIn();
      await google.close();

      expect(await signIn.signOut(), isFalse);

      expect(await secrets.read(GoogleSignIn.tokenName), isNull);
      await expectLater(signIn.accessToken(), fails(GoogleFailure.signInEnded));
    });

    test('without a sign-in there is nothing to do', () async {
      final signIn = signInOver(secrets);

      expect(await signIn.signOut(), isTrue);
      expect(google.asked, isEmpty);
    });

    test(
      'what Google answers after the user signed out is not taken',
      () async {
        final signIn = await signedIn();
        google
          ..answer(StandInGoogle.revokePath, [(200, '')])
          ..answer(StandInGoogle.tokenPath, [
            (
              200,
              {...StandInGoogle.renewed('access-2'), 'refresh_token': 'r-2'},
            ),
          ]);

        // Asked for anew, and signed out before the answer is in.
        final renewing = signIn.accessToken(fresh: true);
        final out = signIn.signOut();

        await expectLater(renewing, fails(GoogleFailure.signInEnded));
        await out;
        expect(await signIn.isSignedIn(), isFalse);
        expect(await secrets.read(GoogleSignIn.tokenName), isNull);
        await expectLater(
          signIn.accessToken(),
          fails(GoogleFailure.signInEnded),
        );
      },
    );
  });
}
