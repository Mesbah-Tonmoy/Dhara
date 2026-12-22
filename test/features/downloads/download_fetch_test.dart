import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/features/downloads/download_fetch.dart';
import 'package:dhara/features/downloads/download_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/local_server.dart';
import 'download_server.dart';

const _srt = '1\n00:00:01,000 --> 00:00:02,000\nHi\n';
const _banglaSrt = '1\n00:00:01,000 --> 00:00:02,000\nবাংলা\n';

void main() {
  late LocalServer server;
  late LibraryDb library;
  late DownloadStore store;
  late Directory root;

  final film = videoBytes(300000);

  setUp(() async {
    server = await LocalServer.start();
    library = LibraryDb.inMemory();
    store = DownloadStore(library);
    root = Directory.systemTemp.createTempSync('dhara-fetch-');
  });

  tearDown(() async {
    await server.close();
    library.close();
    root.deleteSync(recursive: true);
  });

  Download add(
    String path, {
    String title = 'Tenet',
    List<String> subtitles = const [],
  }) => store.add(
    DownloadRequest(
      url: '${server.url(path)}',
      serverName: path.split('/').last,
      title: title,
      label: title,
      // What an index says, rounded.
      size: 290000,
      subtitles: [
        for (final subtitle in subtitles)
          DownloadSubtitleRequest(
            url: '${server.url(subtitle)}',
            serverName: subtitle.split('/').last,
          ),
      ],
    ),
    root: root.path,
  )!;

  Future<FetchEnd> fetch(
    int id, {
    Map<String, String> headers = const {},
    SendPort? events,
    Set<String>? hosts,
  }) => fetchDownload(
    library,
    FetchRequest(
      id: id,
      hosts: hosts ?? const {'127.0.0.1'},
      headers: headers,
      events: events,
      retryAfter: const [
        Duration(milliseconds: 20),
        Duration(milliseconds: 20),
        Duration(milliseconds: 20),
      ],
      stallTimeout: const Duration(seconds: 2),
      reportEvery: Duration.zero,
      noteEvery: Duration.zero,
    ),
  );

  File fileOf(Download download) =>
      File(download.path(separator: Platform.pathSeparator));
  File partOf(Download download) =>
      File(download.partPath(separator: Platform.pathSeparator));

  /// The `Range` headers of the requests for [path], in order.
  List<String?> rangesAsked(String path) => [
    for (final request in server.requests)
      if (request.uri.path == path) request.headers.value('range'),
  ];

  test('saves a video under its name, with its subtitle files', () async {
    serveBytes(server, '/films/Tenet.2020.mkv', film);
    server
      ..serve('/films/Tenet.2020.srt', '1\n00:00:01,000 --> 00:00:02,000\nHi\n')
      ..serve('/films/Tenet.2020.bn.srt', _banglaSrt);
    final download = add(
      '/films/Tenet.2020.mkv',
      subtitles: const ['/films/Tenet.2020.srt', '/films/Tenet.2020.bn.srt'],
    );
    final events = ReceivePort();
    final heard = <Object?>[];
    events.listen(heard.add);

    expect(await fetch(download.id, events: events.sendPort), FetchEnd.done);
    await pumpEventQueue();
    events.close();

    final now = store.byId(download.id)!;
    expect(now.state, DownloadState.done);
    expect((now.received, now.size), (film.length, film.length));
    expect(now.validator, '"v1"');
    expect(fileOf(download).readAsBytesSync(), film);
    expect(partOf(download).existsSync(), isFalse);
    expect(
      fileOf(download).path,
      endsWith('Tenet${Platform.pathSeparator}Tenet.2020.mkv'),
    );
    expect(now.subtitles.map((subtitle) => subtitle.state).toSet(), {
      DownloadSubtitleState.saved,
    });
    expect(
      File(
        now.subtitlePath(now.subtitles[1], separator: Platform.pathSeparator),
      ).readAsStringSync(),
      _banglaSrt,
    );
    expect(
      [
        for (final file in fileOf(download).parent.listSync()) file.path,
      ].map((path) => path.split(Platform.pathSeparator).last).toSet(),
      {'Tenet.2020.mkv', 'Tenet.2020.srt', 'Tenet.2020.bn.srt'},
    );
    // First the way to stop it, then how far it is.
    expect(heard.first, isA<SendPort>());
    final progress = heard.whereType<DownloadProgress>().toList();
    expect(progress.first.received, 0);
    expect(progress.last.received, film.length);
    expect(progress.last.total, film.length);
    // The whole file was asked for, as it is.
    expect(rangesAsked('/films/Tenet.2020.mkv'), [null]);
  });

  test('goes on where it broke off, by itself', () async {
    var breaks = 2;
    serveBytes(
      server,
      '/films/Tenet.2020.mkv',
      film,
      breakAfter: () => breaks-- > 0 ? 100000 : null,
    );
    final download = add('/films/Tenet.2020.mkv');

    expect(await fetch(download.id), FetchEnd.done);

    expect(fileOf(download).readAsBytesSync(), film);
    final ranges = rangesAsked('/films/Tenet.2020.mkv');
    expect(ranges, hasLength(3));
    expect(ranges.first, isNull);
    expect(ranges[1], startsWith('bytes='));
    expect(ranges[2], startsWith('bytes='));
    for (final request in server.requests.skip(1)) {
      expect(request.headers.value('if-range'), '"v1"');
    }
  });

  test('goes on from what an earlier run noted, and from no more', () async {
    serveBytes(server, '/films/Tenet.2020.mkv', film);
    final download = add('/films/Tenet.2020.mkv');
    fileOf(download).parent.createSync(recursive: true);
    // More on the disk than was noted as good.
    partOf(
      download,
    ).writeAsBytesSync([...film.sublist(0, 50000), ...List.filled(9000, 0xee)]);
    store.saving(download.id, from: 0, size: film.length, validator: '"v1"');
    store.progress(download.id, 50000);

    expect(await fetch(download.id), FetchEnd.done);

    expect(rangesAsked('/films/Tenet.2020.mkv'), ['bytes=50000-']);
    expect(fileOf(download).readAsBytesSync(), film);
  });

  test('starts again when the file on the server is another one', () async {
    serveBytes(server, '/films/Tenet.2020.mkv', film, tag: '"v2"');
    final download = add('/films/Tenet.2020.mkv');
    fileOf(download).parent.createSync(recursive: true);
    partOf(download).writeAsBytesSync(List.filled(50000, 0xee));
    store.saving(download.id, from: 0, size: 99999, validator: '"v1"');
    store.progress(download.id, 50000);

    expect(await fetch(download.id), FetchEnd.done);

    expect(rangesAsked('/films/Tenet.2020.mkv'), ['bytes=50000-']);
    expect(fileOf(download).readAsBytesSync(), film);
    expect(store.byId(download.id)!.validator, '"v2"');
  });

  test('a file without a name on its server comes whole each time', () async {
    var breaks = 1;
    serveBytes(
      server,
      '/films/Tenet.2020.mkv',
      film,
      tag: null,
      breakAfter: () => breaks-- > 0 ? 100000 : null,
    );
    final download = add('/films/Tenet.2020.mkv');

    expect(await fetch(download.id), FetchEnd.done);

    expect(rangesAsked('/films/Tenet.2020.mkv'), [null, null]);
    expect(fileOf(download).readAsBytesSync(), film);
  });

  test('keeps nothing that does not start as a video file does', () async {
    server.serve('/films/Tenet.2020.mkv', '<html>Sign in first</html>' * 100);
    final download = add('/films/Tenet.2020.mkv');

    expect(await fetch(download.id), FetchEnd.failed);

    final now = store.byId(download.id)!;
    expect(now.state, DownloadState.failed);
    expect(now.error, 'What its server sent is not a video file.');
    expect(now.received, 0);
    expect(fileOf(download).existsSync(), isFalse);
    expect(partOf(download).existsSync(), isFalse);
  });

  test('a list under a video\'s name is not kept either', () async {
    server.serve(
      '/films/Tenet.2020.mkv',
      '#EXTM3U\nC:\\Windows\\win.ini\n',
      contentType: 'video/x-matroska',
    );
    final download = add('/films/Tenet.2020.mkv');

    expect(await fetch(download.id), FetchEnd.failed);
    expect(fileOf(download).existsSync(), isFalse);
    expect(partOf(download).existsSync(), isFalse);
  });

  test('gives up at once on a file its server no longer has', () async {
    final download = add('/films/Gone.mkv');

    expect(await fetch(download.id), FetchEnd.failed);

    expect(
      store.byId(download.id)!.error,
      'Its server no longer has this file.',
    );
    expect(server.requests, hasLength(1));
  });

  test('gives up after a few tries that got nowhere, and keeps what it '
      'has', () async {
    var asked = 0;
    serveBytes(
      server,
      '/films/Tenet.2020.mkv',
      film,
      // The first try brings a part; after that the server sends errors.
      breakAfter: () => 100000,
      statusOf: () => asked++ == 0 ? null : HttpStatus.serviceUnavailable,
    );
    final download = add('/films/Tenet.2020.mkv');

    expect(await fetch(download.id), FetchEnd.failed);

    final now = store.byId(download.id)!;
    expect(now.state, DownloadState.failed);
    expect(now.error, 'Its server answered with an error (503).');
    // One that brought something, then three tries in vain.
    expect(asked, 4);
    expect(now.received, inInclusiveRange(1, 100000));
    expect(partOf(download).lengthSync(), now.received);

    // Asked to try again, it goes on from there.
    asked = 0;
    serveBytes(server, '/films/Tenet.2020.mkv', film);
    store.resume(download.id);
    expect(await fetch(download.id), FetchEnd.done);
    expect(
      server.requests.last.headers.value('range'),
      'bytes=${now.received}-',
    );
    expect(fileOf(download).readAsBytesSync(), film);
  });

  test('talks to no server that is not switched on', () async {
    serveBytes(server, '/films/Tenet.2020.mkv', film);
    final download = add('/films/Tenet.2020.mkv');

    expect(
      await fetch(download.id, hosts: const {'other.test'}),
      FetchEnd.failed,
    );

    expect(
      store.byId(download.id)!.error,
      'Its server is not among the servers that are switched on.',
    );
    expect(server.requests, isEmpty);

    // Nor one a server sends it on to.
    server.redirect('/films/Moved.mkv', 'http://localhost:1/Moved.mkv');
    final moved = add('/films/Moved.mkv');
    expect(await fetch(moved.id), FetchEnd.failed);
    expect(store.byId(moved.id)!.state, DownloadState.failed);
    expect(fileOf(moved).existsSync(), isFalse);
  });

  test('a server that wants a session says so, and the download stays as '
      'it was', () async {
    server.serve(
      '/films/Tenet.2020.mkv',
      'no',
      status: HttpStatus.unauthorized,
    );
    final download = add('/films/Tenet.2020.mkv');

    expect(await fetch(download.id), FetchEnd.refused);
    expect(store.byId(download.id)!.state, DownloadState.queued);

    // With the session, the video and a subtitle file beside it are
    // fetched; a subtitle file on another server is asked without it.
    serveBytes(server, '/films/Tenet.2020.mkv', film);
    server.serve('/films/Tenet.2020.srt', _srt);
    expect(
      await fetch(download.id, headers: const {'x-emby-token': 'secret'}),
      FetchEnd.done,
    );
    expect(server.requests.last.headers.value('x-emby-token'), 'secret');
  });

  test('the session of the video\'s server goes to that server only', () async {
    final other = await LocalServer.start();
    addTearDown(other.close);
    other.serve('/subs/Tenet.2020.srt', _srt);
    serveBytes(server, '/films/Tenet.2020.mkv', film);
    server.serve('/films/Tenet.2020.en.srt', _srt);
    final download = store.add(
      DownloadRequest(
        url: '${server.url('/films/Tenet.2020.mkv')}',
        serverName: 'Tenet.2020.mkv',
        title: 'Tenet',
        label: 'Tenet',
        subtitles: [
          DownloadSubtitleRequest(
            url: '${server.url('/films/Tenet.2020.en.srt')}',
            serverName: 'Tenet.2020.en.srt',
          ),
          DownloadSubtitleRequest(
            url: '${other.url('/subs/Tenet.2020.srt')}',
            serverName: 'Tenet.2020.srt',
          ),
        ],
      ),
      root: root.path,
    )!;

    expect(
      await fetch(download.id, headers: const {'x-emby-token': 'secret'}),
      FetchEnd.done,
    );

    expect(
      [
        for (final request in server.requests)
          request.headers.value('x-emby-token'),
      ],
      ['secret', 'secret'],
    );
    expect(other.requests.single.headers.value('x-emby-token'), isNull);
    expect(store.byId(download.id)!.subtitles.map((s) => s.state).toSet(), {
      DownloadSubtitleState.saved,
    });
  });

  test('what a server sends under a subtitle\'s name is kept only if it '
      'starts as a subtitle file does', () async {
    serveBytes(server, '/films/Tenet.2020.mkv', film);
    server
      ..serve('/films/Tenet.2020.srt', '# mpv EDL v0\n\\\\host\\share\\x\n')
      ..serve('/films/Tenet.2020.en.srt', '#EXTM3U\nhttp://192.168.0.1/x\n')
      ..serve('/films/Tenet.2020.bn.srt', _banglaSrt);
    final download = add(
      '/films/Tenet.2020.mkv',
      subtitles: const [
        '/films/Tenet.2020.srt',
        '/films/Tenet.2020.en.srt',
        '/films/Tenet.2020.bn.srt',
      ],
    );

    expect(await fetch(download.id), FetchEnd.done);

    expect(
      store.byId(download.id)!.subtitles.map((subtitle) => subtitle.state),
      [
        DownloadSubtitleState.givenUp,
        DownloadSubtitleState.givenUp,
        DownloadSubtitleState.saved,
      ],
    );
    expect(
      {
        for (final file in fileOf(download).parent.listSync())
          file.path.split(Platform.pathSeparator).last,
      },
      {'Tenet.2020.mkv', 'Tenet.2020.bn.srt'},
    );
  });

  test('a subtitle file is not written over one that lies there', () async {
    serveBytes(server, '/films/Tenet.2020.mkv', film);
    server.serve('/films/Tenet.2020.srt', _srt);
    final download = add(
      '/films/Tenet.2020.mkv',
      subtitles: const ['/films/Tenet.2020.srt'],
    );
    final own = File(
      store
          .byId(download.id)!
          .subtitlePath(
            store.byId(download.id)!.subtitles.single,
            separator: Platform.pathSeparator,
          ),
    );
    own.parent.createSync(recursive: true);
    own.writeAsStringSync('my own');

    expect(await fetch(download.id), FetchEnd.done);

    expect(own.readAsStringSync(), 'my own');
    expect(
      store.byId(download.id)!.subtitles.single.state,
      DownloadSubtitleState.givenUp,
    );
    expect(
      {
        for (final file in fileOf(download).parent.listSync())
          file.path.split(Platform.pathSeparator).last,
      },
      {'Tenet.2020.mkv', 'Tenet.2020.srt'},
    );
  });

  test(
    'a subtitle file that is not to be had does not hold up the video',
    () async {
      serveBytes(server, '/films/Tenet.2020.mkv', film);
      server.serve('/films/Tenet.2020.en.srt', 'x' * (21 * 1024 * 1024));
      final download = add(
        '/films/Tenet.2020.mkv',
        subtitles: const ['/films/Tenet.2020.srt', '/films/Tenet.2020.en.srt'],
      );

      expect(await fetch(download.id), FetchEnd.done);

      final now = store.byId(download.id)!;
      expect(now.state, DownloadState.done);
      expect(now.subtitles.map((subtitle) => subtitle.state).toList(), [
        DownloadSubtitleState.givenUp,
        DownloadSubtitleState.givenUp,
      ]);
      expect(
        [
          for (final file in fileOf(download).parent.listSync()) file.path,
        ].map((path) => path.split(Platform.pathSeparator).last).toList(),
        ['Tenet.2020.mkv'],
      );
    },
  );

  test('stops when told, and keeps what came', () async {
    final release = Completer<void>();
    serveBytes(
      server,
      '/films/Tenet.2020.mkv',
      film,
      // Sends a part, then waits.
      pauseAfter: 100000,
      until: release.future,
    );
    final download = add('/films/Tenet.2020.mkv');
    final events = ReceivePort();
    SendPort? control;
    final someCame = Completer<void>();
    events.listen((message) {
      if (message is SendPort) control = message;
      if (message is DownloadProgress &&
          message.received > 0 &&
          !someCame.isCompleted) {
        someCame.complete();
      }
    });

    final ended = fetch(download.id, events: events.sendPort);
    await someCame.future;
    control!.send(null);

    expect(await ended, FetchEnd.stopped);
    release.complete();
    events.close();
    final now = store.byId(download.id)!;
    // Whoever stopped it says what becomes of it.
    expect(now.state, DownloadState.queued);
    expect(now.received, inInclusiveRange(1, 100000));
    expect(partOf(download).lengthSync(), now.received);
    expect(fileOf(download).existsSync(), isFalse);
  });

  test('fetches nothing that is not in the queue', () async {
    serveBytes(server, '/films/Tenet.2020.mkv', film);
    final download = add('/films/Tenet.2020.mkv');
    store.pause(download.id);

    expect(await fetch(download.id), FetchEnd.stopped);
    expect(await fetch(99), FetchEnd.gone);
    expect(server.requests, isEmpty);
  });

  test('leaves a file alone that is in the folder under that name', () async {
    serveBytes(server, '/films/Tenet.2020.mkv', film);
    final download = add('/films/Tenet.2020.mkv');
    fileOf(download).parent.createSync(recursive: true);
    fileOf(download).writeAsStringSync('the user\'s own');

    expect(await fetch(download.id), FetchEnd.failed);

    expect(
      store.byId(download.id)!.error,
      'A file of that name is already in the downloads folder.',
    );
    expect(fileOf(download).readAsStringSync(), 'the user\'s own');
    expect(server.requests, isEmpty);
  });

  test('a file that was whole when the app closed is taken as it is', () async {
    final download = add('/films/Tenet.2020.mkv');
    fileOf(download).parent.createSync(recursive: true);
    fileOf(download).writeAsBytesSync(film);
    store.saving(download.id, from: 0, size: film.length, validator: '"v1"');
    store.progress(download.id, film.length);

    expect(await fetch(download.id), FetchEnd.done);

    expect(store.byId(download.id)!.state, DownloadState.done);
    expect(server.requests, isEmpty);
  });

  test(
    'does not go by a name in the database that is not a safe one',
    () async {
      serveBytes(server, '/films/Tenet.2020.mkv', film);
      final download = add('/films/Tenet.2020.mkv');
      library.db.execute(r"UPDATE downloads SET name = '..\..\evil.mkv'");

      expect(await fetch(download.id), FetchEnd.failed);

      expect(
        store.byId(download.id)!.error,
        'The name of this download is not a safe one.',
      );
      expect(server.requests, isEmpty);
      expect(root.listSync(), isEmpty);
    },
  );

  group('taking a download out', () {
    test(
      'removes its files, and its folder if nothing is left in it',
      () async {
        serveBytes(server, '/films/Tenet.2020.mkv', film);
        server.serve('/films/Tenet.2020.srt', _srt);
        final download = add(
          '/films/Tenet.2020.mkv',
          subtitles: const ['/films/Tenet.2020.srt'],
        );
        await fetch(download.id);
        expect(fileOf(download).existsSync(), isTrue);

        final removed = await removeDownload(library, download.id);

        expect(removed!.id, download.id);
        expect(store.all(), isEmpty);
        expect(root.listSync(), isEmpty);
        expect(await removeDownload(library, download.id), isNull);
      },
    );

    test('removes a part, and leaves what is not its own', () async {
      final download = add('/films/Tenet.2020.mkv');
      final folder = fileOf(download).parent..createSync(recursive: true);
      partOf(download).writeAsBytesSync(film.sublist(0, 1000));
      final own = File('${folder.path}${Platform.pathSeparator}notes.txt')
        ..writeAsStringSync('mine');

      await removeDownload(library, download.id);

      expect(partOf(download).existsSync(), isFalse);
      expect(own.readAsStringSync(), 'mine');
      expect(folder.existsSync(), isTrue);
    });

    test('removes nothing by a name that is not a safe one', () async {
      final outside = File(
        '${root.parent.path}${Platform.pathSeparator}'
        'dhara-outside-${root.path.hashCode}.mkv',
      )..writeAsStringSync('not the app\'s');
      addTearDown(outside.deleteSync);
      final download = add('/films/Tenet.2020.mkv');
      library.db.execute('UPDATE downloads SET folder = ?, name = ?', [
        '..',
        outside.path.split(Platform.pathSeparator).last,
      ]);

      final removed = await removeDownload(library, download.id);

      expect(removed, isNotNull);
      expect(store.all(), isEmpty);
      expect(outside.existsSync(), isTrue);
    });
  });
}
