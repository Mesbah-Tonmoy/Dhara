import 'dart:async';

import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/core/db/library_isolate.dart';
import 'package:dhara/core/settings/key_value_store.dart';
import 'package:dhara/features/downloads/download_controller.dart';
import 'package:dhara/features/downloads/download_fetch.dart';
import 'package:dhara/features/downloads/download_store.dart';
import 'package:dhara/features/downloads/ui/downloads_screen.dart';
import 'package:dhara/widgets/surfaces.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_app.dart';

/// The library of a test, in which a fetch never touches the network or
/// the disk: it is held until the test ends it, and taking a download out
/// only takes its row out.
class _HeldFetches implements LibraryWorker {
  _HeldFetches(this._db) : _local = LocalLibrary(_db);

  final LibraryDb _db;
  final LocalLibrary _local;

  /// The fetches that were started and have not ended, by download.
  final held = <int, Completer<FetchEnd>>{};

  @override
  Future<R> run<A, R>(LibraryWork<A, R> work, A argument) {
    if (identical(work, fetchDownload)) {
      final fetch = Completer<FetchEnd>();
      held[(argument as FetchRequest).id] = fetch;
      return fetch.future as Future<R>;
    }
    if (identical(work, removeDownload)) {
      return Future.value(DownloadStore(_db).remove(argument as int) as R);
    }
    return _local.run(work, argument);
  }

  @override
  Future<void> close() => _local.close();
}

const _root = r'D:\Films';
const _gb = 1024 * 1024 * 1024;

DownloadRequest _film(String name, {int? size}) => DownloadRequest(
  url: 'http://10.0.0.1/films/$name.mkv',
  serverName: '$name.mkv',
  title: name,
  label: name,
  year: 2020,
  height: 1080,
  size: size,
);

