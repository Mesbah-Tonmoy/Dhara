import 'dart:async';

import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/core/settings/key_value_store.dart';
import 'package:dhara/features/details/ui/details_screen.dart';
import 'package:dhara/features/downloads/download_controller.dart';
import 'package:dhara/features/downloads/download_store.dart';
import 'package:dhara/features/downloads/ui/download_button.dart';
import 'package:dhara/features/downloads/ui/downloads_screen.dart';
import 'package:dhara/features/sources/source.dart';
import 'package:dhara/shell/nav_rail.dart';
import 'package:dhara/shell/shell_controller.dart';
import 'package:dhara/widgets/buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_app.dart';
import '../held_fetches.dart';

const _root = r'D:\Films';
const _mb = 1024 * 1024;

Source _server(String id) => Source(
  id: id,
  name: 'Server $id',
  type: SourceType.h5ai,
  category: SourceCategory.mixed,
  baseUrls: [Uri.parse('http://10.0.0.1/$id/')],
);

/// "Vivarium" (title 1): a copy on each of the servers "a" and "b" (files
/// 1 and 2, the second with two subtitle files) and a trailer (file 3). A
/// show, "The Bay" (title 9), with two episodes (files 4 and 5). "Odd"
/// (title 4), whose one file has no video's name (file 6).
LibraryDb _library() {
  final library = LibraryDb.inMemory();
  final db = library.db;
  for (final (index, id) in ['a', 'b'].indexed) {
    db
      ..execute('INSERT INTO sources (id, source_id) VALUES (?, ?)', [
        index + 1,
        id,
      ])
      ..execute(
        'INSERT INTO folders (id, source, url, path, depth) '
        'VALUES (?, ?, ?, ?, 0)',
        [index + 1, index + 1, 'http://10.0.0.1/$id/', 'All'],
      );
  }
  void title(int id, int kind, String name, int year) => db.execute(
    'INSERT INTO titles (id, kind, name, year, tmdb_id, match_state, '
    'rating, votes, genres, language, original_name, overview, runtime, '
    "added_at) VALUES (?, ?, ?, ?, ?, 1, 6.1, 100, 'Thriller', 'en', ?, ?, "
    '98, 0)',
    [id, kind, name, year, id, name, 'About $name.'],
  );
  var files = 0;
  void file(
    int title,
    int folder,
    String name, {
    int? height,
    int? size,
    int? season,
    int? episode,
    int? extra,
  }) {
    files++;
    db
      ..execute(
        'INSERT INTO files (id, folder, name, url, size, added_at) '
        'VALUES (?, ?, ?, ?, ?, 0)',
        [files, folder, name, 'http://10.0.0.1/f/$name', size],
      )
      ..execute(
        'INSERT INTO file_meta (file, parser, kind, title, season, episode, '
        "extra, height, codec) VALUES (?, 1, ?, ?, ?, ?, ?, ?, 'hevc')",
        [
          files,
          if (season == null) 0 else 1,
          title,
          season,
          episode,
          extra,
          height,
        ],
      );
  }

  title(1, 0, 'Vivarium', 2019);
  file(1, 1, 'vivarium.720p.mkv', height: 720, size: 800 * _mb);
  file(1, 2, 'vivarium.2160p.mkv', height: 2160, size: 9000 * _mb);
  file(1, 2, 'vivarium.trailer.mkv', height: 1080, extra: 1);
  title(9, 1, 'The Bay', 2019);
  file(9, 1, 'bay.s01e01.mkv', height: 720, season: 1, episode: 1);
  file(9, 1, 'bay.s01e02.mkv', height: 720, season: 1, episode: 2);
  title(4, 0, 'Odd', 2001);
  file(4, 1, 'odd', height: 720);
  for (final file in [1, 2]) {
    final video = file == 1 ? 'vivarium.720p' : 'vivarium.2160p';
    for (final language in ['en', 'bn']) {
      db.execute('INSERT INTO subtitles (file, name, url) VALUES (?, ?, ?)', [
        file,
        '$video.$language.srt',
        'http://10.0.0.1/f/$video.$language.srt',
      ]);
    }
  }
  return library;
}

