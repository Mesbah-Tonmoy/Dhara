// The Google Drive row of Settings and the dialog it opens, in the whole
// app, with stand-ins for Google that never touch the network.
import 'dart:async';

import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/core/db/library_isolate.dart';
import 'package:dhara/core/secrets/secret_store.dart';
import 'package:dhara/core/settings/key_value_store.dart';
import 'package:dhara/features/google/google_account.dart';
import 'package:dhara/features/google/google_auth.dart';
import 'package:dhara/features/google/google_drive.dart';
import 'package:dhara/features/google/google_sign_in.dart';
import 'package:dhara/features/sources/source_store.dart';
import 'package:dhara/features/sync/sync_controller.dart';
import 'package:dhara/features/sync/sync_words.dart';
import 'package:dhara/widgets/buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_app.dart';

const _id = 'client-9.apps.example';
const _secret = 'client-secret-9';

/// Stands in for Google's sign-in service.
class _Auth implements GoogleAuth {
  /// Why no code is given; `null` gives one.
  GoogleFailure? refuses;

  /// The user typed the code and agreed.
  var agreed = false;
  final revoked = <String>[];

  @override
  Future<GoogleCode> requestCode() async {
    if (refuses case final failure?) throw GoogleException(failure);
    return GoogleCode(
      userCode: 'GQVQ-JKEC',
      address: GoogleAuth.signInAddress,
      deviceCode: 'device-1',
      validFor: const Duration(minutes: 30),
      interval: const Duration(seconds: 5),
    );
  }

  @override
  Future<GoogleAnswer> ask(GoogleCode code) async =>
      agreed ? const GoogleGranted(_token) : const GoogleWaiting();

  @override
  Future<GoogleToken> renew(String refresh) async => _token;

  @override
  Future<bool> revoke(String refresh) async {
    revoked.add(refresh);
    return true;
  }

  @override
  void close() {}

  static const _token = GoogleToken(
    access: 'access-1',
    validFor: Duration(hours: 1),
    refresh: 'refresh-1',
  );
}

/// Stands in for the app's folder on Drive: empty, and notes what is
/// written.
class _Drive implements GoogleDrive {
  final written = <String>[];

  @override
  Future<List<DriveFile>> list() async => const [];

  @override
  Future<Uint8List?> read(DriveFile file, {required int maxBytes}) async =>
      null;

  @override
  Future<void> write(
    String name,
    List<int> bytes, {
    DriveFile? replacing,
  }) async => written.add(name);

  @override
  void close() {}
}

/// What a test needs of one copy of the app.
class _Copy {
  _Copy({Map<String, Object>? settings})
    : settings = MemoryKeyValueStore(settings);

  final secrets = MemorySecretStore();
  final MemoryKeyValueStore settings;
  final auth = _Auth();
  final drive = _Drive();
  late final SyncController sync;
  late final GoogleAccountController google;

  /// The wait of a sign-in that is under way.
  Completer<void>? waiting;

  Future<void> keepClient() async {
    await secrets.write(GoogleAccountController.appIdName, _id);
    await secrets.write(GoogleAccountController.appSecretName, _secret);
  }

  Future<void> keepSignIn() async {
    await keepClient();
    await secrets.write(GoogleSignIn.tokenName, 'refresh-0');
    await settings.setInt(SyncController.driveKey, 1);
  }

