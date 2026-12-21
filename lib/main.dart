import 'dart:async';
import 'dart:io';

import 'package:dhara/app.dart';
import 'package:dhara/core/app_info.dart';
import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/core/db/library_isolate.dart';
import 'package:dhara/core/images/image_store.dart';
import 'package:dhara/core/secrets/secret_store.dart';
import 'package:dhara/core/secrets/windows_credential_store.dart';
import 'package:dhara/core/settings/key_value_store.dart';
import 'package:dhara/core/settings/settings_controller.dart';
import 'package:dhara/core/window/native_window.dart';
import 'package:dhara/core/window/window_controller.dart';
import 'package:dhara/features/browse/browse_controller.dart';
import 'package:dhara/features/downloads/download_controller.dart';
import 'package:dhara/features/google/google_account.dart';
import 'package:dhara/features/history/history_controller.dart';
import 'package:dhara/features/home/home_controller.dart';
import 'package:dhara/features/indexer/index_controller.dart';
import 'package:dhara/features/metadata/anime_controller.dart';
import 'package:dhara/features/metadata/episodes_controller.dart';
import 'package:dhara/features/metadata/film_details_controller.dart';
import 'package:dhara/features/metadata/match_controller.dart';
import 'package:dhara/features/metadata/review_controller.dart';
import 'package:dhara/features/metadata/titles_controller.dart';
import 'package:dhara/features/metadata/tmdb_key.dart';
import 'package:dhara/features/my_list/my_list_controller.dart';
import 'package:dhara/features/playback/copy_probe.dart';
import 'package:dhara/features/playback/media_sessions.dart';
import 'package:dhara/features/player/resume_store.dart';
import 'package:dhara/features/snapshot/first_start_controller.dart';
import 'package:dhara/features/snapshot/snapshot_controller.dart';
import 'package:dhara/features/snapshot/snapshot_fetcher.dart';
import 'package:dhara/features/snapshot/snapshot_reader.dart';
import 'package:dhara/features/sources/device_id.dart';
import 'package:dhara/features/sources/source.dart';
import 'package:dhara/features/sources/source_list.dart';
import 'package:dhara/features/sources/source_store.dart';
import 'package:dhara/features/sources/source_test_controller.dart';
import 'package:dhara/features/sources/source_tester.dart';
import 'package:dhara/features/sources/starter_sources.dart';
import 'package:dhara/features/sync/sync_controller.dart';
import 'package:dhara/features/update/installer_fetcher.dart';
import 'package:dhara/features/update/installer_launcher.dart';
import 'package:dhara/features/update/update_checker.dart';
import 'package:dhara/features/update/update_controller.dart';
import 'package:dhara/features/update/update_notice.dart';
import 'package:dhara/features/update/update_signature.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Loads the bundled libmpv; no external player install is needed.
  MediaKit.ensureInitialized(libmpv: _bundledLibmpv());
  // On Windows the app draws its own title bar. Asked for before the first
  // frame, so the window never shows with the system's one. Elsewhere, and if
  // this fails, the system's title bar stays and the app draws none.
  final window = NativeWindowController();
  if (Platform.isWindows) await window.useCustomFrame();
  final folder = await _appDataPath();
  final (store, sources, (library, libraryNotice, librarySaved)) = await (
    _openSettingsStore(),
    _openSourceStore(folder),
    _openLibrary(folder),
  ).wait;
  // A snapshot whose reading was cut off is taken out before anything
  // else looks at the library.
  try {
    await library.run(removeCutOffSnapshot, null);
  } on LibraryWorkException {
    // No library in this run.
  }
  final deviceId = loadOrCreateDeviceId(store);
  final sourceTests = SourceTestController(
    store: sources,
    tester: SourceTester(deviceId: deviceId),
  );
  final index = IndexController(
    library: library,
    sources: sources,
    deviceId: deviceId,
    startupNotice: libraryNotice,
  );
  // Reads the names of the indexed videos whenever the index has changed;
  // the first time is when the index is loaded below.
  final titles = TitlesController(library: library, index: index);
  // The TMDB key lives in the secure storage of the system. Other systems
  // than Windows have none the app can use yet: there it lasts for this run.
  // A production build that was made with a key carries it instead, and
  // neither reads nor writes the storage.
  final tmdbKey = TmdbKeyController(
    !_devTools && tmdbKeyKindOf(_builtInTmdbKey) != null
        ? const BuiltInSecretStore(
            TmdbKeyController.secretName,
            _builtInTmdbKey,
          )
        : _secretStore(),
  );
  unawaited(tmdbKey.load());
  // Looks titles up on TMDB. A development build does so the first time
  // when asked, later by itself for what crawls add; a production build
  // always by itself.
  final match = MatchController(
    library: library,
    titles: titles,
    tmdbKey: tmdbKey,
    startsByItself: !_devTools,
  );
  // Fetches the episodes of matched shows whenever titles were matched; it
  // lives as long as the controller it listens to.
  EpisodesController(library: library, match: match, tmdbKey: tmdbKey);
  final review = ReviewController(
    library: library,
    titles: titles,
    match: match,
    tmdbKey: tmdbKey,
  );
  // What Home shows is read now, from what the last run left, and again
  // whenever the library changes.
  final home = HomeController(library: library, titles: titles, match: match);
  unawaited(home.refresh());
  // Reads TMDB's page of each matched film (genres, length, people) once,
  // in the background; Home is read again when a run of that ends.
  final filmDetails = FilmDetailsController(
    library: library,
    match: match,
    tmdbKey: tmdbKey,
  );
  filmDetails.addListener(() {
    if (!filmDetails.isFetching && filmDetails.filmsDone > 0) {
      unawaited(home.refresh());
    }
  });
  // A production build makes itself ready the first time it starts: it
  // fetches the library and finds the servers that answer.
  final firstStart = _devTools
      ? null
      : FirstStartController(
          library: library,
          settings: store,
          sources: sourceTests,
          index: index,
          titles: titles,
          home: home,
          fetcher: switch (snapshotUrlFrom(_snapshotUrl)) {
            final url? => SnapshotFetcher(url),
            null => null,
          },
          folder: folder == null ? null : Directory(folder),
          // The installer may have brought a snapshot along.
          bundled: Platform.isWindows
              ? File(_besideProgram('data', 'library.snapshot.gz'))
              : null,
        );
  // Only a production build asks whether a newer version exists, and only
  // if it was built with the address to ask and the key to check with.
  final updates = _devTools ? null : _updateController(store, folder);
  final myList = MyListController(library: library);
  unawaited(myList.load());
  // Posters are kept next to the settings; without a data folder they are
  // not shown.
  final images = RemoteImageStore(
    folder: folder == null
        ? null
        : Directory('$folder${Platform.pathSeparator}images'),
  );
  // Positions go to the database only if it is the one on disk; with a
  // stand-in for this run they stay in the settings file, where they were.
  final resumeStore = ResumeStore(librarySaved ? library : null);
  await resumeStore.load(legacy: store);
  final history = HistoryController(
    library: library,
    titles: titles,
    resume: resumeStore,
    home: home,
  );
  // My List and the history are kept the same on the user's PCs if they
  // name a folder for it; until then this does nothing. After a merge,
  // what the app holds of them in memory is read again.
  final sync = SyncController(
    library: library,
    settings: store,
    sources: sources,
    onMerged: () async {
      await resumeStore.reload();
      await Future.wait([history.load(), myList.load(), home.refresh()]);
    },
  );
  // A title put on My List or taken off, a video taken out of the
  // history: the other PCs hear of it soon, not only at the next round.
  myList.addListener(sync.soon);
  history.addListener(sync.soon);
  // The sync can also go through the user's Google Drive, once they have
  // signed in to it in Settings; until then Google is never contacted. A
  // development build signs in as the client the user typed there, which
  // is kept in the secure storage like the sign-in. A production build
  // signs in as the client it was made with, and keeps the sign-in alone
  // there; one made without a client cannot sign in, and shows nothing
  // of it.
  final builtInGoogle = _devTools
      ? null
      : GoogleAccountController.appOf(_builtInGoogleId, _builtInGoogleSecret);
  final google = _devTools || builtInGoogle != null
      ? GoogleAccountController(
          secrets: _secretStore(),
          sync: sync,
          builtIn: builtInGoogle,
        )
      : null;
  unawaited(google?.load());
  // What a media server wants to be asked with: one for playing and
  // for downloading.
  final mediaSessions = MediaSessions(
    deviceId: deviceId,
    sources: sourceTests.store,
  );
  // Videos saved to the disk on the user's click. Nothing is fetched
  // until then, and only while the app is open.
  final downloads = DownloadController(
    library: library,
    sources: sourceTests.store,
    settings: store,
    sessions: mediaSessions,
    defaultFolder: await _downloadsFolder(folder),
  );
  runApp(
    WindowScope(
      controller: window,
      child: DharaApp(
        devTools: _devTools,
        settings: SettingsController(store),
        resumeStore: resumeStore,
        sourceTests: sourceTests,
        index: index,
        titles: titles,
        tmdbKey: tmdbKey,
        match: match,
        review: review,
        // AniList is asked when its screen is opened, not at start-up.
        anime: AnimeController(library: library),
        home: home,
        myList: myList,
        // Asked when Search is first used; follows Home after that.
        browse: BrowseController(library: library, titles: titles, home: home),
        history: history,
        filmDetails: filmDetails,
        firstStart: firstStart,
        updates: updates,
        sync: sync,
        google: google,
        downloads: downloads,
        // The page that writes the library out, and reads one in for a
        // try, is a development build's.
        snapshots: _devTools
            ? LibrarySnapshotController(
                library: library,
                index: index,
                titles: titles,
                match: match,
              )
            : null,
        images: images,
        mediaSessions: mediaSessions,
        // A live ping may go to the configured sources, and nowhere else
        // (looked up each time: the list can change).
        newCopyProber: () => CopyProber(
          isAllowedHost: (host) => sourceTests.store.sources.any(
            (source) => source.baseUrls.any((url) => url.host == host),
          ),
        ),
      ),
    ),
  );
  final madeReady = firstStart?.start();
  // Once a day at most, and not before the app has settled.
  updates?.start();
  sync.start();
  // What was on its way when the app was closed goes on.
  unawaited(downloads.load());
  // Notice enabled servers that died since they were last tested.
  unawaited(sourceTests.retestEnabledIfStale());
  unawaited(_keepIndexFresh(index, madeReady));
  // Once the app has settled, keeps the folder of posters within its limit.
  unawaited(
    Future<void>.delayed(
      const Duration(seconds: 40),
    ).then((_) => images.trim()),
  );
}