void main() {
  late LibraryDb db;
  late DownloadStore store;
  late HeldFetches library;
  DownloadController? controller;

  setUp(() {
    db = _library();
    store = DownloadStore(db);
    library = HeldFetches(db);
    controller = null;
  });

  /// The app with both servers switched on, showing the page of title
  /// [id].
  Future<void> open(
    WidgetTester tester, {
    int id = 1,
    String? folder = _root,
  }) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (:app, :sources) = testApp(
      db: db,
      sources: [_server('a'), _server('b')],
      newDownloads: (_, sources) => controller = DownloadController(
        library: library,
        sources: sources,
        settings: MemoryKeyValueStore(),
        defaultFolder: folder,
        pickFolder: () async => null,
      ),
    );
    await sources.setEnabled(['a', 'b'], enabled: true);
    await tester.pumpWidget(app);
    addTearDown(() => controller?.dispose());
    unawaited(controller!.load());
    await tester.pumpAndSettle();
    final shell = ShellScope.read(tester.element(find.byType(NavRail)));
    shell.navigatorKey.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => DetailsScreen(titleId: id)),
    );
    await tester.pumpAndSettle();
  }

  /// The button that is drawn at [key], if one is.
  Finder button(String key) => find.descendant(
    of: find.byKey(Key(key)),
    matching: find.byWidgetPredicate(
      (widget) => widget is DharaButton || widget is DharaIconButton,
    ),
  );

  /// What the button with [key] says.
  String says(WidgetTester tester, String key) {
    final inside = find.descendant(
      of: find.byKey(Key(key)),
      matching: find.byWidgetPredicate(
        (widget) => widget is DharaButton || widget is DharaIconButton,
      ),
    );
    return switch (tester.widget(inside)) {
      final DharaButton button => button.label!,
      final DharaIconButton button => button.label,
      _ => '',
    };
  }

  String toast(WidgetTester tester) => tester
      .widget<Text>(
        find.descendant(
          of: find.byKey(const Key('toast')),
          matching: find.byType(Text),
        ),
      )
      .textSpan!
      .toPlainText();

  Future<void> tap(WidgetTester tester, String key) async {
    final target = find.byKey(Key(key));
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  /// Lets a message go, so that no timer is left when the test ends.
  Future<void> letToastGo(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  }

  testWidgets('a film is saved from its page, with its subtitle files', (
    tester,
  ) async {
    await open(tester);
    expect(says(tester, 'details-download'), 'Download');
    // Every copy can be saved from its line; a trailer cannot.
    expect(says(tester, 'download-copy-1'), 'Download');
    expect(says(tester, 'download-copy-2'), 'Download');
    expect(button('download-copy-3'), findsNothing);

    // The film has two copies: which one is asked, the one Play would
    // take first.
    final best = tester
        .widget<DownloadButton>(find.byKey(const Key('details-download')))
        .copy;
    await tap(tester, 'details-download');
    expect(find.byKey(const Key('download-choice')), findsOneWidget);
    expect(store.all(), isEmpty);
    expect(find.textContaining('Vivarium (2019) · 2 copies'), findsOneWidget);
    final first = tester.getTopLeft(
      find.byKey(Key('download-choice-${best.fileId}')),
    );
    final second = tester.getTopLeft(
      find.byKey(Key('download-choice-${best.fileId == 1 ? 2 : 1}')),
    );
    expect(first.dy, lessThan(second.dy));
    expect(
      find.descendant(
        of: find.byKey(Key('download-choice-${best.fileId}')),
        matching: find.text('BEST'),
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('download-choice-size-1'))).data,
      '800 MB',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('download-choice-size-2'))).data,
      '8.8 GB',
    );

    // The smaller one, on server "a", is picked.
    await tester.tap(find.byKey(const Key('download-choice-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('download-choice')), findsNothing);

    final download = store.byUrl('http://10.0.0.1/f/vivarium.720p.mkv')!;
    expect(store.all(), hasLength(1));
    expect(download.label, 'Vivarium (2019)');
    expect(download.folder, 'Vivarium (2019)');
    expect(download.name, 'vivarium.720p.mkv');
    expect(download.size, 800 * _mb);
    expect(download.height, 720);
    expect(download.root, _root);
    expect(
      [for (final subtitle in download.subtitles) subtitle.name],
      ['vivarium.720p.en.srt', 'vivarium.720p.bn.srt'],
    );
    expect(library.held.keys, [download.id]);
    expect(toast(tester), 'Vivarium (2019) is being downloaded from Server a.');

    // The page's button and the line of that copy say where it stands;
    // the other copy's line still offers it.
    expect(says(tester, 'details-download'), 'Downloading 0%');
    expect(says(tester, 'download-copy-1'), 'Downloading 0%');
    expect(says(tester, 'download-copy-2'), 'Download');
    await letToastGo(tester);

    // Asked for already: the button leads to Downloads, and adds nothing.
    await tap(tester, 'details-download');
    expect(find.byType(DownloadsScreen), findsOneWidget);
    expect(store.all(), hasLength(1));
  });

  testWidgets('picking no copy saves nothing', (tester) async {
    await open(tester);
    await tap(tester, 'details-download');
    await tester.tap(find.byKey(const Key('download-choice-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('download-choice')), findsNothing);
    expect(store.all(), isEmpty);
    expect(says(tester, 'details-download'), 'Download');
  });

  testWidgets('a line of the list of copies saves that very copy, without '
      'asking', (tester) async {
    await open(tester);
    await tap(tester, 'download-copy-2');
    expect(find.byKey(const Key('download-choice')), findsNothing);
    expect(store.byUrl('http://10.0.0.1/f/vivarium.2160p.mkv'), isNotNull);
    expect(toast(tester), 'Vivarium (2019) is being downloaded from Server b.');
    await letToastGo(tester);
  });

  testWidgets('another copy of a film that is saved is not saved by the '
      'page again', (tester) async {
    // The copy Play would not take was saved from its line.
    await open(tester);
    final best = tester
        .widget<DownloadButton>(find.byKey(const Key('details-download')))
        .copy;
    final other = best.fileId == 1 ? 2 : 1;
    await tap(tester, 'download-copy-$other');
    await letToastGo(tester);
    expect(store.all(), hasLength(1));

    expect(says(tester, 'details-download'), 'Downloading 0%');
    expect(says(tester, 'download-copy-${best.fileId}'), 'Download');
    await tap(tester, 'details-download');
    expect(find.byType(DownloadsScreen), findsOneWidget);
    expect(store.all(), hasLength(1));
  });

  testWidgets('the button says where a download stands', (tester) async {
    DownloadRequest request(String name) => DownloadRequest(
      url: 'http://10.0.0.1/f/$name',
      serverName: name,
      title: 'Vivarium',
      label: 'Vivarium (2019)',
      year: 2019,
      size: 100,
    );
    final saved = store.add(request('vivarium.720p.mkv'), root: _root)!;
    final failed = store.add(request('vivarium.2160p.mkv'), root: _root)!;
    store
      ..finish(saved.id, size: 100)
      ..fail(failed.id, 'Its server refused the file.');
    await open(tester);

    expect(says(tester, 'download-copy-1'), 'Downloaded');
    expect(says(tester, 'download-copy-2'), 'Download failed');
  });

  testWidgets('without a downloads folder nothing is added, and the user is '
      'told', (tester) async {
    await open(tester, folder: null);
    await tap(tester, 'details-download');
    expect(toast(tester), 'Name a downloads folder in Settings first.');
    expect(store.all(), isEmpty);
    expect(says(tester, 'details-download'), 'Download');
    await letToastGo(tester);
  });

  testWidgets('an episode is saved from its line', (tester) async {
    await open(tester, id: 9);
    // A show's page has no button of its own: which episode would it be?
    expect(find.byKey(const Key('details-download')), findsNothing);
    expect(says(tester, 'download-episode-1-1'), 'Download');

    await tap(tester, 'download-episode-1-2');
    final download = store.byUrl('http://10.0.0.1/f/bay.s01e02.mkv')!;
    expect(download.label, 'The Bay · S1 · E2');
    expect(download.folder, 'The Bay (2019)');
    expect((download.season, download.episode), (1, 2));
    expect(
      toast(tester),
      'The Bay · S1 · E2 is being downloaded from Server a.',
    );
    expect(says(tester, 'download-episode-1-2'), 'Downloading');
    expect(says(tester, 'download-episode-1-1'), 'Download');
    await letToastGo(tester);
  });

  testWidgets('in the list of an episode\'s copies each can be saved, and one '
      'that is says where it stands', (tester) async {
    await open(tester, id: 9);
    await tap(tester, 'episode-copies-1-1');
    expect(find.byKey(const Key('copies-sheet')), findsOneWidget);
    expect(says(tester, 'download-copy-4'), 'Download');

    await tap(tester, 'download-copy-4');
    expect(store.byUrl('http://10.0.0.1/f/bay.s01e01.mkv'), isNotNull);
    expect(says(tester, 'download-copy-4'), 'Downloading');
    await letToastGo(tester);

    // The sheet lies above the shell: no page is opened from it.
    await tap(tester, 'download-copy-4');
    expect(find.byKey(const Key('copies-sheet')), findsOneWidget);
    expect(find.byType(DownloadsScreen), findsNothing);
    expect(toast(tester), startsWith('The Bay · S1 · E1 '));
    expect(store.all(), hasLength(1));
    await letToastGo(tester);
  });

  testWidgets('a file whose name is not a video\'s has no button', (
    tester,
  ) async {
    await open(tester, id: 4);
    expect(find.byKey(const Key('details-play')), findsOneWidget);
    expect(button('details-download'), findsNothing);
    expect(button('download-copy-6'), findsNothing);
  });
}