  /// Starts the app and opens Settings; without [devTools] it is a
  /// production build, which can sign in to Google only if it was given
  /// its client ([builtIn]).
  Future<void> boot(
    WidgetTester tester, {
    bool devTools = true,
    bool builtIn = false,
  }) async {
    tester.view
      ..physicalSize = const Size(1280, 720)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = LibraryDb.inMemory();
    addTearDown(db.close);
    sync = SyncController(
      library: LocalLibrary(db),
      settings: settings,
      sources: SourceStore(starter: const []),
      pickFolder: () async => null,
    );
    addTearDown(sync.dispose);
    google = GoogleAccountController(
      secrets: secrets,
      sync: sync,
      builtIn: builtIn ? const GoogleApp(id: _id, secret: _secret) : null,
      newAuth: (app) => auth,
      newDrive: (access) => drive,
      wait: (time) => (waiting = Completer<void>()).future,
    );
    addTearDown(google.dispose);
    await google.load();
    await tester.pumpWidget(
      testApp(
        devTools: devTools,
        sync: sync,
        google: devTools || builtIn ? google : null,
      ).app,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('rail-settings')));
    await tester.pumpAndSettle();
  }
}

final _row = find.byKey(const Key('set-drive'), skipOffstage: false);

String _hint(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(
        of: _row,
        matching: find.byType(Text, skipOffstage: false),
      ),
    )
    .map((text) => text.data)
    .join(' | ');

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

/// Brings [target] into view and clicks it.
Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder _key(String key) => find.byKey(Key(key), skipOffstage: false);