/// The `libmpv-2.dll` that lies beside the program, by its full path.
///
/// Left to look for itself, media_kit would first load whatever library the
/// `LIBMPV_LIBRARY_PATH` environment variable names, and after that search
/// by name alone. Named in full, the player is the file the installer put
/// there and no other. Systems other than Windows keep media_kit's search.
String? _bundledLibmpv() {
  if (!Platform.isWindows) return null;
  final folder = File(Platform.resolvedExecutable).parent.path;
  return '$folder${Platform.pathSeparator}libmpv-2.dll';
}

/// The full path of what lies in the folder [folder] beside the program
/// under the name [name]: what the installer put there, and nothing a
/// server or a setting can name.
String _besideProgram(String folder, String name) {
  final separator = Platform.pathSeparator;
  final program = File(Platform.resolvedExecutable).parent.path;
  return '$program$separator$folder$separator$name';
}

/// What asks whether a newer version of the app exists; `null` unless this
/// build was given both an address to ask (`DHARA_UPDATE_URL`) and the
/// public half of the key the answer has to be signed with
/// (`DHARA_UPDATE_KEY`). The check is Windows' own, so it is only made
/// there. An installer it fetches, on the user's click, is kept in
/// `update` in the data [folder] until it is started, and comes from the
/// host that is asked.
UpdateController? _updateController(KeyValueStore settings, String? folder) {
  if (!Platform.isWindows) return null;
  final url = updateUrlFrom(_updateUrl);
  final key = UpdateKey.from(_updateKey);
  final current = AppVersion.parse(dharaVersion);
  if (url == null || key == null || current == null) return null;
  return UpdateController(
    checker: UpdateChecker(url, signed: key.signed),
    settings: settings,
    current: current,
    installers: folder == null
        ? null
        : InstallerFetcher(
            folder: Directory('$folder${Platform.pathSeparator}update'),
            host: url.host,
          ),
    launcher: const InstallerLauncher(),
  );
}