void main() {
  late LibraryDb db;
  late DownloadStore store;
  late _HeldFetches library;
  late MemoryKeyValueStore settings;
  DownloadController? controller;

  setUp(() {
    db = LibraryDb.inMemory();
    store = DownloadStore(db);
    library = _HeldFetches(db);
    settings = MemoryKeyValueStore();
    controller = null;
  });

  /// Starts the app with the downloads of [store] and opens [place].
  Future<void> boot(
    WidgetTester tester, {
    String? place = 'downloads',
    String? folder = _root,
    Future<String?> Function()? pickFolder,
  }) async {
    tester.view
      ..physicalSize = const Size(1280, 720)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        db: db,
        newDownloads: (_, sources) => controller = DownloadController(
          library: library,
          sources: sources,
          settings: settings,
          defaultFolder: folder,
          pickFolder: pickFolder ?? () async => null,
        ),
      ).app,
    );
    addTearDown(() => controller?.dispose());
    unawaited(controller!.load());
    await tester.pumpAndSettle();
    if (place != null) {
      await tester.tap(find.byKey(Key('rail-$place')));
      await tester.pumpAndSettle();
    }
  }

  String status(WidgetTester tester, int id) =>
      tester.widget<Text>(find.byKey(Key('download-status-$id'))).data!;

  /// What the message at the bottom of the window says.
  String toast(WidgetTester tester) => tester
      .widget<Text>(
        find.descendant(
          of: find.byKey(const Key('toast')),
          matching: find.byType(Text),
        ),
      )
      .textSpan!
      .toPlainText();

  testWidgets('with nothing downloaded the page says how to', (tester) async {
    await boot(tester);
    expect(find.byType(DownloadsScreen), findsOneWidget);
    expect(find.byKey(const Key('downloads-empty')), findsOneWidget);
    expect(find.textContaining('Use Download on the page'), findsOneWidget);
    // Nothing is on its way: the title bar says nothing.
    expect(find.byKey(const Key('shell-downloads')), findsNothing);
  });

  testWidgets('without a folder the page says to name one', (tester) async {
    await boot(tester, folder: null);
    expect(find.textContaining('Name a downloads folder'), findsOneWidget);
  });

  testWidgets('each download says where it stands and what can be done', (
    tester,
  ) async {
    final fetched = store.add(_film('Arrival', size: 2 * _gb), root: _root)!;
    final waits = store.add(_film('Brazil', size: 2 * _gb), root: _root)!;
    final paused = store.add(_film('Contact', size: 2 * _gb), root: _root)!;
    final failed = store.add(_film('Dune', size: 2 * _gb), root: _root)!;
    final saved = store.add(_film('Enemy', size: 2 * _gb), root: _root)!;
    store
      ..progress(paused.id, _gb, size: 2 * _gb)
      ..pause(paused.id)
      ..fail(failed.id, 'Its server no longer has this file.')
      ..finish(saved.id, size: 2 * _gb);
    settings.setInt(DownloadController.atOnceKey, 1).ignore();

    await boot(tester);

    // One at once: the first is being fetched, the second waits.
    expect(library.held.keys, [fetched.id]);
    expect(status(tester, fetched.id), '0 B of 2.0 GB');
    expect(status(tester, waits.id), 'Waiting');
    expect(status(tester, paused.id), 'Paused · 1.0 GB of 2.0 GB');
    expect(
      status(tester, failed.id),
      'Failed: Its server no longer has this file.',
    );
    expect(status(tester, saved.id), 'Saved · 2.0 GB · 1080p');

    expect(find.byKey(Key('download-pause-${fetched.id}')), findsOneWidget);
    expect(find.byKey(Key('download-pause-${waits.id}')), findsOneWidget);
    expect(find.byKey(Key('download-resume-${paused.id}')), findsOneWidget);
    expect(find.byKey(Key('download-retry-${failed.id}')), findsOneWidget);
    expect(find.byKey(Key('download-path-${saved.id}')), findsOneWidget);
    // A bar for all but the one that is whole; half of the paused one.
    expect(find.byKey(Key('download-bar-${saved.id}')), findsNothing);
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byKey(Key('download-bar-${paused.id}')),
          )
          .value,
      .5,
    );

    expect(find.text('ON THE WAY'), findsOneWidget);
    expect(find.text('SAVED'), findsOneWidget);
    expect(find.textContaining('1 saved · 4 on the way'), findsOneWidget);

    // The title bar counts what is waiting or being fetched only.
    expect(
      tester.widget<Text>(find.byKey(const Key('shell-downloads-label'))).data,
      'Downloading 2 · 0%',
    );
  });

  testWidgets('pause, resume and try again move a download', (tester) async {
    final first = store.add(_film('Arrival', size: _gb), root: _root)!;
    final second = store.add(_film('Brazil', size: _gb), root: _root)!;
    final failed = store.add(_film('Contact', size: _gb), root: _root)!;
    store.fail(failed.id, 'Its server refused the file.');
    settings.setInt(DownloadController.atOnceKey, 1).ignore();
    await boot(tester);

    // The one that waits is paused: nothing of it was being fetched.
    await tester.tap(find.byKey(Key('download-pause-${second.id}')));
    await tester.pumpAndSettle();
    expect(status(tester, second.id), 'Paused · 0 B of 1.0 GB');
    expect(store.byId(second.id)!.state, DownloadState.paused);
    expect(library.held.keys, [first.id]);

    await tester.tap(find.byKey(Key('download-resume-${second.id}')));
    await tester.pumpAndSettle();
    expect(status(tester, second.id), 'Waiting');
    expect(store.byId(second.id)!.state, DownloadState.queued);

    await tester.tap(find.byKey(Key('download-retry-${failed.id}')));
    await tester.pumpAndSettle();
    expect(status(tester, failed.id), 'Waiting');
    expect(store.byId(failed.id)!.error, isNull);
  });

  testWidgets('a download is taken out only after the user said so', (
    tester,
  ) async {
    final saved = store.add(_film('Enemy', size: _gb), root: _root)!;
    final paused = store.add(_film('Contact', size: _gb), root: _root)!;
    store
      ..finish(saved.id, size: _gb)
      ..pause(paused.id);
    await boot(tester);

    await tester.tap(find.byKey(Key('download-remove-${saved.id}')));
    await tester.pumpAndSettle();
    expect(find.text('Remove this download?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('download-remove-cancel')));
    await tester.pumpAndSettle();
    expect(store.byId(saved.id), isNotNull);

    await tester.tap(find.byKey(Key('download-remove-${saved.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('download-remove-confirm')));
    await tester.pumpAndSettle();
    expect(store.byId(saved.id), isNull);
    expect(find.byKey(Key('download-status-${saved.id}')), findsNothing);
    expect(toast(tester), 'Enemy Removed from the disk.');

    // One that is not whole is cancelled, in those words.
    await tester.tap(find.byKey(Key('download-remove-${paused.id}')));
    await tester.pumpAndSettle();
    expect(find.text('Cancel this download?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('download-remove-confirm')));
    await tester.pumpAndSettle();
    expect(store.byId(paused.id), isNull);
    expect(find.byKey(const Key('downloads-empty')), findsOneWidget);
    // The toast goes by itself.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('the path of a saved video can be copied, and nothing is '
      'opened', (tester) async {
    final saved = store.add(_film('Enemy', size: _gb), root: _root)!;
    store.finish(saved.id, size: _gb);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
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
    await boot(tester);

    await tester.tap(find.byKey(Key('download-path-${saved.id}')));
    await tester.pumpAndSettle();
    expect(copied, r'D:\Films\Enemy (2020)\Enemy.mkv');
    expect(toast(tester), 'Path copied.');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('a name from a server is drawn as plain text', (tester) async {
    final odd = store.add(
      const DownloadRequest(
        url: 'http://10.0.0.1/films/a.mkv',
        serverName: 'a.mkv',
        title: '<b>Bold</b> & co',
        label: '<b>Bold</b> & co',
      ),
      root: _root,
    )!;
    store.pause(odd.id);
    await boot(tester);
    expect(find.text('<b>Bold</b> & co'), findsOneWidget);
  });

  testWidgets('the pill in the title bar opens the page', (tester) async {
    store.add(_film('Arrival', size: _gb), root: _root);
    await boot(tester, place: null);
    expect(find.byType(DownloadsScreen), findsNothing);

    final pill = find.byKey(const Key('shell-downloads'));
    expect(pill, findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('shell-downloads-label'))).data,
      'Downloading · 0%',
    );
    await tester.tap(pill);
    await tester.pumpAndSettle();
    expect(find.byType(DownloadsScreen), findsOneWidget);
    expect(find.byType(EmptyState), findsNothing);
  });

  group('Settings', () {
    Future<void> openSettings(
      WidgetTester tester, {
      String? folder = _root,
      Future<String?> Function()? pickFolder,
    }) async {
      await boot(
        tester,
        place: 'settings',
        folder: folder,
        pickFolder: pickFolder,
      );
      await tester.ensureVisible(
        find.byKey(const Key('set-downloads-folder'), skipOffstage: false),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('says where downloads go, and takes another folder', (
      tester,
    ) async {
      var asked = 0;
      await openSettings(
        tester,
        pickFolder: () async {
          asked++;
          return r'E:\Offline';
        },
      );
      expect(find.textContaining(r'New downloads go to D:\Films.'), findsOne);
      // The default is in use: there is nothing to go back to.
      expect(find.byKey(const Key('set-downloads-default')), findsNothing);

      await tester.tap(find.byKey(const Key('set-downloads-choose')));
      await tester.pumpAndSettle();
      expect(asked, 1);
      expect(settings.getString(DownloadController.folderKey), r'E:\Offline');
      expect(find.textContaining(r'New downloads go to E:\Offline.'), findsOne);

      await tester.tap(find.byKey(const Key('set-downloads-default')));
      await tester.pumpAndSettle();
      expect(settings.getString(DownloadController.folderKey), isNull);
      expect(find.textContaining(r'New downloads go to D:\Films.'), findsOne);
    });

    testWidgets('a picker that picks nothing changes nothing', (tester) async {
      await openSettings(tester, folder: null);
      expect(find.textContaining('No folder is known yet.'), findsOne);
      await tester.tap(find.byKey(const Key('set-downloads-choose')));
      await tester.pumpAndSettle();
      expect(settings.getString(DownloadController.folderKey), isNull);
    });

    testWidgets('how many run at once is one to three', (tester) async {
      await openSettings(tester);
      final value = find.byKey(const Key('set-downloads-at-once-value'));
      final less = find.byKey(const Key('set-downloads-at-once-less'));
      final more = find.byKey(const Key('set-downloads-at-once-more'));
      await tester.ensureVisible(value);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(value).data, '2');

      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(value).data, '3');
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(value).data, '3');
      expect(settings.getInt(DownloadController.atOnceKey), 3);

      for (var i = 0; i < 3; i++) {
        await tester.tap(less);
        await tester.pumpAndSettle();
      }
      expect(tester.widget<Text>(value).data, '1');
      expect(settings.getInt(DownloadController.atOnceKey), 1);
    });
  });
}