void main() {
  group('what Settings says of Drive', () {
    final now = DateTime(2026, 12, 18, 12);
    String said({
      bool signedIn = true,
      bool on = true,
      bool syncing = false,
      GoogleFailure? problem,
      DateTime? syncedAt,
      bool unheard = false,
      int otherCopies = 0,
    }) => driveStatus(
      signedIn: signedIn,
      on: on,
      syncing: syncing,
      problem: problem,
      syncedAt: syncedAt,
      now: now,
      unheard: unheard,
      otherCopies: otherCopies,
    );

    test('off, signed in, syncing, and when it last synced', () {
      expect(said(signedIn: false, on: false), startsWith('Off. Sign in'));
      expect(
        said(signedIn: false, on: false, unheard: true),
        startsWith('Signed out on this PC. Google could not be told'),
      );
      expect(
        said(signedIn: false),
        startsWith('The sign-in to Google is over'),
      );
      expect(said(), 'Signed in to Google. Not synced yet.');
      expect(said(syncing: true), 'Syncing with your Google Drive …');
      expect(
        said(
          syncedAt: now.subtract(const Duration(minutes: 5)),
          otherCopies: 2,
        ),
        'Signed in to Google. Synced 5 minutes ago, with 2 other copies '
        'of Dhara.',
      );
    });

    test('every problem has words of its own kind, and none names a '
        'secret', () {
      for (final failure in GoogleFailure.values) {
        expect(said(problem: failure), isNot(contains('Signed in')));
        expect(signInFailure(failure), isNotEmpty);
      }
      expect(said(problem: GoogleFailure.driveFull), contains('is full'));
      expect(
        said(problem: GoogleFailure.unreachable),
        contains('could not be reached'),
      );
    });
  });

  testWidgets('a production build that was given a client asks for none: '
      'it gets a code at once, and has no client to remove', (tester) async {
    final copy = _Copy();
    await copy.boot(tester, devTools: false, builtIn: true);

    expect(_hint(tester), contains('Off. Sign in to Google'));
    expect(
      find.textContaining(
        'Google too, but only if you sign in',
        skipOffstage: false,
      ),
      findsOneWidget,
    );

    await _tap(tester, _key('set-drive-sign-in'));
    expect(find.byKey(const Key('drive-client-id')), findsNothing);
    expect(find.byKey(const Key('drive-client-secret')), findsNothing);
    expect(find.byKey(const Key('drive-client-remove')), findsNothing);
    expect(find.textContaining(_id), findsNothing);
    expect(find.textContaining(_secret), findsNothing);

    await _tap(tester, find.byKey(const Key('drive-get-code')));
    expect(find.byKey(const Key('drive-code')), findsOneWidget);
    // Nothing of the client went into the storage, or into a setting.
    expect(await copy.secrets.read(GoogleAccountController.appIdName), isNull);
    expect(
      await copy.secrets.read(GoogleAccountController.appSecretName),
      isNull,
    );
    expect(copy.settings.values, isEmpty);
    await _tap(tester, find.byKey(const Key('drive-cancel')));
  });

  testWidgets('a production build made without a client cannot sign in to '
      'Google, and says nothing of it', (tester) async {
    final copy = _Copy();
    await copy.boot(tester, devTools: false);

    expect(_key('set-sync'), findsOneWidget);
    expect(_row, findsNothing);
    expect(
      find.textContaining('Google too', skipOffstage: false),
      findsNothing,
    );
  });

  testWidgets('off: the row says what signing in would mean, and the '
      'dialog first asks for the client, which is kept and not shown '
      'again', (tester) async {
    final copy = _Copy();
    await copy.boot(tester);

    expect(_hint(tester), contains('Off. Sign in to Google'));
    expect(_hint(tester), contains('Google keeps it.'));
    expect(_key('set-drive-now'), findsNothing);
    expect(_key('set-drive-sign-out'), findsNothing);
    expect(_key('set-drive-stop'), findsNothing);
    // And the page says who may be contacted.
    expect(
      find.textContaining(
        'Google too, but only if you sign in',
        skipOffstage: false,
      ),
      findsOneWidget,
    );

    await _tap(tester, _key('set-drive-sign-in'));
    expect(find.text('Sync through Google Drive'), findsOneWidget);
    expect(find.byKey(const Key('drive-get-code')), findsNothing);
    expect(
      _text(tester, 'drive-client-hint'),
      contains('are kept until the app closes'),
    );
    // The secret is typed as dots.
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(const Key('drive-client-secret')),
              matching: find.byType(EditableText),
            ),
          )
          .obscureText,
      isTrue,
    );

    // Half a client is none.
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('drive-client-id')),
        matching: find.byType(EditableText),
      ),
      _id,
    );
    await _tap(tester, find.byKey(const Key('drive-client-save')));
    expect(find.textContaining('That is no client secret'), findsOneWidget);
    expect(copy.google.hasApp, isFalse);

    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('drive-client-secret')),
        matching: find.byType(EditableText),
      ),
      _secret,
    );
    await _tap(tester, find.byKey(const Key('drive-client-save')));

    expect(copy.google.hasApp, isTrue);
    expect(await copy.secrets.read(GoogleAccountController.appIdName), _id);
    expect(
      await copy.secrets.read(GoogleAccountController.appSecretName),
      _secret,
    );
    expect(find.byKey(const Key('drive-get-code')), findsOneWidget);
    expect(find.byKey(const Key('drive-client-secret')), findsNothing);
    expect(find.textContaining(_id), findsNothing);
    expect(find.textContaining(_secret), findsNothing);
    expect(copy.settings.values, isEmpty);
  });

  testWidgets('Get a code shows the address and the code, which can be '
      'copied; once the user agreed it is signed in and syncs', (tester) async {
    final copied = <String?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String?);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final copy = _Copy();
    await copy.keepClient();
    await copy.boot(tester);

    await _tap(tester, _key('set-drive-sign-in'));
    await _tap(tester, find.byKey(const Key('drive-get-code')));

    expect(_text(tester, 'drive-address'), 'https://www.google.com/device');
    expect(_text(tester, 'drive-code'), 'GQVQ-JKEC');
    expect(_text(tester, 'drive-waiting'), contains('good for 30 minutes'));
    expect(copy.google.isSignedIn, isFalse);

    await _tap(tester, find.byKey(const Key('drive-copy-address')));
    await _tap(tester, find.byKey(const Key('drive-copy-code')));
    expect(copied, ['https://www.google.com/device', 'GQVQ-JKEC']);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // The user has typed it on Google's page and agreed.
    copy.auth.agreed = true;
    copy.waiting!.complete();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('drive-signed-in')), findsOneWidget);
    expect(find.byKey(const Key('drive-code')), findsNothing);
    expect(await copy.secrets.read(GoogleSignIn.tokenName), 'refresh-1');
    expect(copy.sync.driveOn, isTrue);
    expect(copy.drive.written, hasLength(1));

    await _tap(tester, find.byKey(const Key('drive-close')));
    expect(_hint(tester), contains('Signed in to Google. Synced just now'));
    expect(_key('set-drive-now'), findsOneWidget);
    expect(_key('set-drive-sign-out'), findsOneWidget);
    expect(_key('set-drive-sign-in'), findsNothing);
  });

  testWidgets('a try is given up with Cancel, and by closing the dialog', (
    tester,
  ) async {
    final copy = _Copy();
    await copy.keepClient();
    await copy.boot(tester);
    await _tap(tester, _key('set-drive-sign-in'));

    await _tap(tester, find.byKey(const Key('drive-get-code')));
    expect(copy.google.code, isNotNull);
    await _tap(tester, find.byKey(const Key('drive-cancel')));
    expect(copy.google.code, isNull);
    expect(find.byKey(const Key('drive-get-code')), findsOneWidget);

    await _tap(tester, find.byKey(const Key('drive-get-code')));
    expect(copy.google.code, isNotNull);
    await _tap(tester, find.byKey(const Key('drive-close')));
    expect(copy.google.code, isNull);

    // A yes that comes now signs nobody in.
    copy.auth.agreed = true;
    copy.waiting!.complete();
    await tester.pumpAndSettle();
    expect(copy.google.isSignedIn, isFalse);
    expect(await copy.secrets.read(GoogleSignIn.tokenName), isNull);
    expect(_hint(tester), contains('Off.'));
  });

  testWidgets('what stood in the way is said in the dialog', (tester) async {
    final copy = _Copy();
    await copy.keepClient();
    copy.auth.refuses = GoogleFailure.clientUnknown;
    await copy.boot(tester);
    await _tap(tester, _key('set-drive-sign-in'));

    await _tap(tester, find.byKey(const Key('drive-get-code')));

    expect(
      _text(tester, 'drive-failure'),
      contains('Google knows no client of this client ID'),
    );
    expect(find.byKey(const Key('drive-code')), findsNothing);

    // The client can be taken out, and another typed.
    await _tap(tester, find.byKey(const Key('drive-client-remove')));
    expect(copy.google.hasApp, isFalse);
    expect(find.byKey(const Key('drive-client-id')), findsOneWidget);
  });

  testWidgets('signed in: Sync now syncs, and Sign out ends it', (
    tester,
  ) async {
    final copy = _Copy();
    await copy.keepSignIn();
    await copy.boot(tester);

    expect(_hint(tester), contains('Signed in to Google. Not synced yet.'));
    await _tap(tester, _key('set-drive-now'));
    expect(copy.drive.written, hasLength(1));
    expect(_hint(tester), contains('Synced just now'));

    await _tap(tester, _key('set-drive-sign-out'));

    expect(copy.google.isSignedIn, isFalse);
    expect(copy.auth.revoked, ['refresh-0']);
    expect(await copy.secrets.read(GoogleSignIn.tokenName), isNull);
    expect(copy.sync.driveOn, isFalse);
    expect(_hint(tester), contains('Off. Sign in to Google'));
    expect(
      tester.widget<DharaButton>(_key('set-drive-sign-in')).label,
      'Sign in…',
    );
  });

  testWidgets('a sign-in that is over: sign in again, or stop', (tester) async {
    final copy = _Copy(settings: {SyncController.driveKey: 1});
    await copy.keepClient();
    await copy.boot(tester);

    expect(_hint(tester), contains('The sign-in to Google is over'));
    expect(
      tester.widget<DharaButton>(_key('set-drive-sign-in')).label,
      'Sign in again…',
    );

    await _tap(tester, _key('set-drive-stop'));

    expect(copy.sync.driveOn, isFalse);
    expect(_hint(tester), contains('Off. Sign in to Google'));
    expect(_key('set-drive-stop'), findsNothing);
  });
}
