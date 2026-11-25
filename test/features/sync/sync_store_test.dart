import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/features/history/history_store.dart';
import 'package:dhara/features/my_list/my_list_store.dart';
import 'package:dhara/features/sync/sync_file.dart';
import 'package:dhara/features/sync/sync_store.dart';
import 'package:flutter_test/flutter_test.dart';

const _servers = {'http://10.0.0.1:80', 'https://media.example:443'};
const _film = 'http://10.0.0.1/films/Vivarium%20(2019).mkv';
const _other = 'http://10.0.0.1/films/Tenet%20(2020).mkv';
const _episode = 'https://media.example/shows/The%20Bay/S01E02.mkv';

/// One PC: a library of its own, with the same three titles under ids of
/// its own, and a clock the test sets.
class _Pc {
  _Pc(this.device, {int firstTitle = 1}) : library = LibraryDb.inMemory() {
    // Vivarium (matched), Tenet (matched), The Bay (a show, not matched).
    for (final (offset, kind, name, year, tmdb, key) in [
      (0, 0, 'Vivarium', 2019, 458723, 'm|vivarium|2019'),
      (1, 0, 'Tenet', 2020, 577922, 'm|tenet|2020'),
      (2, 1, 'The Bay', null, null, 's|the bay'),
    ]) {
      final id = firstTitle + offset;
      library.db
        ..execute(
          'INSERT INTO titles (id, kind, name, year, tmdb_id, added_at) '
          'VALUES (?, ?, ?, ?, ?, 0)',
          [id, kind, name, year, tmdb],
        )
        ..execute(
          'INSERT INTO title_keys (key, title, name) VALUES (?, ?, ?)',
          [key, id, name],
        );
    }
    vivarium = firstTitle;
    tenet = firstTitle + 1;
    theBay = firstTitle + 2;
  }

  final String device;
  final LibraryDb library;
  late final int vivarium;
  late final int tenet;
  late final int theBay;

  /// The time on this PC, in milliseconds; a test moves it on.
  var now = 1764000000000;

  DateTime _clock() => DateTime.fromMillisecondsSinceEpoch(now);

  HistoryStore get history => HistoryStore(library, now: _clock);
  MyListStore get list => MyListStore(library, now: _clock);
  SyncStore get sync => SyncStore(library, now: _clock);

  void watch(String url, {int position = 600000, bool finished = false}) {
    history.record(
      url,
      positionMs: position,
      durationMs: 6000000,
      finished: finished,
    );
    // As the player does: a position to resume from, unless it ended.
    if (finished) {
      library.db.execute('DELETE FROM playback WHERE url = ?', [url]);
    } else {
      library.db.execute(
        'INSERT OR REPLACE INTO playback '
        '(url, position_ms, duration_ms, updated_at) VALUES (?, ?, ?, ?)',
        [url, position, 6000000, now],
      );
    }
  }

  /// What this PC writes into the sync folder, as another PC reads it.
  SyncFile file() {
    final read = readSyncFile(
      writeSyncFile(sync.export(device: device, servers: _servers)),
      isOnSource: (url) => _servers.contains(syncServerOf(url)),
    );
    expect(read.problem, isNull);
    expect(read.leftOut, 0);
    return read.file!;
  }

  SyncMerged take(List<_Pc> others) =>
      sync.merge([for (final other in others) other.file()]);

  List<String> get watched => [
    for (final entry in history.entries()) entry.url,
  ];

  int? positionOf(String url) => switch (library.db.select(
    'SELECT position_ms FROM playback WHERE url = ?',
    [url],
  )) {
    final rows when rows.isNotEmpty => rows.single['position_ms'] as int,
    _ => null,
  };

  void close() => library.close();
}

