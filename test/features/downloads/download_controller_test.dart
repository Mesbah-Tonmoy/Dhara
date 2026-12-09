import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/core/db/library_isolate.dart';
import 'package:dhara/core/settings/key_value_store.dart';
import 'package:dhara/features/downloads/download_controller.dart';
import 'package:dhara/features/downloads/download_fetch.dart';
import 'package:dhara/features/downloads/download_store.dart';
import 'package:dhara/features/playback/media_sessions.dart';
import 'package:dhara/features/sources/source.dart';
import 'package:dhara/features/sources/source_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/local_server.dart';
import 'download_server.dart';

FetchRequest _quick({
  required int id,
  required Set<String> hosts,
  required Map<String, String> headers,
  required SendPort events,
}) => FetchRequest(
  id: id,
  hosts: hosts,
  headers: headers,
  events: events,
  retryAfter: const [Duration(milliseconds: 20)],
  stallTimeout: const Duration(seconds: 2),
  reportEvery: Duration.zero,
  noteEvery: Duration.zero,
);

void main() {
  late LocalServer server;
  late LibraryDb db;
  late SourceStore sources;
  late MemoryKeyValueStore settings;
  late Directory root;
  late DownloadController downloads;

  final film = videoBytes(200000);

  DownloadController controller({MediaSessions? sessions}) =>
      DownloadController(
        library: LocalLibrary(db),
        sources: sources,
        settings: settings,
        sessions: sessions,
        defaultFolder: root.path,
        newRequest: _quick,
      );

  setUp(() async {
    server = await LocalServer.start();
    db = LibraryDb.inMemory();
    root = Directory.systemTemp.createTempSync('dhara-queue-');
    settings = MemoryKeyValueStore();
    sources = SourceStore(
      starter: [
        Source(
          id: 'films',
          name: 'Films',
          type: SourceType.directoryListing,
          category: SourceCategory.movies,
          baseUrls: [server.url('/films/')],
        ),
      ],
    );
    await sources.setEnabled(const ['films'], enabled: true);
    downloads = controller();
  });

  tearDown(() async {
    downloads.dispose();
    await server.close();
    db.close();
    root.deleteSync(recursive: true);
  });

  DownloadRequest request(String name, {String title = 'Tenet'}) =>
      DownloadRequest(
        url: '${server.url('/films/$name')}',
        serverName: name,
        title: title,
        label: title,
      );

  /// Waits until [done] holds, looking again whenever the queue changes.
  Future<void> until(bool Function() done) async {
    if (done()) return;
    final reached = Completer<void>();
    void look() {
      if (done() && !reached.isCompleted) reached.complete();
    }

    downloads.addListener(look);
    try {
      await reached.future.timeout(const Duration(seconds: 20));
    } finally {
      downloads.removeListener(look);
    }
  }

  Download of(String name) => downloads.byUrl('${server.url('/films/$name')}')!;

  File fileOf(Download download) =>
      File(download.path(separator: Platform.pathSeparator));

  test('fetches what is put in the queue', () async {
    serveBytes(server, '/films/Tenet.mkv', film);
    var notified = 0;
    downloads.addListener(() => notified++);
    await downloads.load();
    expect(downloads.downloads, isEmpty);

    final (added, problem) = await downloads.add(request('Tenet.mkv'));

    expect(problem, isNull);
    expect(added!.state, DownloadState.queued);
    expect(downloads.isFetching(added.id), isTrue);
    expect(downloads.activityOf(added.id), isNotNull);
    await until(() => of('Tenet.mkv').state == DownloadState.done);
    expect(downloads.isFetching(added.id), isFalse);
    expect(downloads.activityOf(added.id), isNull);
    expect(downloads.waiting, 0);
    expect(fileOf(of('Tenet.mkv')).readAsBytesSync(), film);
    expect(notified, greaterThan(2));

    // Asked for again, it is the one that is there.
    final (again, _) = await downloads.add(request('Tenet.mkv'));
    expect(again!.id, added.id);
    expect(again.state, DownloadState.done);
    expect(server.requests, hasLength(1));
  });

  test('says why a video is not put in the queue', () async {
    expect(
      (await downloads.add(request('Tenet.exe'))).$2,
      DownloadProblem.notAVideo,
    );

    final none = DownloadController(
      library: const NoLibrary(),
      sources: sources,
      settings: settings,
      defaultFolder: root.path,
    );
    addTearDown(none.dispose);
    await none.load();
    expect(
      (await none.add(request('Tenet.mkv'))).$2,
      DownloadProblem.noLibrary,
    );

    final nowhere = DownloadController(
      library: LocalLibrary(db),
      sources: sources,
      settings: settings,
    );
    addTearDown(nowhere.dispose);
    expect(nowhere.folder, isNull);
    expect(
      (await nowhere.add(request('Tenet.mkv'))).$2,
      DownloadProblem.noFolder,
    );
    expect(downloads.downloads, isEmpty);
  });

  test('fetches a few at once, in the order they were asked for', () async {
    final release = Completer<void>();
    for (final name in const ['a.mkv', 'b.mkv', 'c.mkv', 'd.mkv']) {
      serveBytes(
        server,
        '/films/$name',
        film,
        pauseAfter: 1000,
        until: release.future,
      );
    }
    downloads.setAtOnce(2);
    for (final name in const ['a.mkv', 'b.mkv', 'c.mkv', 'd.mkv']) {
      await downloads.add(request(name));
    }

    List<String> fetching() => [
      for (final download in downloads.downloads)
        if (downloads.isFetching(download.id)) download.name,
    ];

    expect(fetching(), ['a.mkv', 'b.mkv']);
    expect(downloads.waiting, 4);

    // One more at once: the next of the queue starts.
    downloads.setAtOnce(3);
    expect(fetching(), ['a.mkv', 'b.mkv', 'c.mkv']);
    expect(settings.getInt(DownloadController.atOnceKey), 3);

    release.complete();
    await until(
      () => downloads.downloads.every(
        (download) => download.state == DownloadState.done,
      ),
    );
    expect(fetching(), isEmpty);

    // No more than three, no fewer than one.
    downloads.setAtOnce(9);
    expect(downloads.atOnce, 3);
    downloads.setAtOnce(0);
    expect(downloads.atOnce, 1);
    settings.values[DownloadController.atOnceKey] = 40;
    expect(downloads.atOnce, DownloadController.defaultAtOnce);
  });

  test('stops a download and goes on with it later', () async {
    final release = Completer<void>();
    serveBytes(
      server,
      '/films/Tenet.mkv',
      film,
      pauseAfter: 50000,
      until: release.future,
    );
    serveBytes(server, '/films/Next.mkv', film);
    downloads.setAtOnce(1);
    final (first, _) = await downloads.add(request('Tenet.mkv'));
    await downloads.add(request('Next.mkv'));
    await until(() => (downloads.activityOf(first!.id)?.received ?? 0) > 0);

    await downloads.pause(first!.id);

    expect(of('Tenet.mkv').state, DownloadState.paused);
    expect(downloads.isFetching(first.id), isFalse);
    final had = of('Tenet.mkv').received;
    expect(had, inInclusiveRange(1, 50000));
    // Its place goes to the next one.
    await until(() => of('Next.mkv').state == DownloadState.done);
    expect(of('Tenet.mkv').state, DownloadState.paused);

    release.complete();
    serveBytes(server, '/films/Tenet.mkv', film);
    await downloads.resume(first.id);
    await until(() => of('Tenet.mkv').state == DownloadState.done);

    expect(server.requests.last.headers.value('range'), 'bytes=$had-');
    expect(fileOf(of('Tenet.mkv')).readAsBytesSync(), film);
  });

  test(
    'takes a download out while it is being fetched, with its files',
    () async {
      final release = Completer<void>();
      serveBytes(
        server,
        '/films/Tenet.mkv',
        film,
        pauseAfter: 50000,
        until: release.future,
      );
      final (added, _) = await downloads.add(request('Tenet.mkv'));
      await until(() => (downloads.activityOf(added!.id)?.received ?? 0) > 0);
      final part = File(added!.partPath(separator: Platform.pathSeparator));
      expect(part.existsSync(), isTrue);

      await downloads.remove(added.id);
      release.complete();

      expect(downloads.downloads, isEmpty);
      expect(downloads.byUrl(added.url), isNull);
      expect(downloads.isFetching(added.id), isFalse);
      expect(part.existsSync(), isFalse);
      expect(root.listSync(), isEmpty);
    },
  );

  test('takes the queue up again when the app starts', () async {
    serveBytes(server, '/films/Tenet.mkv', film);
    serveBytes(server, '/films/Paused.mkv', film);
    final store = DownloadStore(db);
    store.add(request('Tenet.mkv'), root: root.path);
    store.pause(store.add(request('Paused.mkv'), root: root.path)!.id);

    await downloads.load();
    await until(() => of('Tenet.mkv').state == DownloadState.done);

    // What the user had stopped stays stopped.
    expect(of('Paused.mkv').state, DownloadState.paused);
    expect(server.requests, hasLength(1));
  });

  test('a download that failed says why and can be tried again', () async {
    final (added, _) = await downloads.add(request('Gone.mkv'));
    await until(() => of('Gone.mkv').state == DownloadState.failed);
    expect(of('Gone.mkv').error, 'Its server no longer has this file.');
    expect(downloads.isFetching(added!.id), isFalse);

    serveBytes(server, '/films/Gone.mkv', film);
    await downloads.resume(added.id);
    await until(() => of('Gone.mkv').state == DownloadState.done);
  });

  test('fetches from no server that was switched off', () async {
    serveBytes(server, '/films/Tenet.mkv', film);
    await sources.setEnabled(const ['films'], enabled: false);

    await downloads.add(request('Tenet.mkv'));
    await until(() => of('Tenet.mkv').state == DownloadState.failed);

    expect(
      of('Tenet.mkv').error,
      'Its server is not among the servers that are switched on.',
    );
    expect(server.requests, isEmpty);
  });

  group('the downloads folder', () {
    test('is the system\'s unless the user names one', () {
      expect(downloads.folder, root.path);
      expect(downloads.folderIsNamed, isFalse);

      expect(downloads.setFolder(r'D:\Films'), isTrue);
      expect(downloads.folder, r'D:\Films');
      expect(downloads.folderIsNamed, isTrue);
      expect(settings.getString(DownloadController.folderKey), r'D:\Films');

      expect(downloads.setFolder(null), isTrue);
      expect(downloads.folder, root.path);
      expect(settings.getString(DownloadController.folderKey), isNull);
    });

    test('must be a whole path that leads nowhere else', () {
      for (final path in const [
        r'D:\Films',
        r'D:/Films/New',
        r'\\nas\films',
        '/home/me/films',
      ]) {
        expect(DownloadController.isUsableFolder(path), isTrue, reason: path);
      }
      for (final path in [
        'Films',
        r'..\Films',
        r'D:\Films\..\Windows',
        r'D:\Films\.\x',
        'D:Films',
        '',
        'http://a.test/films',
        'D:\\${'x' * 300}',
      ]) {
        expect(DownloadController.isUsableFolder(path), isFalse, reason: path);
        expect(downloads.setFolder(path), path.isEmpty, reason: path);
      }
      // A setting that was written by hand counts for nothing.
      settings.values[DownloadController.folderKey] = r'..\Films';
      expect(downloads.folder, root.path);
    });

    test('a change leaves what was saved where it is', () async {
      serveBytes(server, '/films/Tenet.mkv', film);
      serveBytes(server, '/films/Next.mkv', film);
      await downloads.add(request('Tenet.mkv'));
      await until(() => of('Tenet.mkv').state == DownloadState.done);
      final other = Directory.systemTemp.createTempSync('dhara-queue-2-');
      addTearDown(() => other.deleteSync(recursive: true));

      downloads.setFolder(other.path);
      await downloads.add(request('Next.mkv'));
      await until(() => of('Next.mkv').state == DownloadState.done);

      expect(of('Tenet.mkv').root, root.path);
      expect(fileOf(of('Tenet.mkv')).existsSync(), isTrue);
      expect(of('Next.mkv').root, other.path);
      expect(fileOf(of('Next.mkv')).path, startsWith(other.path));
    });
  });

  test('says how fast a download comes and how long it will take', () {
    const activity = DownloadActivity(
      received: 1000,
      total: 5000,
      bytesPerSecond: 500,
    );
    expect(activity.timeLeft, const Duration(seconds: 8));
    expect(
      const DownloadActivity(received: 1000, total: 5000).timeLeft,
      isNull,
    );
    expect(
      const DownloadActivity(received: 1000, bytesPerSecond: 500).timeLeft,
      isNull,
    );
  });
}
