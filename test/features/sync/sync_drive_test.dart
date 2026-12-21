// Syncing through the app's folder on Drive: several libraries, each with
// a controller of its own, and one stand-in for the Drive API that holds
// their files in memory, as one Google account does for the user's PCs.
import 'dart:convert';
import 'dart:io';

import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/core/db/library_isolate.dart';
import 'package:dhara/core/settings/key_value_store.dart';
import 'package:dhara/features/google/google_auth.dart';
import 'package:dhara/features/google/google_drive.dart';
import 'package:dhara/features/history/history_store.dart';
import 'package:dhara/features/my_list/my_list_store.dart';
import 'package:dhara/features/sources/source_store.dart';
import 'package:dhara/features/sync/sync_controller.dart';
import 'package:dhara/features/sync/sync_file.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/stand_in_drive.dart';
import '../../support/test_app.dart';

// `testSource('films')` lies at http://10.0.0.1/films/.
const _film = 'http://10.0.0.1/films/Vivarium%20(2019).mkv';
const _other = 'http://10.0.0.1/films/Tenet%20(2020).mkv';

/// One PC: its own library and settings, signed in to the Drive the
/// others are signed in to.
class _Pc {
  _Pc(StandInDrive server, {int firstTitle = 1, bool signedIn = true})
    : db = LibraryDb.inMemory() {
    for (final (offset, name, tmdb, key) in [
      (0, 'Vivarium', 458723, 'm|vivarium|2019'),
      (1, 'Tenet', 577922, 'm|tenet|2020'),
    ]) {
      db.db
        ..execute(
          'INSERT INTO titles (id, kind, name, tmdb_id, added_at) '
          'VALUES (?, 0, ?, ?, 0)',
          [firstTitle + offset, name, tmdb],
        )
        ..execute(
          'INSERT INTO title_keys (key, title, name) VALUES (?, ?, ?)',
          [key, firstTitle + offset, name],
        );
    }
    tenet = firstTitle + 1;
    drive = driveAt(server);
    sync = SyncController(
      library: LocalLibrary(db),
      settings: settings,
      sources: SourceStore(starter: [testSource('films')]),
      drive: signedIn ? drive : null,
      onMerged: () async => merges++,
      clock: () => DateTime.fromMillisecondsSinceEpoch(now),
    );
  }

  final LibraryDb db;
  final settings = MemoryKeyValueStore();
  late final GoogleDrive drive;
  late final SyncController sync;
  late final int tenet;

  /// What the sign-in says when asked for a token: `null` gives one.
  GoogleFailure? signIn;

  /// How often the app was told to read the library again.
  var merges = 0;
  var now = 1764000000000;

  final _drives = <GoogleDrive>[];

  /// The app's folder on [server], as this PC's sign-in reaches it.
  GoogleDrive driveAt(StandInDrive server) {
    final made = server.drive(({bool fresh = false}) async {
      if (signIn case final failure?) throw GoogleException(failure);
      return 'access-1';
    });
    _drives.add(made);
    return made;
  }

  DateTime _clock() => DateTime.fromMillisecondsSinceEpoch(now);
  HistoryStore get history => HistoryStore(db, now: _clock);
  MyListStore get list => MyListStore(db, now: _clock);

  void watch(String url, {int position = 600000}) => history.record(
    url,
    positionMs: position,
    durationMs: 6000000,
    finished: false,
  );

  List<String> get watched => [
    for (final entry in history.entries()) entry.url,
  ];

  Future<void> use() => sync.setDrive(true);

  /// The name this copy writes its file under, once it has synced.
  String get fileName {
    final number =
        db.db
                .select("SELECT value FROM marks WHERE name = 'sync_device'")
                .single['value']
            as int;
    return syncFileName('dhara-${number.toRadixString(16).padLeft(16, '0')}');
  }

  Future<void> close() async {
    sync.dispose();
    if (sync.isSyncing) await sync.syncNow();
    for (final drive in _drives) {
      drive.close();
    }
    db.close();
  }
}