/// Reads the size of the index, then, once the app has settled, brings an
/// index up to date that is more than a day old.
///
/// A development build does that once, as it starts; its Library index
/// page does the rest. A production build has no such page: once its first
/// start has made it ready ([madeReady]), it looks every hour whether the
/// index has grown stale, for as long as it runs.
Future<void> _keepIndexFresh(
  IndexController index,
  Future<void>? madeReady,
) async {
  await index.load();
  await madeReady;
  await Future<void>.delayed(const Duration(seconds: 15));
  if (madeReady == null) {
    await index.updateIfStale();
  } else {
    index.keepFresh();
  }
}

/// Opens the on-disk settings. If that fails (unreadable profile folder,
/// broken file) the app still starts, with defaults that last for this run.
Future<KeyValueStore> _openSettingsStore() async {
  // A development build with its own data folder keeps its hands off the
  // real settings too.
  if (_dataFolderOverride.isNotEmpty) return MemoryKeyValueStore();
  try {
    return await SharedPrefsStore.open();
  } on Exception {
    return MemoryKeyValueStore();
  }
}

/// The starter list with the user's saved changes on top. The changes live
/// in `sources.json`, next to the settings file.
Future<SourceStore> _openSourceStore(String? folder) async {
  final store = SourceStore(
    starter: await _loadStarterSources(),
    // Without a data folder, changes last for this run only.
    file: folder == null
        ? null
        : File('$folder${Platform.pathSeparator}sources.json'),
  );
  await store.load();
  return store;
}

