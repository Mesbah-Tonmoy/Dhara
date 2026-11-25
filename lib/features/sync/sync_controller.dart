import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/core/db/library_isolate.dart';
import 'package:dhara/core/settings/key_value_store.dart';
import 'package:dhara/features/sources/source_store.dart';
import 'package:dhara/features/sync/sync_file.dart';
import 'package:dhara/features/sync/sync_store.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';

/// Why the last sync did not go through.
enum SyncProblem {
  /// The sync folder is not there: the drive is not connected, or the
  /// program that keeps it has not made it yet.
  folderMissing,

  /// This copy's file could not be written into the folder, or the folder
  /// could not be read.
  notWritten,

  /// The library did not take or give what was to be synced.
  libraryFailed,
}

/// Keeps My List and the watch history the same on the user's PCs, through
/// a folder the user names: one that a program of theirs (OneDrive, Google
/// Drive for desktop, another) keeps the same on those PCs.
///
/// A sync reads the files other copies of the app wrote into the folder,
/// merges them into the library (`SyncStore`), and writes this copy's own
/// file there, if what it says has changed. It is done when the app has
/// started, every few minutes after that, a little while after something
/// changed here ([soon]), when the folder is named, and when the user
/// asks. The app contacts nobody for it: it reads and writes
/// files in that one folder, and only files of the name a copy gives its
/// own (`dhara-sync-<device>.json.gz`). Without a folder nothing is
/// written anywhere.
class SyncController extends ChangeNotifier {
  SyncController({
    required LibraryWorker library,
    required KeyValueStore settings,
    required SourceStore sources,
    Future<void> Function()? onMerged,
    Future<String?> Function()? pickFolder,
    DateTime Function() clock = DateTime.now,
  }) : _library = library,
       _settings = settings,
       _sources = sources,
       _onMerged = onMerged,
       _pickFolder = pickFolder ?? getDirectoryPath,
       _clock = clock;

  /// Where the sync folder is kept: a setting of this PC.
  static const folderKey = 'sync.folder';

  /// Where the time of the last sync that went through is kept.
  static const syncedAtKey = 'sync.syncedAt';

  final LibraryWorker _library;
  final KeyValueStore _settings;
  final SourceStore _sources;

  /// Called after a merge changed the library, to read again what the
  /// app keeps in memory of it.
  final Future<void> Function()? _onMerged;
  final Future<String?> Function() _pickFolder;
  final DateTime Function() _clock;

  Future<void>? _syncing;
  Timer? _first;
  Timer? _again;
  Timer? _soon;
  var _applying = false;
  SyncProblem? _problem;
  var _otherCopies = 0;
  var _waiting = 0;
  var _refused = 0;
  var _disposed = false;

  /// The folder that is synced with; `null` if none is named.
  String? get folder => switch (_settings.getString(folderKey)) {
    final String path when path.isNotEmpty => path,
    _ => null,
  };

  /// A sync is under way.
  bool get isSyncing => _syncing != null;

  /// Why the last sync of this run did not go through; `null` if it did,
  /// or if there was none.
  SyncProblem? get problem => _problem;

  /// When a sync last went through; `null` if never.
  DateTime? get syncedAt => switch (_settings.getInt(syncedAtKey)) {
    final int at => DateTime.fromMillisecondsSinceEpoch(at),
    null => null,
  };

  /// How many other copies of the app had a file in the folder at the
  /// last sync.
  int get otherCopies => _otherCopies;

  /// How many titles other copies have on their list that this library
  /// does not have (yet).
  int get waiting => _waiting;

  /// How many files in the folder looked like a copy's file but were not
  /// taken: damaged, too large, or still being brought over.
  int get refused => _refused;

  /// Syncs once the app has settled, and every [every] after that, for as
  /// long as it runs. Without a folder those do nothing.
  void start({
    Duration first = const Duration(seconds: 10),
    Duration every = const Duration(minutes: 5),
  }) {
    _first = Timer(first, () => unawaited(syncNow()));
    _again = Timer.periodic(every, (_) => unawaited(syncNow()));
  }

  /// Syncs in a little while: something changed on this PC (a video was
  /// watched, a title was put on My List or taken off) that the other
  /// copies should hear of before the next sync is due. Calls that come
  /// while one is waiting change nothing, so that a row of changes makes
  /// one sync; nor do the changes a merge itself makes count.
  void soon({Duration after = const Duration(seconds: 20)}) {
    if (_disposed || _applying || _soon != null || folder == null) return;
    _soon = Timer(after, () {
      _soon = null;
      unawaited(syncNow());
    });
  }

  /// Lets the user pick the sync folder, and syncs with it at once.
  /// Returns whether one was picked.
  Future<bool> chooseFolder() async {
    final String? path;
    try {
      path = await _pickFolder();
    } on Exception {
      return false;
    }
    if (path == null || path.isEmpty) return false;
    await setFolder(path);
    return true;
  }

  /// Names [path] as the sync folder and syncs with it; `null` stops
  /// syncing. The file this copy wrote stays where it is: what it says
  /// still holds for the other copies.
  Future<void> setFolder(String? path) async {
    if (path == null) {
      await _settings.remove(folderKey);
      await _settings.remove(syncedAtKey);
      _problem = null;
      _otherCopies = 0;
      _waiting = 0;
      _refused = 0;
      _notify();
      return;
    }
    await _settings.setString(folderKey, path);
    _notify();
    await syncNow();
  }

  /// Syncs now, if a folder is named. Never throws.
  Future<void> syncNow() {
    final running = _syncing;
    if (running != null) return running;
    if (folder == null) return Future.value();
    final syncing = _sync();
    _syncing = syncing;
    _notify();
    return syncing;
  }

