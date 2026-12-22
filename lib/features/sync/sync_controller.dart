import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/core/db/library_isolate.dart';
import 'package:dhara/core/settings/key_value_store.dart';
import 'package:dhara/features/google/google_auth.dart';
import 'package:dhara/features/google/google_drive.dart';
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
/// one of two places, or both: a folder the user names, one that a program
/// of theirs (OneDrive, Google Drive for desktop, another) keeps the same
/// on those PCs; and a folder the app makes for itself in the user's
/// Google Drive, once they signed in to it ([drive], [setDrive]).
///
/// A sync reads the files other copies of the app wrote into a place,
/// merges them into the library (`SyncStore`), and writes this copy's own
/// file there, if what it says has changed. It is done when the app has
/// started, every few minutes after that, a little while after something
/// changed here ([soon]), when a place is named, and when the user asks.
/// For the folder the app contacts nobody: it reads and writes files in
/// that one folder. For Drive it asks Google, through [GoogleDrive] and
/// nothing else. In either place only files of the name a copy gives its
/// own (`dhara-sync-<device>.json.gz`) are read and written. Without a
/// place nothing is written anywhere.
class SyncController extends ChangeNotifier {
  SyncController({
    required LibraryWorker library,
    required KeyValueStore settings,
    required SourceStore sources,
    GoogleDrive? drive,
    Future<void> Function()? onMerged,
    Future<String?> Function()? pickFolder,
    DateTime Function() clock = DateTime.now,
  }) : _library = library,
       _settings = settings,
       _sources = sources,
       _drive = drive,
       _onMerged = onMerged,
       _pickFolder = pickFolder ?? getDirectoryPath,
       _clock = clock;

  /// Where the sync folder is kept: a setting of this PC.
  static const folderKey = 'sync.folder';

  /// Where it is kept that the user syncs through Drive (1): a setting of
  /// this PC. The sign-in itself is not here but in the secure storage.
  static const driveKey = 'sync.drive';

  /// Where the time of the last sync that went through is kept.
  static const syncedAtKey = 'sync.syncedAt';

  final LibraryWorker _library;
  final KeyValueStore _settings;
  final SourceStore _sources;
  GoogleDrive? _drive;

  /// The sync files on Drive as they were when last read, by name: one
  /// that has not changed since is not fetched again.
  final _onDrive = <String, _DriveCopy>{};
  GoogleFailure? _driveProblem;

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

  /// The app's folder on the user's Drive, as whoever signed in gives it;
  /// `null` if there is nobody to ask Google as. Another one is another
  /// Drive: what was read from the old one is forgotten.
  GoogleDrive? get drive => _drive;
  set drive(GoogleDrive? value) {
    if (identical(value, _drive)) return;
    _drive = value;
    _onDrive.clear();
    _driveProblem = null;
    _notify();
  }

  /// Whether the user syncs through Drive.
  bool get driveOn => _settings.getInt(driveKey) == 1;

  /// A sync is under way.
  bool get isSyncing => _syncing != null;

  /// Why the last sync of this run did not go through, with the folder
  /// or in the library; `null` if it did, or if there was none.
  SyncProblem? get problem => _problem;

  /// Why the last sync of this run did not go through with Drive; `null`
  /// if it did, if there was none, or if Drive is not synced with.
  /// [GoogleFailure.signInEnded] says that the user has to sign in again,
  /// [GoogleFailure.appRefused] also that there is nobody to ask Google
  /// as ([drive] is `null`).
  GoogleFailure? get driveProblem => driveOn ? _driveProblem : null;

  /// When a sync last went through, with one place at least; `null` if
  /// never.
  DateTime? get syncedAt => switch (_settings.getInt(syncedAtKey)) {
    final int at => DateTime.fromMillisecondsSinceEpoch(at),
    null => null,
  };

  /// How many other copies of the app had a file in the places synced
  /// with at the last sync. A copy that wrote to both is one.
  int get otherCopies => _otherCopies;

  /// How many titles other copies have on their list that this library
  /// does not have (yet).
  int get waiting => _waiting;

  /// How many files there looked like a copy's file but were not taken:
  /// damaged, too large, or still being brought over.
  int get refused => _refused;