Future<List<Source>> _loadStarterSources() async {
  try {
    return await loadStarterSources(rootBundle);
  } on SourceFormatException {
    // A broken bundled list (tests guard against it) must not stop the app;
    // sources can still be added or imported by hand.
    return const [];
  }
}

/// The library database (`library.db`, next to the settings file) in its
/// background isolate, what the user should know about it, if anything, and
/// whether it is saved.
///
/// The app always gets a library and this never throws: if the file cannot
/// be used, the library lasts for this run only, and if no database can be
/// started at all, it is one that does nothing.
Future<(LibraryWorker, String?, bool)> _openLibrary(String? folder) async {
  String notice;
  if (folder == null) {
    notice =
        "The app's data folder was not found, so the index is kept "
        'for this run only.';
  } else {
    try {
      final library = await LibraryIsolate.spawn(
        path: '$folder${Platform.pathSeparator}library.db',
      );
      return (
        library,
        library.replacedDamagedFile
            ? 'The index file was damaged, so a new index was started. The '
                  'old file was kept as library.db.bad.'
            : null,
        true,
      );
    } on LibraryDbException catch (error) {
      notice = error.problem == LibraryDbProblem.newerVersion
          ? 'The index file was made by a newer version of Dhara and was '
                'left alone. This run uses an empty index that is not saved.'
          : 'The index file could not be opened. This run uses an empty '
                'index that is not saved.';
    } on LibraryWorkException {
      notice =
          'The index file could not be opened. This run uses an empty '
          'index that is not saved.';
    }
  }
  try {
    return (await LibraryIsolate.spawn(), notice, false);
  } on Exception {
    // Not even in memory: SQLite itself did not start.
    return (
      const NoLibrary(),
      'The library database could not be started, so there is no index '
          'and no search in this run. Playing a pasted URL still works.',
      false,
    );
  }
}

/// For development only: another folder for the app's data, so that a test
/// build never touches the real library. Set when building, with
/// `--dart-define=DHARA_DATA_DIR=<folder>`; a build made without it has no
/// way to move its data. Such a build also keeps its settings in memory and
/// neither reads nor writes the TMDB key in Windows Credential Manager.
const _dataFolderOverride = String.fromEnvironment('DHARA_DATA_DIR');

/// Where this copy keeps secrets it is given while it runs: the secure
/// storage of the system. Other systems than Windows have none the app can
/// use yet, and a copy with a data folder of its own (a test) is kept out
/// of the user's: there they last for this run.
SecretStore _secretStore() => Platform.isWindows && _dataFolderOverride.isEmpty
    ? const WindowsCredentialStore()
    : MemorySecretStore();

