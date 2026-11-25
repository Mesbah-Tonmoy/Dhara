import 'dart:convert';
import 'dart:io';

import 'package:dhara/features/sync/sync_file.dart';
import 'package:flutter_test/flutter_test.dart';

const _device = 'dhara-0123456789abcdef';
const _now = 1764000000000; // late November 2026

bool _anywhere(Uri url) => true;

/// A sync file out of [json], packed as the app packs one.
List<int> _packed(Object? json) => gzip.encode(utf8.encode(jsonEncode(json)));

/// The JSON of a file with nothing in it, to put rows into.
Map<String, Object?> _empty() => {
  'dhara_sync': 1,
  'device': _device,
  'written_at': _now,
  'history_cleared_at': 0,
  'positions': <Object?>[],
  'history': <Object?>[],
  'my_list': <Object?>[],
};

SyncFile _read(Object? json, {bool Function(Uri url) isOnSource = _anywhere}) {
  final read = readSyncFile(_packed(json), isOnSource: isOnSource);
  expect(read.problem, isNull);
  return read.file!;
}

void main() {
  group('the name of a copy\'s file', () {
    test('says which copy wrote it', () {
      expect(
        syncFileName(_device),
        'dhara-sync-dhara-0123456789abcdef.json.gz',
      );
      expect(syncDeviceOf(syncFileName(_device)), _device);
    });

    test('is nothing else', () {
      for (final name in const [
        'dhara-sync-.json.gz',
        'dhara-sync-short.json.gz',
        'dhara-sync-dhara-0123456789abcdef.json',
        'dhara-sync-dhara-0123456789abcdef.json.gz.part',
        'dhara-sync-dhara-0123456789abcdef (1).json.gz',
        'dhara-sync-DHARA-0123456789ABCDEF.json.gz',
        r'dhara-sync-..\..\dhara-012345.json.gz',
        'dhara-sync-dhara/0123456789.json.gz',
        'library.snapshot.gz',
        'desktop.ini',
      ]) {
        expect(syncDeviceOf(name), isNull, reason: name);
      }
      expect(isSyncDevice(_device), isTrue);
      expect(isSyncDevice('dhara 0123456789'), isFalse);
      expect(isSyncDevice('a' * 65), isFalse);
    });
  });

  group('what is written is read back as it was', () {
    test('with everything a copy knows', () {
      const file = SyncFile(
        device: _device,
        writtenAt: _now,
        historyClearedAt: _now - 5000,
        positions: [
          SyncedPosition(
            url: 'http://10.0.0.1/films/Vivarium%20(2019).mkv',
            at: _now - 100,
            positionMs: 754000,
            durationMs: 5820000,
          ),
          SyncedPosition(
            url: 'http://10.0.0.1/films/b.mkv',
            at: _now - 90,
            gone: true,
          ),
        ],
        history: [
          SyncedWatch(
            url: 'http://10.0.0.1/films/Vivarium%20(2019).mkv',
            at: _now - 100,
            positionMs: 754000,
            durationMs: 5820000,
          ),
          SyncedWatch(
            url: 'https://media.example/shows/The%20Bay/S01E02.mkv',
            at: _now - 50,
            positionMs: 2700000,
            durationMs: 2700000,
            finished: true,
          ),
          SyncedWatch(
            url: 'http://10.0.0.1/films/c.mkv',
            at: _now - 10,
            gone: true,
          ),
        ],
        myList: [
          SyncedListing(
            title: SyncedTitle(
              kind: 0,
              tmdbId: 458723,
              keys: ['m|vivarium|2019'],
              name: 'Vivarium',
              year: 2019,
            ),
            at: _now - 3000,
          ),
          SyncedListing(
            title: SyncedTitle(
              kind: 1,
              keys: ['s|the bay', 's|bay'],
              name: 'The Bay',
            ),
            at: _now - 2000,
            gone: true,
          ),
        ],
      );

      final bytes = writeSyncFile(file);
      // Packed with gzip.
      expect(bytes.sublist(0, 2), [0x1f, 0x8b]);
      final read = readSyncFile(bytes, isOnSource: _anywhere);
      expect(read.problem, isNull);
      expect(read.leftOut, 0);
      final back = read.file!;

      expect(back.device, _device);
      expect(back.writtenAt, _now);
      expect(back.historyClearedAt, _now - 5000);

      expect(back.positions, hasLength(2));
      expect(back.positions[0].url, file.positions[0].url);
      expect(back.positions[0].at, _now - 100);
      expect(back.positions[0].gone, isFalse);
      expect(back.positions[0].positionMs, 754000);
      expect(back.positions[0].durationMs, 5820000);
      expect(back.positions[1].gone, isTrue);

      expect(back.history, hasLength(3));
      expect(back.history[1].url, file.history[1].url);
      expect(back.history[1].finished, isTrue);
      expect(back.history[1].positionMs, 2700000);
      expect(back.history[0].finished, isFalse);
      expect(back.history[2].gone, isTrue);

      expect(back.myList, hasLength(2));
      final film = back.myList[0];
      expect(film.title.kind, 0);
      expect(film.title.tmdbId, 458723);
      expect(film.title.keys, ['m|vivarium|2019']);
      expect(film.title.name, 'Vivarium');
      expect(film.title.year, 2019);
      expect(film.at, _now - 3000);
      expect(film.gone, isFalse);
      final show = back.myList[1];
      expect(show.title.kind, 1);
      expect(show.title.tmdbId, isNull);
      expect(show.title.keys, ['s|the bay', 's|bay']);
      expect(show.title.year, isNull);
      expect(show.gone, isTrue);
    });

    test('with nothing in it', () {
      final read = readSyncFile(
        writeSyncFile(const SyncFile(device: _device, writtenAt: _now)),
        isOnSource: _anywhere,
      );
      expect(read.file!.positions, isEmpty);
      expect(read.file!.history, isEmpty);
      expect(read.file!.myList, isEmpty);
      expect(read.file!.historyClearedAt, 0);
    });

    test('a full history is a small file', () {
      final file = SyncFile(
        device: _device,
        writtenAt: _now,
        history: [
          for (var n = 0; n < 5000; n++)
            SyncedWatch(
              url:
                  'http://172.16.50.7/DHAKA-FLIX-7/English%20Movies/(2019)/'
                  'Some%20Film%20$n%20(2019)%201080p%20BluRay/Some.Film.$n.mkv',
              at: _now - n * 60000,
              positionMs: 1000 * n,
              durationMs: 6000000,
            ),
        ],
      );
      final bytes = writeSyncFile(file);
      expect(bytes.length, lessThan(200 * 1024));
      expect(
        readSyncFile(bytes, isOnSource: _anywhere).file!.history,
        hasLength(5000),
      );
    });
  });

  group('what is no sync file is refused whole', () {
    void notOne(List<int> bytes, String why) {
      final read = readSyncFile(bytes, isOnSource: _anywhere);
      expect(read.file, isNull, reason: why);
      expect(read.problem, SyncFileProblem.notASyncFile, reason: why);
    }

    test('other files', () {
      notOne(const [], 'nothing');
      notOne(utf8.encode(jsonEncode(_empty())), 'not packed');
      notOne(utf8.encode('[.ShellClassInfo]'), 'a file of the cloud program');
      notOne(_packed('dhara_sync'), 'a text');
      notOne(_packed([1, 2, 3]), 'a list');
      notOne(gzip.encode(const [0xff, 0xfe, 0x00]), 'no UTF-8');
      notOne(gzip.encode(utf8.encode('{"dhara_sync": 1,')), 'cut-off JSON');
      // A file the cloud program has only half brought over.
      final whole = _packed(_empty());
      notOne(whole.sublist(0, whole.length ~/ 2), 'half a file');
    });

    test('files whose head is not what it must be', () {
      Map<String, Object?> without(String field) => _empty()..remove(field);
      Map<String, Object?> with_(String field, Object? value) =>
          _empty()..[field] = value;

      for (final field in _empty().keys) {
        notOne(_packed(without(field)), 'no $field');
      }
      notOne(_packed(with_('dhara_sync', '1')), 'the kind as a text');
      notOne(_packed(with_('dhara_sync', 0)), 'kind 0');
      notOne(_packed(with_('device', 'Some PC')), 'a device with a space');
      notOne(_packed(with_('device', r'..\..\x')), 'a device that is a path');
      notOne(_packed(with_('device', 7)), 'a device that is a number');
      notOne(_packed(with_('written_at', 0)), 'written at no time');
      notOne(_packed(with_('written_at', '$_now')), 'a time as a text');
      notOne(_packed(with_('history_cleared_at', -1)), 'cleared before time');
      notOne(_packed(with_('positions', const {'a': 1})), 'positions as a map');
      notOne(_packed(with_('history', 'none')), 'history as a text');
      notOne(_packed(with_('my_list', null)), 'no list');
    });

    test('a file of a newer kind says so', () {
      final read = readSyncFile(
        _packed(_empty()..['dhara_sync'] = 2),
        isOnSource: _anywhere,
      );
      expect(read.file, isNull);
      expect(read.problem, SyncFileProblem.newerKind);
    });

    test('a file may say more than this version knows', () {
      final file = _read(
        _empty()
          ..['settings'] = {'seek': 10}
          ..['history'] = [
            ['http://10.0.0.1/a.mkv', _now, 0, 1, 2, 0, 'more'],
          ],
      );
      expect(file.history.single.url, 'http://10.0.0.1/a.mkv');
    });
  });

  group('what is too large is not read', () {
    test('a file larger than a sync file may be', () {
      final read = readSyncFile(
        List.filled(maxSyncFileBytes + 1, 0),
        isOnSource: _anywhere,
      );
      expect(read.problem, SyncFileProblem.tooLarge);
    });

    test('a small file that unpacks to a very large one', () {
      // 120 MB of spaces pack to about 120 KB.
      final bomb = gzip.encode(List.filled(120 * 1024 * 1024, 0x20));
      expect(bomb.length, lessThan(512 * 1024));
      final read = readSyncFile(bomb, isOnSource: _anywhere);
      expect(read.file, isNull);
      expect(read.problem, SyncFileProblem.tooLarge);
    });

    test('more rows than any copy keeps', () {
      final read = readSyncFile(
        _packed(
          _empty()
            ..['positions'] = [
              for (var n = 0; n <= maxSyncRows; n++) [n],
            ],
        ),
        isOnSource: _anywhere,
      );
      expect(read.problem, SyncFileProblem.tooLarge);
    });
  });

  group('a row that is not what it may be is left out, and counted', () {
    test('a video that lies on no server of the source list', () {
      final read = readSyncFile(
        _packed(
          _empty()
            ..['history'] = [
              ['http://10.0.0.1/films/a.mkv', _now, 0, 1, 2, 0],
              ['http://evil.example/a.mkv', _now, 0, 1, 2, 0],
              ['http://10.0.0.1.evil.example/a.mkv', _now, 0, 1, 2, 0],
            ]
            ..['positions'] = [
              ['http://evil.example/a.mkv', _now, 0, 1, 2],
              ['http://10.0.0.1/films/a.mkv', _now, 0, 1, 2],
            ],
        ),
        isOnSource: (url) => url.host == '10.0.0.1',
      );
      expect(read.problem, isNull);
      expect(read.file!.history.single.url, 'http://10.0.0.1/films/a.mkv');
      expect(read.file!.positions.single.url, 'http://10.0.0.1/films/a.mkv');
      expect(read.leftOut, 3);
    });

    test('an address that is no http(s) address of a server', () {
      final asked = <Uri>[];
      final rows = [
        for (final url in [
          'file:///C:/Windows/System32/calc.exe',
          r'C:\Users\Public\film.mkv',
          r'\\server\share\film.mkv',
          'ftp://10.0.0.1/film.mkv',
          'smb://10.0.0.1/film.mkv',
          'javascript:alert(1)',
          'edl://a.mkv',
          '//10.0.0.1/film.mkv',
          '/film.mkv',
          'film.mkv',
          'http:///film.mkv',
          'http://user:pass@10.0.0.1/film.mkv',
          'http://10.0.0.1/${'a' * 5000}',
          '',
          7,
          null,
          ['http://10.0.0.1/film.mkv'],
        ])
          [url, _now, 0, 1, 2, 0],
      ];
      final read = readSyncFile(
        _packed(_empty()..['history'] = rows),
        isOnSource: (url) {
          asked.add(url);
          return true;
        },
      );
      expect(read.file!.history, isEmpty);
      expect(read.leftOut, rows.length);
      expect(asked, isEmpty, reason: 'none of them is an address to ask about');
    });

    test('numbers out of their range, and rows of another shape', () {
      const url = 'http://10.0.0.1/a.mkv';
      final history = [
        [url, 0, 0, 1, 2, 0], // watched at no time
        [url, -5, 0, 1, 2, 0],
        [url, 99999999999999999, 0, 1, 2, 0],
        [url, '$_now', 0, 1, 2, 0],
        [url, _now + 0.5, 0, 1, 2, 0],
        [url, _now, 2, 1, 2, 0], // gone is 0 or 1
        [url, _now, true, 1, 2, 0],
        [url, _now, 0, -1, 2, 0],
        [url, _now, 0, 1, 99999999999, 0], // longer than a month
        [url, _now, 0, 1, 2, 5],
        [url, _now, 0, 1, 2], // too short
        {'url': url},
        'a row',
        null,
      ];
      final read = readSyncFile(
        _packed(_empty()..['history'] = history),
        isOnSource: _anywhere,
      );
      expect(read.file!.history, isEmpty);
      expect(read.leftOut, history.length);
    });

    test('a title nothing can find, or that is no title', () {
      Map<String, Object?> listing({
        Object? kind = 0,
        Object? tmdb = 5,
        Object? keys = const ['m|a|2019'],
        Object? name = 'A',
        Object? year = 2019,
        Object? at = _now,
        Object? gone = 0,
      }) => {
        'kind': kind,
        'tmdb': tmdb,
        'keys': keys,
        'name': name,
        'year': year,
        'at': at,
        'gone': gone,
      };
      final bad = [
        listing(kind: 2),
        listing(kind: 'film'),
        listing(tmdb: 0),
        listing(tmdb: '5'),
        listing(tmdb: null, keys: const <String>[]), // nothing to find it by
        listing(keys: 'm|a|2019'),
        listing(keys: const ['']),
        listing(keys: [7]),
        listing(keys: ['k' * 500]),
        listing(keys: List.filled(40, 'm|a|2019')),
        listing(name: 7),
        listing(year: 1500),
        listing(year: '2019'),
        listing(at: 0),
        listing(gone: 'no'),
        ['m|a|2019', _now],
        'a title',
      ];
      final good = [
        listing(),
        listing(tmdb: null),
        listing(keys: const <String>[]),
        listing(year: null),
        listing(name: 'N' * 1000),
      ];
      final read = readSyncFile(
        _packed(_empty()..['my_list'] = [...bad, ...good]),
        isOnSource: _anywhere,
      );
      expect(read.leftOut, bad.length);
      expect(read.file!.myList, hasLength(good.length));
      // A name is for showing only, and is cut to a sensible length.
      expect(read.file!.myList.last.title.name, hasLength(400));
    });
  });
}