  bool get _hasPlace => folder != null || driveOn;

  /// Syncs once the app has settled, and every [every] after that, for as
  /// long as it runs. Without a place those do nothing.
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
    if (_disposed || _applying || _soon != null || !_hasPlace) return;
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
      _problem = null;
      await _placeGone();
      return;
    }
    await _settings.setString(folderKey, path);
    _notify();
    await syncNow();
  }

  /// Switches syncing through Drive on, and syncs with it; or off. It is
  /// switched on once the user has signed in, and off when they sign out.
  /// The file this copy wrote stays where it is: what it says still holds
  /// for the other copies.
  Future<void> setDrive(bool on) async {
    if (!on) {
      await _settings.remove(driveKey);
      _driveProblem = null;
      _onDrive.clear();
      await _placeGone();
      return;
    }
    await _settings.setInt(driveKey, 1);
    _notify();
    await syncNow();
  }

  /// A place is no longer synced with: what was said of the last sync is
  /// forgotten, unless the other place is still there to say it of.
  Future<void> _placeGone() async {
    if (!_hasPlace) {
      await _settings.remove(syncedAtKey);
      _otherCopies = 0;
      _waiting = 0;
      _refused = 0;
    }
    _notify();
  }

  /// Syncs now, if there is a place to sync with. Never throws.
  Future<void> syncNow() {
    final running = _syncing;
    if (running != null) return running;
    if (!_hasPlace) return Future.value();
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
      final syncsDrive = driveOn;
      final drive = _drive;
      if (path == null && !syncsDrive) return;
      final servers = {
        for (final source in _sources.sources)
          for (final url in source.baseUrls) syncServerOf(url),
      };
      final device = await _library.run(_deviceOf, null);
      final ownName = syncFileName(device);

      // What lies in each place: the files of the other copies, and this
      // copy's own as it lies there. A place that cannot be read is left
      // out of this sync; the other one goes on.
      _Found? inFolder;
      SyncProblem? folderProblem;
      if (path != null) {
        try {
          inFolder = await _readFolder(path, device, ownName);
          if (inFolder == null) folderProblem = SyncProblem.folderMissing;
        } on FileSystemException {
          folderProblem = SyncProblem.notWritten;
        }
      }
      _Found? onDrive;
      GoogleFailure? driveProblem;
      if (syncsDrive) {
        if (drive == null) {
          driveProblem = GoogleFailure.appRefused;
        } else {
          try {
            onDrive = await _readDrive(drive, device, ownName);
          } on GoogleException catch (error) {
            driveProblem = error.failure;
          }
        }
      }
      _problem = folderProblem;
      _driveProblem = syncsDrive ? driveProblem : null;
      if (inFolder == null && onDrive == null) return;

      // The time is this controller's: the work in the library has no
      // clock of its own to go by.
      final now = _clock().millisecondsSinceEpoch;
      // A copy that wrote to both places is merged twice, which changes
      // nothing: of two states the later one holds.
      final others = [...?inFolder?.others, ...?onDrive?.others];
      final merged = await _library.run(_merge, (others, servers, now));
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

      var wentThrough = false;
      if (path != null && inFolder != null) {
        final written = await _library.run(_export, (
          device,
          servers,
          inFolder.own,
          now,
        ));
        try {
          if (written != null) {
            // Under another name until it is whole, so that no copy and no
            // program reads half a file under the real one.
            final separator = Platform.pathSeparator;
            final part = File('$path$separator$ownName.tmp');
            // A link under that name would send the bytes to wherever
            // it points.
            if (await FileSystemEntity.isLink(part.path)) {
              await Link(part.path).delete();
            }
            await part.writeAsBytes(written, flush: true);
            await part.rename('$path$separator$ownName');
          }
          wentThrough = true;
        } on FileSystemException {
          _problem = SyncProblem.notWritten;
        }
      }
      if (drive != null && onDrive != null) {
        final written = await _library.run(_export, (
          device,
          servers,
          onDrive.own,
          now,
        ));
        try {
          if (written != null) {
            await drive.write(ownName, written, replacing: onDrive.ownFile);
          }
          wentThrough = true;
        } on GoogleException catch (error) {
          _driveProblem = error.failure;
        }
      }

      _otherCopies = merged.copies.length;
      _waiting = merged.merged.waiting;
      _refused =
          (inFolder?.refused ?? 0) + (onDrive?.refused ?? 0) + merged.refused;
      if (wentThrough) {
        await _settings.setInt(syncedAtKey, _clock().millisecondsSinceEpoch);
      }
    } on LibraryWorkException {
      _problem = SyncProblem.libraryFailed;
    } finally {
      _syncing = null;
      _notify();
    }
  }

  /// What lies in the sync folder [path]; `null` if the folder is not
  /// there. Only regular files of the name a copy gives its file are
  /// looked at, and none that is larger than such a file may be.
  Future<_Found?> _readFolder(
    String path,
    String device,
    String ownName,
  ) async {
    final directory = Directory(path);
    if (!await directory.exists()) return null;
    final others = <(String, Uint8List)>[];
    Uint8List? own;
    var refused = 0;
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is! File) continue;
      final name = entry.path.split(Platform.pathSeparator).last;
      final copy = syncDeviceOf(name);
      if (copy == null) continue;
      if (name != ownName && others.length >= maxSyncCopies) {
        refused++;
        continue;
      }
      final Uint8List? bytes;
      try {
        // A plain file only: not a pipe or a device under such a name.
        if ((await entry.stat()).type != FileSystemEntityType.file) continue;
        bytes = await _upTo(entry, maxSyncFileBytes);
        if (bytes == null) {
          if (copy != device) refused++;
          continue;
        }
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
    return (others: others, own: own, ownFile: null, refused: refused);
  }

  /// What [file] holds, or `null` if that is more than [max] bytes. No
  /// more than that is read, also of a file that grows meanwhile.
  static Future<Uint8List?> _upTo(File file, int max) async {
    final bytes = BytesBuilder(copy: false);
    await for (final piece in file.openRead(0, max + 1)) {
      bytes.add(piece);
    }
    return bytes.length > max ? null : bytes.takeBytes();
  }

  /// What lies in the app's folder on [drive]. The listing holds sync
  /// files only; one that is as it was when last read is not fetched
  /// again, and none is taken that is larger than such a file may be.
  Future<_Found> _readDrive(
    GoogleDrive drive,
    String device,
    String ownName,
  ) async {
    final others = <(String, Uint8List)>[];
    final read = <String, _DriveCopy>{};
    Uint8List? own;
    DriveFile? ownFile;
    var refused = 0;
    for (final file in await drive.list()) {
      final copy = syncDeviceOf(file.name);
      if (copy == null) continue;
      if (file.name == ownName) ownFile = file;
      if (file.name != ownName && others.length >= maxSyncCopies) {
        refused++;
        continue;
      }
      final known = _onDrive[file.name];
      final bytes =
          known != null &&
              known.id == file.id &&
              known.modified == file.modified
          ? known.bytes
          : await drive.read(file, maxBytes: maxSyncFileBytes);
      if (bytes == null) {
        if (copy != device) refused++;
        continue;
      }
      read[file.name] = (id: file.id, modified: file.modified, bytes: bytes);
      if (file.name == ownName) {
        own = bytes;
      } else {
        others.add((copy, bytes));
      }
    }
    // Only if the user did not sign out, or in elsewhere, meanwhile.
    if (identical(drive, _drive)) {
      _onDrive
        ..clear()
        ..addAll(read);
    }
    return (others: others, own: own, ownFile: ownFile, refused: refused);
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

/// What lies in a place: the files of the other copies (the copy a
/// file's name says, and its bytes), this copy's own, and how many files
/// could not be read. On Drive also which file there is this copy's own,
/// to write over.
typedef _Found = ({
  List<(String, Uint8List)> others,
  Uint8List? own,
  DriveFile? ownFile,
  int refused,
});

/// A file on Drive as it was when it was read.
typedef _DriveCopy = ({String id, DateTime modified, Uint8List bytes});

/// What merging the other copies' files did, which copies they were of,
/// and how many of the files were not taken.
typedef _Merged = ({SyncMerged merged, Set<String> copies, int refused});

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
  return (
    merged: _storeAt(db, now).merge(files),
    copies: {for (final file in files) file.device},
    refused: refused,
  );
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
