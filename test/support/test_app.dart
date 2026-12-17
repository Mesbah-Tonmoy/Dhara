import 'package:dhara/app.dart';
import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/core/db/library_isolate.dart';
import 'package:dhara/core/images/image_store.dart';
import 'package:dhara/core/secrets/secret_store.dart';
import 'package:dhara/core/settings/key_value_store.dart';
import 'package:dhara/core/settings/settings_controller.dart';
import 'package:dhara/core/window/window_controller.dart';
import 'package:dhara/features/browse/browse_controller.dart';
import 'package:dhara/features/downloads/download_controller.dart';
import 'package:dhara/features/google/google_account.dart';
import 'package:dhara/features/history/history_controller.dart';
import 'package:dhara/features/home/home_controller.dart';
import 'package:dhara/features/indexer/index_controller.dart';
import 'package:dhara/features/metadata/anime_controller.dart';
import 'package:dhara/features/metadata/match_controller.dart';
import 'package:dhara/features/metadata/review_controller.dart';
import 'package:dhara/features/metadata/titles_controller.dart';
import 'package:dhara/features/metadata/tmdb_key.dart';
import 'package:dhara/features/my_list/my_list_controller.dart';
import 'package:dhara/features/playback/copy_probe.dart';
import 'package:dhara/features/player/resume_store.dart';
import 'package:dhara/features/snapshot/first_start_controller.dart';
import 'package:dhara/features/sources/source.dart';
import 'package:dhara/features/sources/source_store.dart';
import 'package:dhara/features/sources/source_test_controller.dart';
import 'package:dhara/features/sources/source_tester.dart';
import 'package:dhara/features/sync/sync_controller.dart';
import 'package:dhara/features/update/update_controller.dart';
import 'package:flutter/widgets.dart';

/// The whole app on an empty library kept in memory: no files, no network,
/// no native player.
///
/// [sources] are the servers it knows; [window] stands in for the app's
/// window, as `main` provides it; [db] is the library to start with, if
/// not an empty one; [images] is where pictures come from, if they are to
/// be shown; [settings] is where the settings are kept, if a test wants to
/// look; [newCopyProber] makes what copies are pinged with, if they are to
/// be. It is a development build, which has every page; without [devTools]
/// it is a production build, whose first start is [firstStart] if it is to
/// have one, and which asks for updates with [updates] if it is to.
/// [sync] is what syncs with a folder; without it, one that has no folder
/// and whose folder picker picks nothing. [google] is what signs in to
/// Google; without it, the app cannot. [newDownloads] makes the queue
/// of downloads; without it, one that knows no folder to save to, so
/// that nothing is ever fetched.
({Widget app, SourceStore sources}) testApp({
  List<Source> sources = const [],
  WindowController? window,
  LibraryDb? db,
  RemoteImageStore? images,
  KeyValueStore? settings,
  CopyProber Function()? newCopyProber,
  bool devTools = true,
  FirstStartController? firstStart,
  UpdateController? updates,
  SyncController? sync,
  GoogleAccountController? google,
  DownloadController Function(LibraryWorker library, SourceStore sources)?
  newDownloads,
}) {
  final store = SourceStore(starter: sources);
  final library = LocalLibrary(db ?? LibraryDb.inMemory());
  final index = IndexController(
    library: library,
    sources: store,
    deviceId: 'dhara-test',
  );
  final titles = TitlesController(library: library, index: index);
  final tmdbKey = TmdbKeyController(MemorySecretStore());
  final match = MatchController(
    library: library,
    titles: titles,
    tmdbKey: tmdbKey,
  );
  final home = HomeController(library: library, titles: titles, match: match);
  final resume = ResumeStore();
  final Widget app = DharaApp(
    settings: SettingsController(settings ?? MemoryKeyValueStore()),
    resumeStore: resume,
    history: HistoryController(
      library: library,
      titles: titles,
      resume: resume,
      home: home,
    ),
    sourceTests: SourceTestController(
      store: store,
      tester: SourceTester(deviceId: 'dhara-test'),
    ),
    index: index,
    titles: titles,
    tmdbKey: tmdbKey,
    match: match,
    review: ReviewController(
      library: library,
      titles: titles,
      match: match,
      tmdbKey: tmdbKey,
    ),
    anime: AnimeController(library: library),
    home: home,
    browse: BrowseController(library: library, titles: titles, home: home),
    // Read as the app starts, like `main` does.
    myList: MyListController(library: library)..load().ignore(),
    images: images,
    newCopyProber: newCopyProber,
    devTools: devTools,
    firstStart: firstStart,
    updates: updates,
    sync:
        sync ??
        SyncController(
          library: library,
          settings: MemoryKeyValueStore(),
          sources: store,
          pickFolder: () async => null,
        ),
    google: google,
    downloads:
        newDownloads?.call(library, store) ??
        DownloadController(
          library: library,
          sources: store,
          settings: MemoryKeyValueStore(),
          pickFolder: () async => null,
        ),
  );
  return (
    app: window == null ? app : WindowScope(controller: window, child: app),
    sources: store,
  );
}

Source testSource(String id) => Source(
  id: id,
  name: 'Server $id',
  type: SourceType.h5ai,
  category: SourceCategory.movies,
  baseUrls: [Uri.parse('http://10.0.0.1/$id/')],
);

/// A window that only notes what was asked of it.
class FakeWindow extends WindowController {
  FakeWindow({
    this.hasCustomFrame = true,
    this.isMaximized = false,
    this.isFullscreen = false,
  });

  @override
  bool hasCustomFrame;
  @override
  bool isMaximized;
  @override
  bool isFullscreen;

  /// Everything asked of the window, in order.
  final calls = <String>[];

  void change({bool? maximized, bool? fullscreen, bool? customFrame}) {
    isMaximized = maximized ?? isMaximized;
    isFullscreen = fullscreen ?? isFullscreen;
    hasCustomFrame = customFrame ?? hasCustomFrame;
    notifyListeners();
  }

  @override
  void startDrag() => calls.add('drag');

  @override
  void startResize(WindowEdge edge) => calls.add('resize ${edge.name}');

  @override
  void minimize() => calls.add('minimize');

  @override
  void toggleMaximize() {
    calls.add('toggleMaximize');
    change(maximized: !isMaximized);
  }

  @override
  void close() => calls.add('close');
}
