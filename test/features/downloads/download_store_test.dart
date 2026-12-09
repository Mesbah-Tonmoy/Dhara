import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/features/downloads/download_names.dart';
import 'package:dhara/features/downloads/download_store.dart';
import 'package:flutter_test/flutter_test.dart';

const _root = r'C:\Users\me\Downloads\Dhara';

DownloadRequest _film({
  String url = 'http://a.test/films/Vivarium.2019.1080p.mkv',
  String serverName = 'Vivarium.2019.1080p.mkv',
  String title = 'Vivarium',
  int? year = 2019,
  List<DownloadSubtitleRequest> subtitles = const [],
}) => DownloadRequest(
  url: url,
  serverName: serverName,
  title: title,
  year: year,
  label: title,
  height: 1080,
  size: 4000,
  subtitles: subtitles,
);

void main() {
  late LibraryDb library;
  late DownloadStore store;
  late DateTime clock;

  setUp(() {
    library = LibraryDb.inMemory();
    clock = DateTime(2026, 12, 10, 21);
    store = DownloadStore(
      library,
      now: () => clock = clock.add(const Duration(minutes: 1)),
    );
  });

  tearDown(() => library.close());

  group('adding', () {
    test('puts a video in the queue under a safe name in its title\'s '
        'folder', () {
      final download = store.add(
        const DownloadRequest(
          url: 'http://a.test/tv/The.Bay/S01/The.Bay.S01E02.720p.MKV',
          serverName: 'The.Bay.S01E02.720p.MKV',
          title: 'The Bay',
          label: 'The Bay · S1 · E2',
          season: 1,
          episode: 2,
          height: 720,
          size: 123456789,
        ),
        root: _root,
      )!;

      expect(download.state, DownloadState.queued);
      expect(download.folder, 'The Bay');
      expect(download.name, 'The.Bay.S01E02.720p.mkv');
      expect(download.root, _root);
      expect(download.label, 'The Bay · S1 · E2');
      expect((download.season, download.episode), (1, 2));
      expect(download.height, 720);
      expect(download.size, 123456789);
      expect(download.received, 0);
      expect(download.validator, isNull);
      expect(download.fraction, 0);
      expect(download.addedAt, DateTime(2026, 12, 10, 21, 1));
      expect(download.doneAt, isNull);
      expect(
        download.path(separator: r'\'),
        r'C:\Users\me\Downloads\Dhara\The Bay\The.Bay.S01E02.720p.mkv',
      );
      expect(
        download.partPath(separator: r'\'),
        r'C:\Users\me\Downloads\Dhara\The Bay\The.Bay.S01E02.720p.mkv.part',
      );
      expect(store.byUrl(download.url)!.id, download.id);
      expect(store.byId(download.id)!.url, download.url);
    });

    test('names nothing by what a server sent as it is', () {
      final download = store.add(
        _film(
          serverName: r'..\..\Windows\<evil>:"film"?.mkv',
          title: r'..\..\CON',
          year: null,
        ),
        root: _root,
      )!;

      expect(download.folder, '_CON');
      expect(download.name, 'evil film.mkv');
      expect(
        download.path(separator: r'\'),
        r'C:\Users\me\Downloads\Dhara\_CON\evil film.mkv',
      );
      expect(liesInside(_root, download.path(separator: r'\')), isTrue);
    });

    test('takes no file that is not a video by its name', () {
      for (final name in const [
        'film.mkv.exe',
        'film.srt',
        'film',
        'setup.msi',
        '',
      ]) {
        expect(
          store.add(
            _film(url: 'http://a.test/$name', serverName: name),
            root: _root,
          ),
          isNull,
          reason: name,
        );
      }
      expect(store.all(), isEmpty);
    });

    test('a video that was asked for before stays as it stands', () {
      final first = store.add(_film(), root: _root)!;
      store
        ..progress(first.id, 1500, size: 4000, validator: '"v1"')
        ..pause(first.id);

      final again = store.add(_film(title: 'Another name'), root: r'D:\Films')!;

      expect(again.id, first.id);
      expect(again.state, DownloadState.paused);
      expect(again.received, 1500);
      expect(again.root, _root);
      expect(again.folder, 'Vivarium (2019)');
      expect(store.all(), hasLength(1));
    });

    test('a second file of a name in a folder gets a number, whatever its '
        'case', () {
      final names = [
        for (final (index, serverName) in const [
          'Film.mkv',
          'film.MKV',
          'FILM.mkv',
          'Film.mp4',
        ].indexed)
          store
              .add(
                _film(
                  url: 'http://a.test/$index/$serverName',
                  serverName: serverName,
                ),
                root: _root,
              )!
              .name,
      ];
      expect(names, ['Film.mkv', 'film (2).mkv', 'FILM (3).mkv', 'Film.mp4']);

      // Another folder, or another downloads folder: the name is free.
      expect(
        store
            .add(
              _film(
                url: 'http://a.test/x/Film.mkv',
                serverName: 'Film.mkv',
                title: 'Other',
              ),
              root: _root,
            )!
            .name,
        'Film.mkv',
      );
      expect(
        store
            .add(
              _film(url: 'http://a.test/y/Film.mkv', serverName: 'Film.mkv'),
              root: r'D:\Films',
            )!
            .name,
        'Film.mkv',
      );
      // The same folder, written another way.
      expect(
        store
            .add(
              _film(url: 'http://a.test/z/Film.mkv', serverName: 'Film.mkv'),
              root: _root.toUpperCase(),
            )!
            .name,
        'Film (4).mkv',
      );
    });

    test('gives its subtitle files names beside it', () {
      final download = store.add(
        _film(
          serverName: 'Vivarium.2019.mkv',
          subtitles: const [
            DownloadSubtitleRequest(
              url: 'http://a.test/films/Vivarium.2019.srt',
              serverName: 'Vivarium.2019.srt',
            ),
            DownloadSubtitleRequest(
              url: 'http://a.test/films/vivarium.2019.en.SRT',
              serverName: 'vivarium.2019.en.SRT',
            ),
            DownloadSubtitleRequest(
              url: 'http://a.test/films/Subs/English.ass',
              serverName: 'Subs/English.ass',
            ),
            // The same name once more, from another folder.
            DownloadSubtitleRequest(
              url: 'http://a.test/films/Subs2/english.ass',
              serverName: 'english.ass',
            ),
            // Twice the same file.
            DownloadSubtitleRequest(
              url: 'http://a.test/films/Vivarium.2019.srt',
              serverName: 'Vivarium.2019.srt',
            ),
            // Not a subtitle file by its name.
            DownloadSubtitleRequest(
              url: 'http://a.test/films/Vivarium.2019.exe',
              serverName: 'Vivarium.2019.exe',
            ),
          ],
        ),
        root: _root,
      )!;

      expect(
        [for (final subtitle in download.subtitles) subtitle.name],
        [
          'Vivarium.2019.srt',
          'Vivarium.2019.en.srt',
          'Vivarium.2019.English.ass',
          'Vivarium.2019.english (2).ass',
        ],
      );
      expect(download.subtitles.map((subtitle) => subtitle.state).toSet(), {
        DownloadSubtitleState.toFetch,
      });
      expect(
        download.subtitlePath(download.subtitles[1], separator: r'\'),
        r'C:\Users\me\Downloads\Dhara\Vivarium (2019)\Vivarium.2019.en.srt',
      );

      // A second video of that name in the folder: its subtitle files do
      // not land on the first one's.
      final second = store.add(
        _film(
          url: 'http://b.test/Vivarium.2019.mkv',
          serverName: 'Vivarium.2019.mkv',
          subtitles: const [
            DownloadSubtitleRequest(
              url: 'http://b.test/Vivarium.2019.srt',
              serverName: 'Vivarium.2019.srt',
            ),
          ],
        ),
        root: _root,
      )!;
      expect(second.name, 'Vivarium.2019 (2).mkv');
      expect(second.subtitles.single.name, 'Vivarium.2019 (2).srt');
    });
  });

  test('takes along the subtitle files the index found beside a video', () {
    final db = library.db;
    db
      ..execute("INSERT INTO sources (id, source_id) VALUES (1, 'a')")
      ..execute(
        'INSERT INTO folders (id, source, url, path, depth) '
        "VALUES (1, 1, 'http://a.test/films/', 'All', 0)",
      );
    for (final (id, name) in ['Vivarium.2019.mkv', 'Other.mkv'].indexed) {
      db.execute(
        'INSERT INTO files (id, folder, name, url, added_at) '
        'VALUES (?, 1, ?, ?, 0)',
        [id + 1, name, 'http://a.test/films/$name'],
      );
    }
    void subtitle(int file, String name) => db.execute(
      'INSERT INTO subtitles (file, name, url) VALUES (?, ?, ?)',
      [file, name, 'http://a.test/films/$name'],
    );
    subtitle(1, 'Vivarium.2019.en.srt');
    subtitle(1, 'Vivarium.2019.bn.srt');
    // Not a subtitle file by its name: left on its server.
    subtitle(1, 'Vivarium.2019.nfo');
    subtitle(2, 'Other.srt');

    final download = store.add(
      _film(
        url: 'http://a.test/films/Vivarium.2019.mkv',
        serverName: 'Vivarium.2019.mkv',
        // Named by the caller too: once is enough.
        subtitles: const [
          DownloadSubtitleRequest(
            url: 'http://a.test/films/Vivarium.2019.en.srt',
            serverName: 'Vivarium.2019.en.srt',
          ),
        ],
      ),
      root: _root,
      file: 1,
    )!;
    expect(
      [for (final subtitle in download.subtitles) subtitle.name],
      ['Vivarium.2019.en.srt', 'Vivarium.2019.bn.srt'],
    );

    // Without the file's id only what the caller named comes along.
    final other = store.add(
      _film(url: 'http://a.test/films/Other.mkv', serverName: 'Other.mkv'),
      root: _root,
    )!;
    expect(other.subtitles, isEmpty);
  });

  test('saves no more subtitle files with a video than the limit', () {
    final download = store.add(
      _film(
        serverName: 'Vivarium.2019.mkv',
        subtitles: [
          for (var i = 0; i < maxSubtitlesOfAVideo + 5; i++)
            DownloadSubtitleRequest(
              url: 'http://a.test/films/Vivarium.2019.l$i.srt',
              serverName: 'Vivarium.2019.l$i.srt',
            ),
        ],
      ),
      root: _root,
    )!;
    expect(download.subtitles, hasLength(maxSubtitlesOfAVideo));
  });

  test('lists the downloads in the order they were asked for', () {
    for (final name in const ['c.mkv', 'a.mkv', 'b.mkv']) {
      store.add(
        _film(url: 'http://a.test/$name', serverName: name),
        root: _root,
      );
    }

    expect(
      [for (final download in store.all()) download.name],
      ['c.mkv', 'a.mkv', 'b.mkv'],
    );
    expect(
      store
          .byUrls(const [
            'http://a.test/a.mkv',
            'http://a.test/nothing.mkv',
            'http://a.test/b.mkv',
            'http://a.test/a.mkv',
          ])
          .map((url, download) => MapEntry(url, download.name)),
      {'http://a.test/a.mkv': 'a.mkv', 'http://a.test/b.mkv': 'b.mkv'},
    );
    expect(store.byUrl('http://a.test/nothing.mkv'), isNull);
    expect(store.byId(99), isNull);
  });

  group('a download', () {
    late int id;

    setUp(() => id = store.add(_film(), root: _root)!.id);

    Download now() => store.byId(id)!;

    test('notes how far it is, and what the server said of the file', () {
      store.progress(id, 1000, size: 5000, validator: '"v1"');
      expect(
        (now().received, now().size, now().validator),
        (1000, 5000, '"v1"'),
      );
      expect(now().fraction, 0.2);

      // Further on: what the server said stays.
      store.progress(id, 2500);
      expect(
        (now().received, now().size, now().validator),
        (2500, 5000, '"v1"'),
      );
    });

    test('notes what is about to be written, as the server said it', () {
      // The index said 4000; the server says otherwise.
      store.saving(id, from: 0, size: 5000, validator: '"v1"');
      expect((now().received, now().size, now().validator), (0, 5000, '"v1"'));

      store
        ..progress(id, 3000)
        ..saving(id, from: 3000, size: 5000, validator: '"v1"');
      expect(now().received, 3000);

      // Another file by now, of which the server says little.
      store.saving(id, from: 0);
      expect((now().received, now().size, now().validator), (0, null, null));
    });

    test('starts again when the file on the server is another one', () {
      store
        ..progress(id, 1000, size: 5000, validator: '"v1"')
        ..startAgain(id);

      expect((now().received, now().size, now().validator), (0, null, null));
      expect(now().fraction, isNull);
      expect(now().state, DownloadState.queued);
    });

    test('is stopped and put back in the queue', () {
      store
        ..progress(id, 1000, size: 5000, validator: '"v1"')
        ..pause(id);
      expect(now().state, DownloadState.paused);
      expect(now().received, 1000);

      store.resume(id);
      expect(now().state, DownloadState.queued);
      expect(now().received, 1000);
    });

    test('that failed says why, and can be tried again', () {
      store.fail(id, 'The server did not answer.');
      expect(now().state, DownloadState.failed);
      expect(now().error, 'The server did not answer.');

      // Not waiting: stopping it changes nothing.
      store.pause(id);
      expect(now().state, DownloadState.failed);

      store.resume(id);
      expect(now().state, DownloadState.queued);
      expect(now().error, isNull);
    });

    test('that is whole stays whole', () {
      store
        ..progress(id, 1000, validator: '"v1"')
        ..finish(id, size: 4321);
      final done = now();
      expect(done.state, DownloadState.done);
      expect((done.received, done.size), (4321, 4321));
      expect(done.fraction, 1);
      expect(done.doneAt, isNotNull);

      store
        ..pause(id)
        ..resume(id)
        ..fail(id, 'late')
        ..progress(id, 5)
        ..startAgain(id)
        ..finish(id, size: 1);
      final after = now();
      expect(after.state, DownloadState.done);
      expect((after.received, after.size, after.error), (4321, 4321, null));
      expect(after.doneAt, done.doneAt);
    });

    test('is taken out with its subtitle files, and given back as it was', () {
      final other = store.add(
        _film(
          url: 'http://a.test/other.mkv',
          serverName: 'other.mkv',
          subtitles: const [
            DownloadSubtitleRequest(
              url: 'http://a.test/other.srt',
              serverName: 'other.srt',
            ),
          ],
        ),
        root: _root,
      )!;
      store.subtitleIs(other.subtitles.single.id, DownloadSubtitleState.saved);

      final removed = store.remove(other.id)!;

      expect(removed.name, 'other.mkv');
      expect(removed.subtitles.single.state, DownloadSubtitleState.saved);
      expect(store.byId(other.id), isNull);
      expect(library.db.select('SELECT 1 FROM download_subtitles'), isEmpty);
      expect(store.all().single.id, id);
      expect(store.remove(other.id), isNull);

      // Its name is free again.
      expect(
        store
            .add(
              _film(url: 'http://c.test/other.mkv', serverName: 'other.mkv'),
              root: _root,
            )!
            .name,
        'other.mkv',
      );
    });
  });

  test('a path is never made of names that are not safe ones', () {
    final id = store.add(_film(), root: _root)!.id;
    library.db.execute("UPDATE downloads SET name = '..\\..\\evil.mkv'");
    expect(() => store.byId(id)!.path(separator: r'\'), throwsArgumentError);

    library.db.execute("UPDATE downloads SET name = 'ok.mkv', folder = '..'");
    expect(
      () => store.byId(id)!.partPath(separator: r'\'),
      throwsArgumentError,
    );
  });

  test('the name of a subtitle file beside its video', () {
    String? beside(
      String video,
      String subtitle, {
      String saved = 'Film.mkv',
    }) =>
        subtitleNameBeside(saved, serverVideo: video, serverSubtitle: subtitle);

    expect(beside('film.mkv', 'film.srt'), 'Film.srt');
    expect(beside('film.mkv', 'FILM.en.SRT'), 'Film.en.srt');
    expect(beside('film.mkv', 'film.eng.forced.ass'), 'Film.eng.forced.ass');
    expect(beside('film.mkv', 'film - English.vtt'), 'Film.- English.vtt');
    expect(beside('film.mkv', 'subs/English.srt'), 'Film.English.srt');
    expect(beside('film.mkv', r'..\..\x.srt'), 'Film.x.srt');
    expect(beside('film.mkv', 'film.<en>:?.srt'), 'Film.en.srt');
    expect(beside('film.mkv', 'film.srt.exe'), isNull);
    expect(beside('film.mkv', 'film.mkv'), isNull);
    expect(beside('film.mkv', 'film'), isNull);
    // What tells it apart is cut to a length.
    expect(
      beside('film.mkv', 'film.${'x' * 200}.srt')!.length,
      'Film..srt'.length + maxSubtitleTagLength,
    );
    // The result is a name the path takes.
    expect(
      downloadPath(
        _root,
        'Film',
        beside('film.mkv', 'film.<en>:?.srt')!,
        separator: r'\',
      ),
      r'C:\Users\me\Downloads\Dhara\Film\Film.en.srt',
    );
  });
}
