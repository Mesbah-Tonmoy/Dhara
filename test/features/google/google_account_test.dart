// The user's Google account as Settings drives it: a client typed in, a
// sign-in with a code, the sync that follows, and a sign-out; against
// stand-ins for Google's sign-in service and for Drive. Waiting is the
// test's own: the app waits until the test says that the time is over.
import 'dart:async';

import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/core/db/library_isolate.dart';
import 'package:dhara/core/secrets/secret_store.dart';
import 'package:dhara/core/settings/key_value_store.dart';
import 'package:dhara/features/google/google_account.dart';
import 'package:dhara/features/google/google_auth.dart';
import 'package:dhara/features/google/google_sign_in.dart';
import 'package:dhara/features/sources/source_store.dart';
import 'package:dhara/features/sync/sync_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/stand_in_drive.dart';
import '../../support/stand_in_google.dart';
import '../../support/test_app.dart';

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

/// The waits of a sign-in: each lasts until the test lets it pass.
class _Waits {
  final _open = <Completer<void>>[];

  Future<void> call(Duration time) {
    final wait = Completer<void>();
    _open.add(wait);
    return wait.future;
  }

  /// Ends the wait that is under way, once one is.
  Future<void> pass() async {
    while (_open.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    _open.removeAt(0).complete();
  }

  /// Ends every wait, so that nothing is left waiting when a test ends.
  void end() {
    for (final wait in _open) {
      wait.complete();
    }
    _open.clear();
  }
}

const _id = 'client-9.apps.example';
const _secret = 'client-secret-9';

void main() {
  late StandInGoogle google;
  late StandInDrive drive;
  late MemorySecretStore secrets;
  late MemoryKeyValueStore settings;
  late SyncController sync;
  late _Waits waits;

  /// The accounts a test closed itself.
  final closed = <GoogleAccountController>{};

  /// The clients the app signed in as.
  late List<GoogleApp> apps;

  setUp(() async {
    google = await StandInGoogle.start();
    drive = await StandInDrive.start();
    secrets = MemorySecretStore();
    settings = MemoryKeyValueStore();
    waits = _Waits();
    apps = [];
    final db = LibraryDb.inMemory();
    sync = SyncController(
      library: LocalLibrary(db),
      settings: settings,
      sources: SourceStore(starter: [testSource('films')]),
    );
    addTearDown(google.close);
    addTearDown(drive.close);
    addTearDown(db.close);
    addTearDown(() async {
      sync.dispose();
      if (sync.isSyncing) await sync.syncNow();
    });
  });

  GoogleAccountController accountOver(SecretStore store, {GoogleApp? builtIn}) {
    final account = GoogleAccountController(
      secrets: store,
      sync: sync,
      builtIn: builtIn,
      newAuth: (app) {
        apps.add(app);
        return GoogleAuth(
          app: app,
          http: google.server.client(),
          endpoint: google.server.url('/'),
        );
      },
      newDrive: drive.drive,
      wait: waits.call,
    );
    addTearDown(() {
      // A test may have closed it already.
      if (closed.add(account)) account.dispose();
      waits.end();
    });
    return account;
  }

  /// Waits until [done] holds, looking again whenever [account] changes.
  Future<void> until(
    GoogleAccountController account,
    bool Function() done,
  ) async {
    if (done()) return;
    final reached = Completer<void>();
    void look() {
      if (!reached.isCompleted && done()) reached.complete();
    }

    account.addListener(look);
    try {
      await reached.future.timeout(const Duration(seconds: 20));
    } finally {
      account.removeListener(look);
    }
  }

  /// An account with a client saved, loaded.
  Future<GoogleAccountController> withClient() async {
    final account = accountOver(secrets);
    await account.load();
    expect(await account.saveApp(_id, _secret), isNull);
    return account;
  }

  /// Signs [account] in: the user types the code and agrees at once.
  Future<void> signIn(GoogleAccountController account) async {
    google
      ..answer(StandInGoogle.codePath, [(200, StandInGoogle.code)])
      ..answer(StandInGoogle.tokenPath, [(200, StandInGoogle.granted)]);
    final done = account.signIn();
    await waits.pass();
    await done;
    expect(account.isSignedIn, isTrue);
    google.asked.clear();
  }

  /// What a PC keeps that was signed in when the app was last closed.
  Future<void> keepSignIn() async {
    await secrets.write(GoogleAccountController.appIdName, _id);
    await secrets.write(GoogleAccountController.appSecretName, _secret);
    await secrets.write(GoogleSignIn.tokenName, 'refresh-1');
    await settings.setInt(SyncController.driveKey, 1);
  }

  group('before anything is kept', () {
    test(
      'there is no client and no sign-in, and Google is not asked',
      () async {
        final account = accountOver(secrets);
        expect(account.isLoaded, isFalse);

        await account.load();
        await account.signIn();
        await account.signOut();
        account.cancel();

        expect(account.isLoaded, isTrue);
        expect(account.unreadable, isFalse);
        expect(account.hasApp, isFalse);
        expect(account.isSignedIn, isFalse);
        expect(account.code, isNull);
        expect(account.keptAfterRestart, isFalse);
        expect(apps, isEmpty);
        expect(google.asked, isEmpty);
        expect(drive.asked, isEmpty);
        expect(sync.drive, isNull);
        expect(sync.driveOn, isFalse);
      },
    );

    test('a secure storage that does not work is said', () async {
      final account = accountOver(_BrokenStore());

      await account.load();

      expect(account.isLoaded, isTrue);
      expect(account.unreadable, isTrue);
      expect(account.hasApp, isFalse);
      expect(await account.saveApp(_id, _secret), GoogleAppProblem.storage);
      expect(account.hasApp, isFalse);
    });
  });

  group('the client', () {
    test('is kept in the secure storage, under two names, as it was '
        'typed but for the blanks around it', () async {
      final account = accountOver(secrets);
      await account.load();

      expect(await account.saveApp('  $_id\n', ' $_secret '), isNull);

      expect(account.hasApp, isTrue);
      expect(await secrets.read('google-client-id'), _id);
      expect(await secrets.read('google-client-secret'), _secret);
      expect(apps.single.id, _id);
      expect(apps.single.secret, _secret);
      expect(google.asked, isEmpty, reason: 'saving asks nobody');
      expect(settings.values, isEmpty, reason: 'no setting holds it');
    });

    test('what cannot be an id or a secret is refused and not kept', () async {
      final account = accountOver(secrets);
      await account.load();

      for (final id in ['', '   ', 'two words', 'tab\there', 'ü', 'a' * 257]) {
        expect(
          await account.saveApp(id, _secret),
          GoogleAppProblem.notAnId,
          reason: id,
        );
      }
      for (final secret in ['', 'line\nbreak', 'a' * 257]) {
        expect(
          await account.saveApp(_id, secret),
          GoogleAppProblem.notASecret,
          reason: secret,
        );
      }

      expect(account.hasApp, isFalse);
      expect(await secrets.read(GoogleAccountController.appIdName), isNull);
      expect(apps, isEmpty);
    });

    test('is found again at the next start, and can be removed', () async {
      await (await withClient()).saveApp(_id, _secret);

      final again = accountOver(secrets);
      await again.load();
      expect(again.hasApp, isTrue);
      expect(again.isSignedIn, isFalse);
      expect(apps.last.id, _id);

      expect(await again.removeApp(), isNull);
      expect(again.hasApp, isFalse);
      expect(await secrets.read(GoogleAccountController.appIdName), isNull);
      expect(await secrets.read(GoogleAccountController.appSecretName), isNull);
      await again.signIn();
      expect(google.asked, isEmpty);
    });
  });

  group('a build that was given its client', () {
    const given = GoogleApp(id: 'built-7.apps.example', secret: 'built-in-7');

    test('signs in as that one with nothing typed, and keeps the sign-in '
        'alone', () async {
      final account = accountOver(secrets, builtIn: given);
      expect(account.appIsBuiltIn, isTrue);
      await account.load();

      expect(account.hasApp, isTrue);
      expect(account.isSignedIn, isFalse);
      expect(apps.single.id, given.id);
      expect(google.asked, isEmpty);

      await signIn(account);

      expect(await secrets.read(GoogleSignIn.tokenName), 'refresh-1');
      expect(await secrets.read(GoogleAccountController.appIdName), isNull);
      expect(await secrets.read(GoogleAccountController.appSecretName), isNull);
      expect(sync.driveOn, isTrue);
      expect(drive.files.values.single.parents, [drive.appFolder]);

      // At the next start it is signed in still, as the same client.
      final again = accountOver(secrets, builtIn: given);
      await again.load();
      expect(again.isSignedIn, isTrue);
      expect(apps.last.id, given.id);
      expect(apps.last.secret, given.secret);
    });

    test('takes no other client: none is saved, none removed, and one '
        'that was typed on this PC before is not used', () async {
      await secrets.write(GoogleAccountController.appIdName, _id);
      await secrets.write(GoogleAccountController.appSecretName, _secret);
      final account = accountOver(secrets, builtIn: given);
      await account.load();

      expect(apps.single.id, given.id);
      expect(
        await account.saveApp('other.apps.example', 'other-secret'),
        GoogleAppProblem.storage,
      );
      expect(await account.removeApp(), GoogleAppProblem.storage);
      expect(account.hasApp, isTrue);
      expect(apps.single.id, given.id);
      expect(await secrets.read(GoogleAccountController.appIdName), _id);
      expect(
        await secrets.read(GoogleAccountController.appSecretName),
        _secret,
      );
    });

    test('a secure storage that does not work is said, and nothing is '
        'kept of a sign-in', () async {
      final account = accountOver(_BrokenStore(), builtIn: given);
      await account.load();

      expect(account.unreadable, isTrue);
      expect(account.isSignedIn, isFalse);
      expect(account.hasApp, isTrue);
    });

    test('what a build was given is a client only if both parts can be '
        'one\'s', () {
      final app = GoogleAccountController.appOf(given.id, given.secret)!;
      expect((app.id, app.secret), (given.id, given.secret));
      for (final (id, secret) in [
        ('', ''),
        (given.id, ''),
        ('', given.secret),
        ('two words', given.secret),
        (given.id, 'two words'),
        (given.id, 'line\nbreak'),
        ('i' * 257, given.secret),
        (given.id, 's' * 257),
        (given.id, 'sécret'),
      ]) {
        expect(
          GoogleAccountController.appOf(id, secret),
          isNull,
          reason: '$id / $secret',
        );
      }
    });
  });

  group('signing in', () {
    test('shows the code, waits for the user, keeps the sign-in and syncs '
        'through Drive', () async {
      final account = await withClient();
      google
        ..answer(StandInGoogle.codePath, [(200, StandInGoogle.code)])
        ..answer(StandInGoogle.tokenPath, [
          StandInGoogle.pending,
          (200, StandInGoogle.granted),
        ]);

      final done = account.signIn();
      expect(account.isBusy, isTrue);
      await until(account, () => account.code != null);

      expect(account.isBusy, isFalse);
      expect(account.code!.userCode, 'GQVQ-JKEC');
      expect('${account.code!.address}', 'https://www.google.com/device');
      expect(account.isSignedIn, isFalse);
      expect(google.formsTo(StandInGoogle.codePath).single['client_id'], _id);
      expect(await secrets.read(GoogleSignIn.tokenName), isNull);

      // Not yet: the user is still typing.
      await waits.pass();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(account.code, isNotNull);
      expect(account.isSignedIn, isFalse);

      await waits.pass();
      await done;

      expect(account.isSignedIn, isTrue);
      expect(account.code, isNull);
      expect(account.failure, isNull);
      expect(await secrets.read(GoogleSignIn.tokenName), 'refresh-1');
      expect(sync.driveOn, isTrue);
      expect(sync.drive, isNotNull);
      expect(sync.driveProblem, isNull);
      expect(sync.syncedAt, isNotNull);
      expect(drive.files.values.single.parents, [drive.appFolder]);
      // The sign-in is in no setting.
      expect(settings.values.keys, {
        SyncController.driveKey,
        SyncController.syncedAtKey,
      });
    });

    test('given up: nothing is kept, and Google is asked no more', () async {
      final account = await withClient();
      google
        ..answer(StandInGoogle.codePath, [(200, StandInGoogle.code)])
        ..answer(StandInGoogle.tokenPath, [(200, StandInGoogle.granted)]);
      final done = account.signIn();
      await until(account, () => account.code != null);

      account.cancel();
      expect(account.code, isNull);
      expect(account.isBusy, isFalse);
      await waits.pass();
      await done;

      expect(account.isSignedIn, isFalse);
      expect(account.failure, isNull);
      expect(google.formsTo(StandInGoogle.tokenPath), isEmpty);
      expect(await secrets.read(GoogleSignIn.tokenName), isNull);
      expect(sync.driveOn, isFalse);
      expect(drive.asked, isEmpty);

      // And another try is a new one.
      await signIn(account);
      expect(sync.driveOn, isTrue);
    });

    test('a no on Google\'s page is said', () async {
      final account = await withClient();
      google
        ..answer(StandInGoogle.codePath, [(200, StandInGoogle.code)])
        ..answer(StandInGoogle.tokenPath, [
          (403, {'error': 'access_denied'}),
        ]);

      final done = account.signIn();
      await waits.pass();
      await done;

      expect(account.failure, GoogleFailure.denied);
      expect(account.code, isNull);
      expect(account.isSignedIn, isFalse);
      expect(sync.driveOn, isFalse);
    });

    test(
      'a client Google does not take is said, and no code is shown',
      () async {
        final account = await withClient();
        google.answer(StandInGoogle.codePath, [
          (401, {'error': 'invalid_client'}),
        ]);

        await account.signIn();

        expect(account.failure, GoogleFailure.clientUnknown);
        expect(account.code, isNull);
        expect(account.isBusy, isFalse);
        // Another client can be typed, which is then the one asked as.
        expect(await account.saveApp('other-client', _secret), isNull);
        expect(account.failure, isNull);
        expect(apps.last.id, 'other-client');
      },
    );

    test('a secret that is not the client\'s shows only once the code '
        'is asked about, and is said as that', () async {
      final account = await withClient();
      google
        ..answer(StandInGoogle.codePath, [(200, StandInGoogle.code)])
        ..answer(StandInGoogle.tokenPath, [
          (401, {'error': 'invalid_client'}),
        ]);

      final done = account.signIn();
      await until(account, () => account.code != null);
      await waits.pass();
      await done;

      expect(account.failure, GoogleFailure.secretRefused);
      expect(account.code, isNull);
      expect(account.isSignedIn, isFalse);
      expect(await secrets.read(GoogleSignIn.tokenName), isNull);
    });

    test('closing the app while it waits gives the try up', () async {
      final account = await withClient();
      google
        ..answer(StandInGoogle.codePath, [(200, StandInGoogle.code)])
        ..answer(StandInGoogle.tokenPath, [(200, StandInGoogle.granted)]);
      final done = account.signIn();
      await until(account, () => account.code != null);
      closed.add(account);
      account.dispose();
      await waits.pass();
      await done;

      expect(google.formsTo(StandInGoogle.tokenPath), isEmpty);
      expect(await secrets.read(GoogleSignIn.tokenName), isNull);
      expect(sync.driveOn, isFalse);
    });
  });

  group('at the next start', () {
    test('a sign-in that is kept gives the sync its Drive back, and '
        'Google is asked only when it syncs', () async {
      await keepSignIn();
      google.answer(StandInGoogle.tokenPath, [
        (200, StandInGoogle.renewed('access-1')),
      ]);
      final account = accountOver(secrets);

      await account.load();

      expect(account.hasApp, isTrue);
      expect(account.isSignedIn, isTrue);
      expect(sync.drive, isNotNull);
      expect(google.asked, isEmpty);
      expect(drive.asked, isEmpty);

      await sync.syncNow();

      expect(sync.driveProblem, isNull);
      expect(drive.files, hasLength(1));
      final renewal = google.formsTo(StandInGoogle.tokenPath).single;
      expect(renewal['refresh_token'], 'refresh-1');
      expect(renewal['client_id'], _id);
    });

    test('a sign-in Google has ended is over here too: Drive stays '
        'switched on, nothing more is asked, and signing in again '
        'goes on', () async {
      await keepSignIn();
      google.answer(StandInGoogle.tokenPath, [
        (400, {'error': 'invalid_grant'}),
      ]);
      final account = accountOver(secrets);
      await account.load();
      expect(account.isSignedIn, isTrue);

      await sync.syncNow();

      expect(account.isSignedIn, isFalse);
      expect(sync.drive, isNull);
      expect(sync.driveOn, isTrue);
      expect(await secrets.read(GoogleSignIn.tokenName), isNull);
      expect(account.hasApp, isTrue);

      google.asked.clear();
      await sync.syncNow();
      expect(sync.driveProblem, GoogleFailure.appRefused);
      expect(google.asked, isEmpty);
      expect(drive.asked, isEmpty);

      await signIn(account);
      expect(sync.driveProblem, isNull);
      expect(drive.files, hasLength(1));
    });

    test('a client without a sign-in is no sign-in', () async {
      await keepSignIn();
      await secrets.delete(GoogleSignIn.tokenName);
      final account = accountOver(secrets);

      await account.load();

      expect(account.hasApp, isTrue);
      expect(account.isSignedIn, isFalse);
      expect(sync.drive, isNull);
    });
  });

  group('signing out', () {
    test('removes the sign-in, tells Google, and syncs through Drive no '
        'more; the file there and the client stay', () async {
      final account = await withClient();
      await signIn(account);
      google.answer(StandInGoogle.revokePath, [(200, '')]);
      drive.asked.clear();

      await account.signOut();

      expect(account.isSignedIn, isFalse);
      expect(account.isBusy, isFalse);
      expect(account.signedOutUnheard, isFalse);
      expect(account.hasApp, isTrue);
      expect(await secrets.read(GoogleSignIn.tokenName), isNull);
      expect(
        google.formsTo(StandInGoogle.revokePath).single['token'],
        'refresh-1',
      );
      expect(sync.driveOn, isFalse);
      expect(sync.drive, isNull);
      expect(sync.syncedAt, isNull);
      expect(drive.files, hasLength(1));

      await sync.syncNow();
      expect(drive.asked, isEmpty);
    });

    test('that Google could not be told is said, and it is signed out '
        'here all the same', () async {
      final account = await withClient();
      await signIn(account);
      google.answer(StandInGoogle.revokePath, [(503, '')]);

      await account.signOut();

      expect(account.isSignedIn, isFalse);
      expect(account.signedOutUnheard, isTrue);
      expect(await secrets.read(GoogleSignIn.tokenName), isNull);
      expect(sync.driveOn, isFalse);

      // Signing in again takes that back.
      await signIn(account);
      expect(account.signedOutUnheard, isFalse);
    });

    test(
      'while signed in, the client is neither changed nor removed',
      () async {
        final account = await withClient();
        await signIn(account);

        expect(await account.saveApp('other', 'other'), isNotNull);
        expect(await account.removeApp(), isNotNull);

        expect(await secrets.read(GoogleAccountController.appIdName), _id);
        expect(apps, hasLength(1));
        expect(account.isSignedIn, isTrue);
      },
    );
  });
}