void main() {
  late _Pc a;
  late _Pc b;

  setUp(() {
    a = _Pc('dhara-aaaaaaaaaaaaaaaa');
    // The same titles under other numbers, as another library has them.
    b = _Pc('dhara-bbbbbbbbbbbbbbbb', firstTitle: 40);
  });
  tearDown(() {
    a.close();
    b.close();
  });

  /// Moves both clocks on, so that what happens next is later.
  void later([int minutes = 1]) {
    a.now += minutes * 60000;
    b.now = a.now;
  }

  group('what a copy writes out', () {
    test('is its history and its list, with when', () {
      a
        ..watch(_film, position: 754000)
        ..list.add(a.vivarium);
      later();
      a.watch(_episode, finished: true);

      final file = a.sync.export(device: a.device, servers: _servers);
      expect(file.device, a.device);
      expect(file.writtenAt, a.now);
      expect(file.historyClearedAt, 0);
      expect([for (final watch in file.history) watch.url], [_episode, _film]);
      expect(file.history[1].positionMs, 754000);
      expect(file.history[1].finished, isFalse);
      expect(file.history[0].finished, isTrue);
      final listed = file.myList.single;
      expect(listed.title.kind, 0);
      expect(listed.title.tmdbId, 458723);
      expect(listed.title.keys, ['m|vivarium|2019']);
      expect(listed.title.name, 'Vivarium');
      expect(listed.title.year, 2019);
      expect(listed.gone, isFalse);
    });

    test('leaves out what was played from an address of no source', () {
      a
        ..watch(_film)
        ..watch('http://somewhere.example/pasted.mkv')
        ..watch('http://10.0.0.1:8080/other-port.mkv');
      a.history.remove('http://somewhere.example/pasted.mkv');

      final file = a.sync.export(device: a.device, servers: _servers);
      expect([for (final watch in file.history) watch.url], [_film]);
    });

    test('says what was taken out, for half a year', () {
      a
        ..watch(_film)
        ..list.add(a.tenet);
      later();
      a.history.forget(_film);
      a.list.remove(a.tenet);

      var file = a.sync.export(device: a.device, servers: _servers);
      expect(file.history.single.url, _film);
      expect(file.history.single.gone, isTrue);
      expect(file.history.single.at, a.now);
      expect(file.myList.single.gone, isTrue);
      expect(file.myList.single.title.tmdbId, 577922);

      later(60 * 24 * 181);
      file = a.sync.export(device: a.device, servers: _servers);
      expect(file.history, isEmpty);
      expect(file.myList, isEmpty);
    });
  });

  group('the history', () {
    test('of one PC reaches the other, with where a video was left', () {
      a.watch(_film, position: 754000);
      later();
      a.watch(_episode, finished: true);

      final merged = b.take([a]);
      expect(merged.history, 2);
      expect(merged.changedAnything, isTrue);
      expect(b.watched, [_episode, _film]);
      expect(b.positionOf(_film), 754000);
      expect(b.positionOf(_episode), isNull, reason: 'watched to the end');
      final entries = b.history.entries();
      expect(entries[1].watchedAt, a.history.entries()[1].watchedAt);
      expect(entries[0].finished, isTrue);

      // Merging the same again changes nothing.
      expect(b.take([a]).changedAnything, isFalse);
      // And A learns nothing new from B.
      expect(a.take([b]).changedAnything, isFalse);
    });

    test('of two PCs ends the same on both, the later watching last', () {
      a.watch(_film, position: 100000);
      later();
      b.watch(_film, position: 900000);
      later();
      a.watch(_other, position: 50000);

      a.take([b]);
      b.take([a]);

      for (final pc in [a, b]) {
        expect(pc.watched, [_other, _film], reason: pc.device);
        expect(pc.positionOf(_film), 900000, reason: pc.device);
        expect(pc.positionOf(_other), 50000, reason: pc.device);
      }
    });

    test('an older watching elsewhere does not move a newer one here', () {
      b.watch(_film, position: 100000);
      later();
      a.watch(_film, position: 900000);

      expect(a.take([b]).history, 0);
      expect(a.positionOf(_film), 900000);
    });

    test('a video finished elsewhere is no longer resumed here', () {
      a.watch(_film, position: 100000);
      later();
      b.watch(_film, finished: true);

      a.take([b]);
      expect(a.positionOf(_film), isNull);
      expect(a.history.entries().single.finished, isTrue);
    });

    test('a video taken out on one PC goes on the other, and stays out', () {
      a.watch(_film);
      b.take([a]);
      expect(b.watched, [_film]);

      later();
      a.history.forget(_film);
      expect(b.take([a]).history, 1);
      expect(b.watched, isEmpty);
      expect(b.positionOf(_film), isNull);

      // B's own file no longer brings it back to A.
      expect(a.take([b]).changedAnything, isFalse);
      expect(a.watched, isEmpty);
    });

    test('a video watched again after it was taken out is back', () {
      a.watch(_film);
      b.take([a]);
      later();
      a.history.forget(_film);
      later();
      b.watch(_film, position: 300000);

      a.take([b]);
      b.take([a]);
      for (final pc in [a, b]) {
        expect(pc.watched, [_film], reason: pc.device);
        expect(pc.positionOf(_film), 300000, reason: pc.device);
      }
    });

    test('cleared on one PC is cleared on the other, but for what was '
        'watched since', () {
      a
        ..watch(_film)
        ..watch(_other);
      b.take([a]);
      later();
      a.history.forgetAll();
      later();
      b.watch(_episode);

      expect(b.take([a]).history, 2);
      expect(b.watched, [_episode]);
      expect(b.positionOf(_film), isNull);
      expect(b.history.clearedAt, a.history.clearedAt);

      a.take([b]);
      expect(a.watched, [_episode]);
    });

    test('a PC that was not there when it was cleared does not bring the '
        'old history back', () {
      a
        ..watch(_film)
        ..watch(_other);
      b.take([a]);
      later();
      a.history.forgetAll();

      // B has not merged yet and still writes the two videos out.
      expect(a.take([b]).changedAnything, isFalse);
      expect(a.watched, isEmpty);
    });

    test('a time far ahead of this PC\'s clock is not believed', () {
      b
        ..now += 3 * 24 * 60 * 60000
        ..watch(_film);
      expect(a.take([b]).history, 0);
      expect(a.watched, isEmpty);

      // Nor a clearing of the history that lies in the future.
      a.watch(_other);
      b.history.forgetAll();
      a.take([b]);
      expect(a.watched, [_other]);
    });
  });

  group('My List', () {
    test('of one PC reaches the other, by what the title is, not by its '
        'number', () {
      a.list
        ..add(a.vivarium)
        ..add(a.theBay);

      final merged = b.take([a]);
      expect(merged.myList, 2);
      expect(merged.waiting, 0);
      expect(b.list.ids().toSet(), {b.vivarium, b.theBay});
      expect(b.vivarium, isNot(a.vivarium));

      expect(b.take([a]).changedAnything, isFalse);
      expect(a.take([b]).changedAnything, isFalse);
    });

    test('a title taken off on one PC goes off on the other, and stays '
        'off', () {
      a.list.add(a.tenet);
      b.take([a]);
      later();
      b.list.remove(b.tenet);

      expect(a.take([b]).myList, 1);
      expect(a.list.contains(a.tenet), isFalse);
      // A's file does not put it back on B's list.
      expect(b.take([a]).changedAnything, isFalse);
      expect(b.list.contains(b.tenet), isFalse);
    });

    test('a title put on again after it was taken off is on both', () {
      a.list.add(a.tenet);
      b.take([a]);
      later();
      a.list.remove(a.tenet);
      // B hears of it, and then its user puts the title on again.
      b.take([a]);
      expect(b.list.contains(b.tenet), isFalse);
      later();
      b.list.add(b.tenet);

      a.take([b]);
      b.take([a]);
      expect(a.list.contains(a.tenet), isTrue);
      expect(b.list.contains(b.tenet), isTrue);
    });

    test('a title the other library does not have waits, and is found '
        'once it is there', () {
      a.library.db
        ..execute(
          'INSERT INTO titles (id, kind, name, year, tmdb_id, added_at) '
          "VALUES (9, 0, 'Arrival', 2016, 329865, 0)",
        )
        ..execute(
          'INSERT INTO title_keys (key, title, name) '
          "VALUES ('m|arrival|2016', 9, 'Arrival')",
        );
      a.list.add(9);

      var merged = b.take([a]);
      expect(merged.myList, 0);
      expect(merged.waiting, 1);

      // B's library gets the film, under a file name only.
      b.library.db
        ..execute(
          'INSERT INTO titles (id, kind, name, year, added_at) '
          "VALUES (77, 0, 'Arrival', 2016, 0)",
        )
        ..execute(
          'INSERT INTO title_keys (key, title, name) '
          "VALUES ('m|arrival|2016', 77, 'Arrival')",
        );
      merged = b.take([a]);
      expect(merged.myList, 1);
      expect(merged.waiting, 0);
      expect(b.list.contains(77), isTrue);
    });

    test('a file name does not lead to a title known to be another film', () {
      // On B the name "Tenet" belongs to another film.
      b.library.db.execute('UPDATE titles SET tmdb_id = 1 WHERE id = ?', [
        b.tenet,
      ]);
      a.list.add(a.tenet);

      final merged = b.take([a]);
      expect(merged.myList, 0);
      expect(merged.waiting, 1);
      expect(b.list.ids(), isEmpty);
    });

    test('a film is not taken for a show of the same name', () {
      a.library.db.execute(
        "INSERT INTO title_keys (key, title, name) VALUES ('x|same', ?, 'S')",
        [a.vivarium],
      );
      b.library.db.execute(
        "INSERT INTO title_keys (key, title, name) VALUES ('x|same', ?, 'S')",
        [b.theBay],
      );
      a.library.db.execute('UPDATE titles SET tmdb_id = NULL WHERE id = ?', [
        a.vivarium,
      ]);
      a.library.db.execute(
        "DELETE FROM title_keys WHERE key = 'm|vivarium|2019'",
      );
      a.list.add(a.vivarium);

      expect(b.take([a]).myList, 0);
      expect(b.list.ids(), isEmpty);
    });
  });

  test('three PCs, merged in any order, end the same', () {
    final c = _Pc('dhara-cccccccccccccccc', firstTitle: 500);
    addTearDown(c.close);
    void tick() {
      later();
      c.now = a.now;
    }

    a
      ..watch(_film, position: 100000)
      ..list.add(a.vivarium);
    tick();
    b
      ..watch(_film, position: 200000)
      ..watch(_other, finished: true)
      ..list.add(b.tenet);
    tick();
    c
      ..watch(_episode, position: 300000)
      ..list.add(c.vivarium);
    tick();
    a.history.forget(_other);
    c.list.remove(c.vivarium);
    tick();

    // Twice round, in two different orders.
    a.take([b, c]);
    b.take([c, a]);
    c.take([a, b]);
    c.take([b, a]);
    b.take([a, c]);
    a.take([c, b]);

    for (final pc in [a, b, c]) {
      expect(pc.watched, [_episode, _film], reason: pc.device);
      expect(pc.positionOf(_film), 200000, reason: pc.device);
      expect(pc.positionOf(_episode), 300000, reason: pc.device);
      expect(pc.list.ids(), [pc.tenet], reason: pc.device);
    }
  });
}