/// Where a production build fetches its library snapshot from the first
/// time it starts: an https address, given when building with
/// `--dart-define=DHARA_SNAPSHOT_URL=<address>` (`tool/package.ps1
/// -SnapshotUrl`). A build made without it fetches nothing.
const _snapshotUrl = String.fromEnvironment('DHARA_SNAPSHOT_URL');

/// The TMDB key a production build carries, given when building with
/// `tool/package.ps1 -TmdbKeyFile` from a file outside the repository
/// (`DHARA_TMDB_KEY`). It is part of the program, so whoever has the
/// program can read it out; it is never shown, logged or written anywhere
/// by the app. Empty in a build made without it, and never used by a
/// development build, which keeps the user's own key in the secure storage
/// of the system.
const _builtInTmdbKey = String.fromEnvironment('DHARA_TMDB_KEY');

/// The Google client a production build signs in as, for the sync through
/// Drive: the id and the secret of the OAuth client of the Google Cloud
/// project of whoever made the build, given when building with
/// `tool/package.ps1 -GoogleClientFile` from a file outside the repository
/// (`DHARA_GOOGLE_CLIENT_ID`, `DHARA_GOOGLE_CLIENT_SECRET`). Like the TMDB
/// key they are part of the program, so whoever has the program can read
/// them out; they are never shown, logged or written anywhere by the app.
/// They say which app asks, not who the user is: what the user's sign-in
/// gave is kept in the secure storage of the system. Empty in a build
/// made without them, and never used by a development build.
const _builtInGoogleId = String.fromEnvironment('DHARA_GOOGLE_CLIENT_ID');
const _builtInGoogleSecret = String.fromEnvironment(
  'DHARA_GOOGLE_CLIENT_SECRET',
);

/// Where a production build asks whether a newer version exists: an https
/// address, given when building with `tool/package.ps1 -UpdateUrl`
/// (`DHARA_UPDATE_URL`). A build made without it never asks.
const _updateUrl = String.fromEnvironment('DHARA_UPDATE_URL');

/// The public half of the key updates are signed with, given when building
/// with `tool/package.ps1 -UpdateKeyFile` (`DHARA_UPDATE_KEY`). It is no
/// secret: it can say whether a signature fits, not make one. A build made
/// without it believes no update notice, and so asks for none.
const _updateKey = String.fromEnvironment('DHARA_UPDATE_KEY');

/// Whether this is a development build, which has the tools for working on
/// the library (Titles and matching, Library index, the TMDB key): every
/// build but a release, and a release made with
/// `--dart-define=DHARA_DEV=true` (`tool/package.ps1 -Dev`). A release
/// without it is a production build, which has none of them.
const _devTools = bool.fromEnvironment(
  'DHARA_DEV',
  defaultValue: !kReleaseMode,
);

/// Where downloads go unless the user names another folder: a folder of
/// the app's own in the user's Downloads folder, or `null` if that
/// cannot be found. A copy that keeps its data in a folder it was given
/// ([_dataFolderOverride]) keeps its downloads there too, and never
/// writes into the user's.
Future<String?> _downloadsFolder(String? dataFolder) async {
  if (_dataFolderOverride.isNotEmpty) {
    return dataFolder == null
        ? null
        : '$dataFolder${Platform.pathSeparator}downloads';
  }
  try {
    final system = await PathProviderPlatform.instance.getDownloadsPath();
    return system == null || system.isEmpty
        ? null
        : '$system${Platform.pathSeparator}Dhara';
  } on Exception {
    return null;
  }
}

/// The per-user application data folder (on Windows
/// `%APPDATA%\com.dhara\dhara`), or `null` if it cannot be found.
///
/// Asked through the platform interface that `shared_preferences` already
/// brings along for Windows and Linux; the `path_provider` front package
/// would add a dozen packages for platforms this app does not target.
Future<String?> _appDataPath() async {
  if (_dataFolderOverride.isNotEmpty) {
    try {
      return (await Directory(
        _dataFolderOverride,
      ).create(recursive: true)).path;
    } on FileSystemException {
      return null;
    }
  }
  try {
    return await PathProviderPlatform.instance.getApplicationSupportPath();
  } on Exception {
    return null;
  }
}
