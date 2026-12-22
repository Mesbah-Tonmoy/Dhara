import 'dart:async';
import 'dart:io';

import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/core/db/library_isolate.dart';
import 'package:dhara/core/settings/key_value_store.dart';
import 'package:dhara/features/history/history_store.dart';
import 'package:dhara/features/my_list/my_list_store.dart';
import 'package:dhara/features/sources/source_store.dart';
import 'package:dhara/features/sync/sync_controller.dart';
import 'package:dhara/features/sync/sync_file.dart';
import 'package:dhara/features/sync/sync_words.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/test_app.dart';

// `testSource('films')` lies at http://10.0.0.1/films/.
const _film = 'http://10.0.0.1/films/Vivarium%20(2019).mkv';
const _other = 'http://10.0.0.1/films/Tenet%20(2020).mkv';

/// One PC: its own library and settings, and the folder it shares with the
/// others through whatever keeps that folder the same.
class _Pc {
  _Pc(this.folder, {int firstTitle = 1}) : db = LibraryDb.inMemory() {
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
    vivarium = firstTitle;
    tenet = firstTitle + 1;
    sync = SyncController(
      library: LocalLibrary(db),
      settings: settings,
      sources: SourceStore(starter: [testSource('films')]),
      onMerged: () async => merges++,
      pickFolder: () async => picked,
      clock: () => DateTime.fromMillisecondsSinceEpoch(now),
    );
  }

  final Directory folder;
  final LibraryDb db;
  final settings = MemoryKeyValueStore();
  late final SyncController sync;
  late final int vivarium;
  late final int tenet;

  /// How often the app was told to read the library again.
  var merges = 0;

  /// What the folder picker gives.
  String? picked;
  var now = 1764000000000;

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

  Future<void> use() => sync.setFolder(folder.path);

  /// The name this copy writes its file under, once it has synced.
  String get device {
    final number =
        db.db
                .select("SELECT value FROM marks WHERE name = 'sync_device'")
                .single['value']
            as int;
    return 'dhara-${number.toRadixString(16).padLeft(16, '0')}';
  }

  void close() {
    sync.dispose();
    db.close();
  }
}

// Work for the library in its own isolate has to be top-level.

/// One film (by its TMDB id), watched and on My List.
void _watchAndList(LibraryDb db, (String, int) given) {
  final (url, tmdb) = given;
  _addTitle(db, tmdb);
  HistoryStore(
    db,
  ).record(url, positionMs: 600000, durationMs: 6000000, finished: false);
  MyListStore(db).add(1);
}

void _addTitle(LibraryDb db, int tmdb) {
  db.db
    ..execute(
      'INSERT INTO titles (id, kind, name, tmdb_id, added_at) '
      "VALUES (1, 0, 'Vivarium', ?, 0)",
      [tmdb],
    )
    ..execute(
      'INSERT INTO title_keys (key, title, name) '
      "VALUES ('m|vivarium|2019', 1, 'Vivarium')",
    );
}

(List<String>, int) _whatIsThere(LibraryDb db, Object? _) => (
  [for (final entry in HistoryStore(db).entries()) entry.url],
  MyListStore(db).ids().length,
);