void main() {
  late StandInDrive server;
  late _Pc a;
  late _Pc b;

  setUp(() async {
    server = await StandInDrive.start();
    a = _Pc(server);
    b = _Pc(server, firstTitle: 40);
    addTearDown(server.close);
    addTearDown(a.close);
    addTearDown(b.close);
  });

  void later([int minutes = 1]) {
    a.now += minutes * 60000;
    b.now = a.now;
  }

  /// The requests since the last look, in a few words each.
  List<String> requests() {
    final seen = [
      for (final (method, url) in server.asked)
        switch ((method, url.queryParameters)) {
          ('GET', {'alt': 'media'}) => 'read',
          ('GET', {'q': final String q}) when q.contains('mimeType') =>
            'folder',
          ('GET', _) => 'list',
          ('POST', _) when url.path == '/drive/v3/files' => 'new folder',
          ('POST', _) => 'new file',
          ('PATCH', _) => 'new bytes',
          _ => '$method ${url.path}',
        },
    ];
    server.asked.clear();
    return seen;
  }

  SyncFile fileOf(_Pc pc) {
    final stored = server.files.values.where(
      (file) => file.name == pc.fileName,
    );
    return readSyncFile(stored.single.bytes, isOnSource: (url) => true).file!;
  }

  group('without Drive switched on', () {
    test('Google is not asked, though there is a sign-in', () async {
      a.watch(_film);

      await a.sync.syncNow();
      a.sync
        ..soon(after: Duration.zero)
        ..start(
          first: const Duration(milliseconds: 1),
          every: const Duration(milliseconds: 5),
        );
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(a.sync.driveOn, isFalse);
      expect(server.asked, isEmpty);
      expect(server.files, isEmpty);
      expect(a.sync.syncedAt, isNull);
      expect(a.sync.driveProblem, isNull);
    });
  });

  group('through Drive', () {
    test(
      'a copy writes one file of its own into the app\'s folder there',
      () async {
        a.watch(_film);

        await a.use();

        expect(a.sync.driveOn, isTrue);
        expect(a.settings.values[SyncController.driveKey], 1);
        expect(a.sync.driveProblem, isNull);
        expect(a.sync.problem, isNull);
        expect(a.sync.syncedAt, DateTime.fromMillisecondsSinceEpoch(a.now));
        expect(a.sync.otherCopies, 0);
        expect(requests(), ['folder', 'folder', 'new folder', 'new file']);
        final stored = server.files.values.single;
        expect(stored.name, a.fileName);
        expect(stored.parents, [server.appFolder]);
        expect(fileOf(a).history.single.url, _film);
      },
    );

    test('what one PC knows reaches the other, and comes back no second '
        'time', () async {
      a
        ..watch(_film, position: 754000)
        ..list.add(a.tenet);
      await a.use();
      expect(a.merges, 0, reason: 'nothing came in');

      await b.use();

      expect(b.sync.otherCopies, 1);
      expect(b.watched, [_film]);
      expect(b.history.entries().single.position.inMilliseconds, 754000);
      expect(b.list.ids(), [b.tenet]);
      expect(b.merges, 1);
      expect(server.files, hasLength(2));

      // And back: a hears of b's file, which tells it nothing new.
      later();
      await a.sync.syncNow();
      expect(a.sync.otherCopies, 1);
      expect(a.merges, 0);
      expect(a.watched, [_film]);
    });

    test('a file that says the same is not written again, and one that '
        'has not changed is not fetched again', () async {
      a.watch(_film);
      await a.use();
      await b.use();
      requests();

      // Each sees its own file as it now lies there, once.
      later();
      await a.sync.syncNow();
      expect(requests(), ['folder', 'list', 'read', 'read']);
      await a.sync.syncNow();
      expect(requests(), ['folder', 'list']);
      expect(a.sync.otherCopies, 1, reason: 'b\'s file is still gone by');

      // Something new on b: a fetches b's file and no other, and writes
      // its own, which now knows of it too.
      later();
      b.watch(_other);
      await b.sync.syncNow();
      requests();
      await a.sync.syncNow();
      expect(requests(), ['folder', 'list', 'read', 'new bytes']);
      expect(a.watched, unorderedEquals([_film, _other]));
    });

    test('what is taken out on one PC goes on the other', () async {
      a
        ..watch(_film)
        ..list.add(a.tenet);
      await a.use();
      await b.use();
      expect(b.watched, [_film]);

      later();
      b
        ..history.forget(_film)
        ..list.remove(b.tenet);
      await b.sync.syncNow();
      await a.sync.syncNow();

      expect(a.watched, isEmpty);
      expect(a.list.ids(), isEmpty);
    });

    test(
      'a video played from an address of no source stays on its PC',
      () async {
        const pasted = 'http://192.168.1.50/private/film.mkv';
        a
          ..watch(_film)
          ..watch(pasted);

        await a.use();
        await b.use();

        expect(fileOf(a).history.map((watch) => watch.url), [_film]);
        expect(b.watched, [_film]);
      },
    );

    test('syncs by itself once started, and soon after a change', () async {
      await a.use();
      requests();
      a.watch(_film);

      a.sync.start(
        first: const Duration(milliseconds: 5),
        every: const Duration(hours: 1),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(fileOf(a).history.single.url, _film);

      later();
      a.watch(_other);
      a.sync.soon(after: const Duration(milliseconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(fileOf(a).history, hasLength(2));
    });
  });

  group('what else lies on Drive', () {
    test('a file that is no sync file, or not the one its name says, is '
        'counted and not taken', () async {
      a.watch(_film);
      await a.use();
      final good = server.files.values.single.bytes;
      server
        // Not packed at all.
        ..put(syncFileName('dhara-00000000000000aa'), utf8.encode('{}'))
        // A good file under another copy's name.
        ..put(syncFileName('dhara-00000000000000bb'), good)
        // Too long to be one: not fetched.
        ..put(
          syncFileName('dhara-00000000000000cc'),
          List.filled(maxSyncFileBytes + 1, 0),
        )
        ..put('notes.txt', [1, 2, 3]);
      requests();

      await b.use();

      expect(b.sync.otherCopies, 1);
      expect(b.sync.refused, 3);
      expect(b.watched, [_film]);
      expect(b.sync.driveProblem, isNull);
      // The one that is too long was not asked for.
      expect(requests().where((request) => request == 'read'), hasLength(3));
      // And nothing there was touched.
      expect(server.files, hasLength(6));
      expect(server.methods, isEmpty);
    });
  });

  group('when Drive cannot be synced with', () {
    test(
      'a sign-in that is over is said, and nothing is asked of Drive',
      () async {
        a.signIn = GoogleFailure.signInEnded;

        await a.use();

        expect(a.sync.driveProblem, GoogleFailure.signInEnded);
        expect(a.sync.problem, isNull);
        expect(a.sync.syncedAt, isNull);
        expect(server.asked, isEmpty);

        // Signed in again: the next sync goes through.
        a.signIn = null;
        await a.sync.syncNow();
        expect(a.sync.driveProblem, isNull);
        expect(a.sync.syncedAt, isNotNull);
      },
    );

    test('nobody to ask Google as is said too', () async {
      final c = _Pc(server, firstTitle: 80, signedIn: false);
      addTearDown(c.close);

      await c.use();

      expect(c.sync.drive, isNull);
      expect(c.sync.driveProblem, GoogleFailure.appRefused);
      expect(c.sync.syncedAt, isNull);
      expect(server.asked, isEmpty);

      c.sync.drive = c.drive;
      expect(c.sync.driveProblem, isNull);
      await c.sync.syncNow();
      expect(c.sync.syncedAt, isNotNull);
    });

    test('a Drive that does not answer is tried again', () async {
      a.watch(_film);
      server.intercept = (request) async {
        await request.drain<void>();
        request.response.statusCode = HttpStatus.serviceUnavailable;
        await request.response.close();
        return true;
      };

      await a.use();

      expect(a.sync.driveProblem, GoogleFailure.unreachable);
      expect(a.sync.syncedAt, isNull);
      expect(server.files, isEmpty);

      server.intercept = null;
      await a.sync.syncNow();
      expect(a.sync.driveProblem, isNull);
      expect(a.sync.syncedAt, isNotNull);
      expect(fileOf(a).history.single.url, _film);
    });

    test('a file that cannot be written is said; what the others wrote is '
        'taken in all the same', () async {
      a.watch(_film);
      await a.use();
      server.intercept = (request) async {
        if (request.method == 'GET') return false;
        await request.drain<void>();
        request.response
          ..statusCode = HttpStatus.forbidden
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(driveError(403, 'storageQuotaExceeded')));
        await request.response.close();
        return true;
      };

      await b.use();

      expect(b.sync.driveProblem, GoogleFailure.driveFull);
      expect(b.sync.syncedAt, isNull);
      expect(b.watched, [_film]);
      expect(b.merges, 1);
      expect(server.files, hasLength(1));
    });
  });

  group('with a folder and Drive at once', () {
    late Directory scratch;
    late Directory folder;

    setUp(() {
      scratch = Directory.systemTemp.createTempSync('dhara sync drive ');
      folder = Directory('${scratch.path}${Platform.pathSeparator}Dhara')
        ..createSync();
      addTearDown(() => scratch.deleteSync(recursive: true));
    });

    List<String> inFolder() => [
      for (final entry in folder.listSync())
        entry.path.split(Platform.pathSeparator).last,
    ]..sort();

    test('a copy writes its file to both, and what a PC of the one knows '
        'reaches a PC of the other through it', () async {
      // b has the folder only, c Drive only; a has both.
      final c = _Pc(server, firstTitle: 80);
      addTearDown(c.close);
      b.watch(_film);
      c.watch(_other);
      await b.sync.setFolder(folder.path);
      await c.use();

      await a.sync.setFolder(folder.path);
      await a.use();

      expect(a.watched, unorderedEquals([_film, _other]));
      expect(a.sync.otherCopies, 2);
      expect(inFolder(), unorderedEquals([a.fileName, b.fileName]));
      expect(
        server.files.values.map((file) => file.name),
        unorderedEquals([a.fileName, c.fileName]),
      );

      later();
      await b.sync.syncNow();
      await c.sync.syncNow();
      expect(b.watched, unorderedEquals([_film, _other]));
      expect(c.watched, unorderedEquals([_film, _other]));
      expect(server.asked.where((request) => request.$1 == 'DELETE'), isEmpty);
    });

    test('a copy that wrote to both is one copy', () async {
      a.watch(_film);
      await a.sync.setFolder(folder.path);
      await a.use();

      await b.sync.setFolder(folder.path);
      await b.use();

      expect(b.sync.otherCopies, 1);
      expect(b.sync.refused, 0);
      expect(b.watched, [_film]);
      expect(b.merges, 1);
    });

    test('one place that fails does not stop the other', () async {
      a.watch(_film);
      await a.sync.setFolder(folder.path);
      a.signIn = GoogleFailure.signInEnded;

      await a.use();

      expect(a.sync.driveProblem, GoogleFailure.signInEnded);
      expect(a.sync.problem, isNull);
      expect(a.sync.syncedAt, isNotNull);
      expect(inFolder(), [a.fileName]);

      // And the other way round: the folder is gone, Drive is there.
      a.signIn = null;
      await a.sync.setFolder('${scratch.path}${Platform.pathSeparator}Gone');
      expect(a.sync.problem, SyncProblem.folderMissing);
      expect(a.sync.driveProblem, isNull);
      expect(server.files.values.single.name, a.fileName);
    });

    test('switching one off leaves the other, and what was said of the '
        'last sync', () async {
      await a.sync.setFolder(folder.path);
      await a.use();
      requests();

      await a.sync.setDrive(false);

      expect(a.sync.driveOn, isFalse);
      expect(a.settings.values, isNot(contains(SyncController.driveKey)));
      expect(a.sync.syncedAt, isNotNull);
      later();
      a.watch(_film);
      await a.sync.syncNow();
      expect(requests(), isEmpty, reason: 'Drive is no longer asked');
      expect(server.files, hasLength(1), reason: 'the file there stays');

      await a.sync.setFolder(null);
      expect(a.sync.syncedAt, isNull);
      expect(inFolder(), [a.fileName]);
    });
  });

  group('switching Drive off', () {
    test('leaves this copy\'s file there, and syncs no more', () async {
      a.watch(_film);
      await a.use();
      requests();

      await a.sync.setDrive(false);

      expect(a.sync.driveOn, isFalse);
      expect(a.sync.syncedAt, isNull);
      expect(a.sync.driveProblem, isNull);
      later();
      a.watch(_other);
      await a.sync.syncNow();
      a.sync.soon(after: Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(requests(), isEmpty);
      expect(fileOf(a).history.single.url, _film);
    });
  });

  group('another Drive', () {
    test('is read anew: what lay on the old one is forgotten', () async {
      a.watch(_film);
      await a.use();
      await b.use();
      await b.sync.syncNow();
      expect(b.sync.otherCopies, 1);

      // b signs in to another account, where nothing lies yet.
      final elsewhere = await StandInDrive.start();
      addTearDown(elsewhere.close);
      b.sync.drive = b.driveAt(elsewhere);
      later();
      await b.sync.syncNow();

      expect(b.sync.otherCopies, 0);
      expect(b.sync.driveProblem, isNull);
      expect(elsewhere.files.values.single.name, b.fileName);
      // What b took in before stays in its library, and goes there too.
      expect(b.watched, [_film]);
      expect(
        readSyncFile(
          elsewhere.files.values.single.bytes,
          isOnSource: (url) => true,
        ).file!.history.single.url,
        _film,
      );
    });
  });
}