  @override
  void dispose() {
    _disposed = true;
    _first?.cancel();
    _again?.cancel();
    _soon?.cancel();
    super.dispose();
  }

  Future<void> _sync() async {
    try {
      final path = folder;
      if (path == null) return;
      final directory = Directory(path);
      if (!await directory.exists()) {
        _problem = SyncProblem.folderMissing;
        return;
      }
      final servers = {
        for (final source in _sources.sources)
          for (final url in source.baseUrls) syncServerOf(url),
      };
      final device = await _library.run(_deviceOf, null);
      final ownName = syncFileName(device);

      // The files of the other copies, and this copy's own as it lies
      // there. Only regular files of the name a copy gives its file are
      // looked at, and none that is larger than such a file may be.
      final others = <(String, Uint8List)>[];
      Uint8List? own;
      var refused = 0;
      await for (final entry in directory.list(followLinks: false)) {
        if (entry is! File) continue;
        final name = entry.path.split(Platform.pathSeparator).last;
        final copy = syncDeviceOf(name);
        if (copy == null) continue;
        final Uint8List bytes;
        try {
          if (await entry.length() > maxSyncFileBytes) {
            if (copy != device) refused++;
            continue;
          }
          bytes = await entry.readAsBytes();
        } on FileSystemException {
          // Held by the program that brings it over: next time.
          if (copy != device) refused++;
          continue;
        }
        if (name == ownName) {
          own = bytes;
        } else {
          others.add((copy, bytes));
        }
      }

      // The time is this controller's: the work in the library has no
      // clock of its own to go by.
      final now = _clock().millisecondsSinceEpoch;
      final merged = await _library.run(_merge, (others, servers, now));
      final written = await _library.run(_export, (device, servers, own, now));
      if (written != null) {
        // Under another name until it is whole, so that no copy and no
        // program reads half a file under the real one.
        final separator = Platform.pathSeparator;
        final part = File('$path$separator$ownName.tmp');
        await part.writeAsBytes(written, flush: true);
        await part.rename('$path$separator$ownName');
      }

      _problem = null;
      _otherCopies = others.length - merged.refused;
      _waiting = merged.merged.waiting;
      _refused = refused + merged.refused;
      await _settings.setInt(syncedAtKey, _clock().millisecondsSinceEpoch);
      if (merged.merged.changedAnything && !_disposed) {
        // What the app reads again now changes its lists, which is no
        // reason to sync once more.
        _applying = true;
        try {
          await _onMerged?.call();
        } finally {
          _applying = false;
        }
      }
    } on FileSystemException {
      _problem = SyncProblem.notWritten;
    } on LibraryWorkException {
      _problem = SyncProblem.libraryFailed;
    } finally {
      _syncing = null;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }
}

// What follows runs in the library isolate.

/// The name of this copy: made up at random the first time it is asked
/// for and kept with the library, so that a library has one name wherever
/// its settings are kept.
String _deviceOf(LibraryDb db, Object? _) => db.transaction(() {
  final rows = db.db.select(
    "SELECT value FROM marks WHERE name = 'sync_device'",
  );
  var number = rows.isEmpty ? null : rows.single['value'] as int;
  if (number == null) {
    final random = Random.secure();
    // Sixty bits: sixteen hexadecimal digits, the first of them below 8.
    number = (random.nextInt(1 << 30) << 30) | random.nextInt(1 << 30);
    db.db.execute("INSERT INTO marks (name, value) VALUES ('sync_device', ?)", [
      number,
    ]);
  }
  return 'dhara-${number.toRadixString(16).padLeft(16, '0')}';
});

/// What merging the other copies' files did, and how many of the files
/// were not taken.
typedef _Merged = ({SyncMerged merged, int refused});

/// Reads the files of other copies (the copy its name says, and its
/// bytes) as untrusted input, and merges what they say into the library.
_Merged _merge(
  LibraryDb db,
  (List<(String, Uint8List)>, Set<String>, int) given,
) {
  final (others, servers, now) = given;
  final files = <SyncFile>[];
  var refused = 0;
  for (final (copy, bytes) in others) {
    final file = readSyncFile(
      bytes,
      isOnSource: (url) => servers.contains(syncServerOf(url)),
    ).file;
    // A file is the one its name says it is, or it is nobody's.
    if (file == null || file.device != copy) {
      refused++;
    } else {
      files.add(file);
    }
  }
  return (merged: _storeAt(db, now).merge(files), refused: refused);
}

/// This copy's file as it should be written now; `null` if the one that
/// lies in the folder ([given].$3) says the same already.
Uint8List? _export(LibraryDb db, (String, Set<String>, Uint8List?, int) given) {
  final (device, servers, own, at) = given;
  final now = _storeAt(db, at).export(device: device, servers: servers);
  if (own != null) {
    final there = readSyncFile(own, isOnSource: (url) => true);
    if (there.leftOut == 0 &&
        there.file != null &&
        saysTheSame(there.file!, now)) {
      return null;
    }
  }
  return Uint8List.fromList(writeSyncFile(now));
}

/// The store of [db], for which it is [now] (milliseconds).
SyncStore _storeAt(LibraryDb db, int now) =>
    SyncStore(db, now: () => DateTime.fromMillisecondsSinceEpoch(now));

/// Makes the [SyncController] available to the widget tree.
class SyncScope extends InheritedNotifier<SyncController> {
  const SyncScope({
    super.key,
    required SyncController controller,
    required super.child,
  }) : super(notifier: controller);

  /// The controller, if there is one above; the calling widget rebuilds
  /// whenever it changes.
  static SyncController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SyncScope>()?.notifier;

  /// The same, without rebuilding on changes (for event handlers).
  static SyncController? maybeRead(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SyncScope>()?.notifier;
}