void main() {
  late Directory scratch;
  late Directory folder;
  late _Pc a;
  late _Pc b;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('dhara sync ');
    folder = Directory('${scratch.path}${Platform.pathSeparator}Dhara')
      ..createSync();
    a = _Pc(folder);
    b = _Pc(folder, firstTitle: 40);
  });

  tearDown(() async {
    // A sync that a timer started is let finish before the folder goes:
    // however long it takes, and no new one begins.
    for (final pc in [a, b]) {
      pc.sync.dispose();
      if (pc.sync.isSyncing) await pc.sync.syncNow();
    }
    a.db.close();
    b.db.close();
    scratch.deleteSync(recursive: true);
  });

  List<String> files() => [
    for (final entry in folder.listSync())
      entry.path.split(Platform.pathSeparator).last,
  ]..sort();

  void later([int minutes = 1]) {
    a.now += minutes * 60000;
    b.now = a.now;
  }

  // A sync that a timer starts reads and writes real files, which takes as
  // long as the PC lets it: a test waits for what it brings, not for a time.

  /// Waits until [done] holds, looking again whenever [sync] says that
  /// something changed: a sync began, or one ended.
  Future<void> until(SyncController sync, bool Function() done) async {
    if (done()) return;
    final reached = Completer<void>();
    void look() {
      if (!reached.isCompleted && done()) reached.complete();
    }

    sync.addListener(look);
    try {
      await reached.future.timeout(const Duration(seconds: 20));
    } finally {
      sync.removeListener(look);
    }
  }

  /// Waits for the next sync of [sync], one a timer starts, to end.
  Future<void> nextSync(SyncController sync) {
    var began = false;
    return until(sync, () {
      began = began || sync.isSyncing;
      return began && !sync.isSyncing;
    });
  }

  group('without a folder', () {
    test('nothing is synced and nothing is written', () async {
      a.watch(_film);
      expect(a.sync.folder, isNull);
      await a.sync.syncNow();
      a.sync.start(
        first: const Duration(milliseconds: 1),
        every: const Duration(milliseconds: 5),
      );
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(files(), isEmpty);
      expect(a.sync.syncedAt, isNull);
      expect(a.sync.problem, isNull);
      expect(a.sync.isSyncing, isFalse);
    });

    test('picking none leaves it off', () async {
      expect(await a.sync.chooseFolder(), isFalse);
      expect(a.sync.folder, isNull);
    });
  });

  group('with a folder', () {
    test('a copy writes one file of its own, under a name it keeps', () async {
      a
        ..watch(_film)
        ..picked = folder.path;
      expect(await a.sync.chooseFolder(), isTrue);

      expect(a.sync.folder, folder.path);
      expect(a.sync.problem, isNull);
      expect(a.sync.syncedAt, DateTime.fromMillisecondsSinceEpoch(a.now));
      expect(a.sync.otherCopies, 0);
      final name = files().single;
      final device = syncDeviceOf(name);
      expect(device, matches(r'^dhara-[0-9a-f]{16}$'));

      final written = readSyncFile(
        File('${folder.path}${Platform.pathSeparator}$name').readAsBytesSync(),
        isOnSource: (url) => true,
      ).file!;
      expect(written.device, device);
      expect(written.history.single.url, _film);

      // The name belongs to the library, not to the settings: another
      // start, with other settings, writes the same file.
      final again = SyncController(
        library: LocalLibrary(a.db),
        settings: MemoryKeyValueStore(),
        sources: SourceStore(starter: [testSource('films')]),
      );
      addTearDown(again.dispose);
      await again.setFolder(folder.path);
      expect(files(), [name]);
    });

    test('what one PC knows reaches the other, and comes back no '
        'second time', () async {
      a
        ..watch(_film, position: 754000)
        ..list.add(a.tenet);
      await a.use();
      expect(a.merges, 0, reason: 'nothing came in');

      await b.use();
      expect(b.sync.otherCopies, 1);
      expect(b.merges, 1, reason: 'the app reads its library again');
      expect(b.watched, [_film]);
      expect(b.list.ids(), [b.tenet]);
      expect(files(), hasLength(2));

      // A hears of B, which says nothing new.
      await a.sync.syncNow();
      expect(a.sync.otherCopies, 1);
      expect(a.merges, 0);
      await b.sync.syncNow();
      expect(b.merges, 1);
    });

    test('a file that says the same is not written again', () async {
      a.watch(_film);
      await a.use();
      final file = File(
        '${folder.path}${Platform.pathSeparator}${files().single}',
      );
      final first = file.readAsBytesSync();

      later(10);
      await a.sync.syncNow();
      expect(file.readAsBytesSync(), first, reason: 'not even its date');

      later();
      a.watch(_other);
      await a.sync.syncNow();
      expect(file.readAsBytesSync(), isNot(first));
      expect(files(), hasLength(1), reason: 'no part of a file is left');
    });

    test('what is taken out on one PC goes on the other', () async {
      a
        ..watch(_film)
        ..watch(_other)
        ..list.add(a.vivarium);
      await a.use();
      await b.use();
      expect(b.watched.toSet(), {_film, _other});

      later();
      b.history.forget(_film);
      b.list.remove(b.vivarium);
      await b.sync.syncNow();
      await a.sync.syncNow();

      expect(a.watched, [_other]);
      expect(a.list.ids(), isEmpty);
      expect(a.merges, 1);
    });

    test('a video played from an address of no source stays on its '
        'PC', () async {
      a
        ..watch(_film)
        ..watch('http://somewhere.example/pasted.mkv');
      await a.use();
      await b.use();
      expect(b.watched, [_film]);
      final written = File(
        '${folder.path}${Platform.pathSeparator}'
        '${files().firstWhere((name) => name != files().last)}',
      );
      for (final name in files()) {
        final text = String.fromCharCodes(
          gzip.decode(
            File(
              '${folder.path}${Platform.pathSeparator}$name',
            ).readAsBytesSync(),
          ),
        );
        expect(text, isNot(contains('somewhere.example')), reason: name);
      }
      expect(written.existsSync(), isTrue);
    });

    test('syncs by itself once started', () async {
      a.watch(_film);
      await a.use();
      b.settings.values[SyncController.folderKey] = folder.path;
      b.sync.start(
        first: const Duration(milliseconds: 5),
        every: const Duration(milliseconds: 30),
      );
      await until(b.sync, () => b.watched.isNotEmpty);
      expect(b.watched, [_film]);

      later();
      a.watch(_other);
      // B looks into the folder every 30 ms, and may be reading A's file
      // just when A puts the new one in its place. A then says it could
      // not write and tries again: here at once, in the app when the next
      // sync is due.
      for (var tries = 0; tries < 20; tries++) {
        await a.sync.syncNow();
        if (a.sync.problem != SyncProblem.notWritten) break;
      }
      expect(a.sync.problem, isNull);
      await until(b.sync, () => b.watched.length > 1);
      expect(b.watched, [_other, _film]);
    });

    test('stopping leaves this copy\'s file, and syncs no more', () async {
      a.watch(_film);
      await a.use();
      await a.sync.setFolder(null);

      expect(a.sync.folder, isNull);
      expect(a.sync.syncedAt, isNull);
      expect(files(), hasLength(1));
      later();
      a.watch(_other);
      final before = File(
        '${folder.path}${Platform.pathSeparator}${files().single}',
      ).readAsBytesSync();
      await a.sync.syncNow();
      expect(
        File(
          '${folder.path}${Platform.pathSeparator}${files().single}',
        ).readAsBytesSync(),
        before,
      );
    });
  });

  group('soon after something changed here', () {
    test('it syncs once, however many changes came', () async {
      await a.use();
      await b.use();
      final file = File(
        '${folder.path}${Platform.pathSeparator}'
        '${syncFileName(a.device)}',
      );
      final before = file.readAsBytesSync();

      later();
      a.watch(_film);
      for (var change = 0; change < 5; change++) {
        a.sync.soon(after: const Duration(milliseconds: 30));
      }
      expect(file.readAsBytesSync(), before, reason: 'not at once');
      // The file is looked at once that sync is over, not while it may be
      // putting the new one in its place.
      await nextSync(a.sync);

      expect(file.readAsBytesSync(), isNot(before));
      await b.sync.syncNow();
      expect(b.watched, [_film]);
    });

    test(
      'but not without a folder, and not for what a merge changed',
      () async {
        a.sync.soon(after: const Duration(milliseconds: 5));
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(files(), isEmpty);

        // B takes in what A wrote; reading its library again asks for a
        // sync "soon", which is not one worth making.
        a.watch(_film);
        await a.use();
        var askedWhileApplying = 0;
        final c = _Pc(folder, firstTitle: 80);
        addTearDown(c.close);
        final picky = SyncController(
          library: LocalLibrary(c.db),
          settings: c.settings,
          sources: SourceStore(starter: [testSource('films')]),
          onMerged: () async => askedWhileApplying++,
        );
        addTearDown(picky.dispose);
        picky.addListener(() {});
        c.settings.values[SyncController.folderKey] = folder.path;
        await picky.syncNow();
        expect(askedWhileApplying, 1);
        final synced = picky.syncedAt;
        picky.soon(after: const Duration(milliseconds: 5));
        await nextSync(picky);
        // That one did sync (it was asked after the merge was over), and
        // found nothing to take in.
        expect(askedWhileApplying, 1);
        expect(picky.syncedAt, isNotNull);
        expect(synced, isNotNull);
      },
    );
  });

  group('with the library in its own isolate, on disk', () {
    test('what a PC knows crosses to the library and back', () async {
      Future<(LibraryIsolate, SyncController)> pc(String name) async {
        final path = '${scratch.path}${Platform.pathSeparator}$name.db';
        final library = await LibraryIsolate.spawn(path: path);
        final sync = SyncController(
          library: library,
          settings: MemoryKeyValueStore(),
          sources: SourceStore(starter: [testSource('films')]),
        );
        addTearDown(() async {
          sync.dispose();
          await library.close();
        });
        return (library, sync);
      }

      final (first, firstSync) = await pc('first');
      final (second, secondSync) = await pc('second');
      await first.run(_watchAndList, (_film, 458723));
      await second.run(_addTitle, 458723);

      await firstSync.setFolder(folder.path);
      await secondSync.setFolder(folder.path);
      expect(firstSync.problem, isNull);
      expect(secondSync.problem, isNull);
      expect(secondSync.otherCopies, 1);
      expect(files(), hasLength(2));

      final (watched, listed) = await second.run(_whatIsThere, null);
      expect(watched, [_film]);
      expect(listed, 1);
    });
  });

  group('what else lies in the folder', () {
    String inFolder(String name) =>
        '${folder.path}${Platform.pathSeparator}$name';

    test('is left alone, and nothing but a copy\'s file is read', () async {
      File(inFolder('desktop.ini')).writeAsStringSync('[.ShellClassInfo]');
      File(inFolder('notes.txt')).writeAsStringSync('mine');
      File(
        inFolder('dhara-sync-dhara-0000000000000001.json.gz.tmp'),
      ).writeAsStringSync('half');
      Directory(
        inFolder('dhara-sync-dhara-0000000000000002.json.gz'),
      ).createSync();
      Directory(inFolder('Photos')).createSync();

      a.watch(_film);
      await a.use();
      expect(a.sync.problem, isNull);
      expect(a.sync.refused, 0);
      expect(a.sync.otherCopies, 0);
      expect(File(inFolder('notes.txt')).readAsStringSync(), 'mine');
      expect(files(), hasLength(6));
    });

    test('of a folder full of copies\' files, so many are read and the '
        'rest counted', () async {
      for (var n = 0; n < maxSyncCopies + 3; n++) {
        final device =
            'dhara-${(0x1000 + n).toRadixString(16).padLeft(16, '0')}';
        File(inFolder(syncFileName(device))).writeAsBytesSync(
          writeSyncFile(SyncFile(device: device, writtenAt: 1764000000000)),
        );
      }

      await a.use();

      expect(a.sync.problem, isNull);
      expect(a.sync.otherCopies, maxSyncCopies);
      expect(a.sync.refused, 3);
    });

    test('a link under the name its file is written under first is taken '
        'away, not written through', () async {
      await a.use();
      final own = folder.listSync().whereType<File>().single.path;
      final target = File(inFolder('notes.txt'))..writeAsStringSync('mine');
      try {
        Link('$own.tmp').createSync(target.path);
      } on FileSystemException {
        // This PC lets this user make no links: nothing to try.
        return;
      }

      a.watch(_film);
      await a.sync.syncNow();

      expect(a.sync.problem, isNull);
      expect(target.readAsStringSync(), 'mine');
      expect(FileSystemEntity.isLinkSync('$own.tmp'), isFalse);
      expect(
        readSyncFile(
          File(own).readAsBytesSync(),
          isOnSource: (url) => true,
        ).file,
        isNotNull,
      );
    });

    test(
      'a file that only looks like a copy\'s is counted, not taken',
      () async {
        // Not a sync file at all.
        File(
          inFolder('dhara-sync-dhara-0000000000000001.json.gz'),
        ).writeAsStringSync('not gzip');
        // One that says it is another copy than its name does.
        File(
          inFolder('dhara-sync-dhara-0000000000000002.json.gz'),
        ).writeAsBytesSync(
          writeSyncFile(
            const SyncFile(
              device: 'dhara-00000000000000ff',
              writtenAt: 1764000000000,
              history: [SyncedWatch(url: _other, at: 1764000000000)],
            ),
          ),
        );
        // A real one, of a third PC.
        File(
          inFolder('dhara-sync-dhara-0000000000000003.json.gz'),
        ).writeAsBytesSync(
          writeSyncFile(
            const SyncFile(
              device: 'dhara-0000000000000003',
              writtenAt: 1764000000000,
              history: [SyncedWatch(url: _film, at: 1763999990000)],
            ),
          ),
        );

        await a.use();
        expect(a.sync.problem, isNull);
        expect(a.sync.refused, 2);
        expect(a.sync.otherCopies, 1);
        expect(a.watched, [_film]);
      },
    );
  });

  group('a folder that is not there', () {
    test('is said, and tried again', () async {
      final missing = Directory(
        '${scratch.path}${Platform.pathSeparator}Not here',
      );
      a.watch(_film);
      await a.sync.setFolder(missing.path);
      expect(a.sync.problem, SyncProblem.folderMissing);
      expect(a.sync.syncedAt, isNull);
      // The app does not make the folder: that is the cloud program's.
      expect(missing.existsSync(), isFalse);

      missing.createSync();
      await a.sync.syncNow();
      expect(a.sync.problem, isNull);
      expect(missing.listSync(), hasLength(1));
    });
  });

  group('what Settings says', () {
    final now = DateTime(2026, 11, 26, 12);
    String words({
      String? folder = r'G:\My Drive\Dhara',
      bool syncing = false,
      SyncProblem? problem,
      Duration? ago = const Duration(minutes: 3),
      int otherCopies = 1,
      int waiting = 0,
      int refused = 0,
    }) => syncStatus(
      folder: folder,
      syncing: syncing,
      problem: problem,
      syncedAt: ago == null ? null : now.subtract(ago),
      now: now,
      otherCopies: otherCopies,
      waiting: waiting,
      refused: refused,
    );

    test('off: what it would do, and what it means', () {
      final said = words(folder: null);
      expect(said, startsWith('Off.'));
      expect(said, contains('OneDrive, Google Drive'));
      expect(said, contains('What you watched then lies in that folder.'));
    });

    test('on: where, when, and with how many', () {
      expect(
        words(),
        r'G:\My Drive\Dhara. Synced 3 minutes ago, with one other copy of '
        'Dhara.',
      );
      expect(words(otherCopies: 0), contains('no other copy of Dhara'));
      expect(words(otherCopies: 3), contains('with 3 other copies'));
      expect(words(ago: null), endsWith('Not synced yet.'));
      expect(words(syncing: true), startsWith('Syncing with'));
      expect(words(waiting: 1), contains('One title of another copy'));
      expect(words(waiting: 4), contains('4 titles of another copy'));
      expect(words(refused: 2), contains('2 files there could not be read'));
    });

    test('every problem has its own words, and none sounds like a loss', () {
      final said = {
        for (final problem in SyncProblem.values) words(problem: problem),
      };
      expect(said, hasLength(SyncProblem.values.length));
      expect(said, everyElement(contains('tries again in a few minutes')));
    });
  });
}
