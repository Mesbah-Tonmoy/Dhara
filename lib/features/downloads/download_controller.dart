import 'dart:async';
import 'dart:isolate';

import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/core/db/library_isolate.dart';
import 'package:dhara/core/settings/key_value_store.dart';
import 'package:dhara/features/downloads/download_fetch.dart';
import 'package:dhara/features/downloads/download_store.dart';
import 'package:dhara/features/playback/media_sessions.dart';
import 'package:dhara/features/sources/source_store.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';

/// Why a video was not put in the queue.
enum DownloadProblem {
  /// No downloads folder is known: none was named, and the system has
  /// none to offer.
  noFolder('Name a downloads folder in Settings first.'),

  /// What the server calls the file is not a video's name.
  notAVideo('This file is not a video the app can save.'),

  /// There is no library in this run of the app.
  noLibrary('Downloads need the library, which could not be opened.');

  const DownloadProblem(this.message);

  /// Plain English, safe to show.
  final String message;
}

/// How a download that is being fetched right now is getting on.
@immutable
class DownloadActivity {
  const DownloadActivity({
    required this.received,
    this.total,
    this.bytesPerSecond,
  });

  final int received;
  final int? total;

  /// Over the last few seconds; `null` until there is something to go by.
  final double? bytesPerSecond;

  /// How long the rest will take at this speed, if that can be said.
  Duration? get timeLeft {
    final total = this.total;
    final speed = bytesPerSecond;
    if (total == null || speed == null || speed < 1) return null;
    return Duration(seconds: ((total - received) / speed).ceil());
  }
}

/// Makes the request of one fetch; a test gives one with shorter waits.
typedef NewFetchRequest =
    FetchRequest Function({
      required int id,
      required Set<String> hosts,
      required Map<String, String> headers,
      required SendPort events,
    });

FetchRequest _fetchRequest({
  required int id,
  required Set<String> hosts,
  required Map<String, String> headers,
  required SendPort events,
}) => FetchRequest(id: id, hosts: hosts, headers: headers, events: events);

/// The queue of downloads: what the user asked to have on the disk, which
/// of it is being fetched, and how far each one is.
///
/// A few are fetched at once ([atOnce]), in the order they were asked
/// for; each fetch runs in the library isolate (`fetchDownload`). Nothing
/// is fetched but on the user's word, from a server that is switched on,
/// and only while the app runs: what was under way when it closed goes on
/// when it is opened again.
class DownloadController extends ChangeNotifier {
  DownloadController({
    required LibraryWorker library,
    required SourceStore sources,
    required KeyValueStore settings,
    MediaSessions? sessions,
    String? defaultFolder,
    Future<String?> Function()? pickFolder,
    @visibleForTesting NewFetchRequest newRequest = _fetchRequest,
  }) : _library = library,
       _sources = sources,
       _settings = settings,
       _sessions = sessions,
       _defaultFolder = defaultFolder,
       _pickFolder = pickFolder ?? getDirectoryPath,
       _newRequest = newRequest;

  /// Where the downloads folder is kept if the user named one, and how
  /// many downloads run at once: settings of this PC.
  static const folderKey = 'downloads.folder';
  static const atOnceKey = 'downloads.atOnce';

  static const minAtOnce = 1;
  static const maxAtOnce = 3;
  static const defaultAtOnce = 2;

  final LibraryWorker _library;
  final SourceStore _sources;
  final KeyValueStore _settings;
  final MediaSessions? _sessions;
  final String? _defaultFolder;
  final Future<String?> Function() _pickFolder;
  final NewFetchRequest _newRequest;

  var _downloads = const <Download>[];
  var _byUrl = const <String, Download>{};
  final _running = <int, _Running>{};
  // Not to be started: being taken out, or the app could not go on with
  // them in this run.
  final _held = <int>{};
  var _disposed = false;

  /// Every download, in the order of the queue.
  List<Download> get downloads => _downloads;

  /// The download of the video at [url], if it was ever asked for.
  Download? byUrl(String url) => _byUrl[url];

  /// Whether this download is being fetched right now.
  bool isFetching(int id) => _running.containsKey(id);

  /// How the fetch of this download is getting on; `null` if it is not
  /// being fetched.
  DownloadActivity? activityOf(int id) => _running[id]?.activity;

  /// The downloads that are not whole yet and still to be fetched: the
  /// ones in the queue.
  int get waiting => _downloads
      .where((download) => download.state == DownloadState.queued)
      .length;

  /// How many downloads are fetched at once.
  int get atOnce => switch (_settings.getInt(atOnceKey)) {
    final int count when count >= minAtOnce && count <= maxAtOnce => count,
    _ => defaultAtOnce,
  };

  void setAtOnce(int count) {
    final next = count.clamp(minAtOnce, maxAtOnce);
    if (next == atOnce) return;
    unawaited(_settings.setInt(atOnceKey, next));
    _notify();
    _pump();
  }

  /// The folder new downloads go to: the one the user named, or else the
  /// system's Downloads folder with one of the app's own in it. `null` if
  /// neither is known. What was saved before stays where it is.
  String? get folder {
    final named = _settings.getString(folderKey);
    return named != null && isUsableFolder(named) ? named : _defaultFolder;
  }

  /// Whether the user named the folder themselves.
  bool get folderIsNamed {
    final named = _settings.getString(folderKey);
    return named != null && isUsableFolder(named);
  }

  /// Names the folder new downloads go to; `null` goes back to the
  /// system's. Returns whether [path] was taken: it must be a whole path.
  bool setFolder(String? path) {
    final named = path?.trim();
    if (named == null || named.isEmpty) {
      unawaited(_settings.remove(folderKey));
    } else if (isUsableFolder(named)) {
      unawaited(_settings.setString(folderKey, named));
    } else {
      return false;
    }
    _notify();
    return true;
  }

  /// Lets the user pick the folder new downloads go to. Returns whether
  /// one was picked and taken.
  Future<bool> chooseFolder() async {
    final String? path;
    try {
      path = await _pickFolder();
    } on Exception {
      return false;
    }
    if (path == null || path.isEmpty) return false;
    return setFolder(path);
  }

  /// Whether [path] can be a downloads folder: a whole path of this
  /// system ("D:\Films", "\\nas\films", "/home/me/films"), with nothing in
  /// it that leads elsewhere.
  static bool isUsableFolder(String path) {
    final whole =
        RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path) ||
        path.startsWith(r'\\') ||
        path.startsWith('/');
    final parts = path.split(RegExp(r'[\\/]+'));
    return whole &&
        path.length <= 200 &&
        !path.codeUnits.contains(0) &&
        !parts.contains('..') &&
        !parts.contains('.');
  }

  /// Reads the downloads and takes the queue up where it was left. Call
  /// once at start-up. Never throws.
  Future<void> load() async {
    await _read();
    _pump();
  }

  /// Puts a video in the queue. Returns the download (the one that is
  /// there already, if the video was asked for before), or why there is
  /// none.
  ///
  /// [fileId] is the id the index gives the video: the subtitle files
  /// found beside it are saved with it.
  Future<(Download?, DownloadProblem?)> add(
    DownloadRequest request, {
    int? fileId,
  }) async {
    final root = folder;
    if (root == null) return (null, DownloadProblem.noFolder);
    final Download? download;
    try {
      download = await _library.run(_add, (request, root, fileId));
    } on LibraryWorkException {
      return (null, DownloadProblem.noLibrary);
    }
    if (download == null) return (null, DownloadProblem.notAVideo);
    await _read();
    _pump();
    return (download, null);
  }

  /// Stops a download; what is on the disk stays, to go on from.
  Future<void> pause(int id) async {
    await _change(_pause, id);
    await _stop(id);
    await _read();
    _pump();
  }

  /// Puts a download that was stopped or had failed back in the queue.
  Future<void> resume(int id) async {
    _held.remove(id);
    await _change(_resume, id);
    await _read();
    _pump();
  }

  /// Takes a download out and removes its files from the disk, whole or
  /// in part.
  Future<void> remove(int id) async {
    _held.add(id);
    await _stop(id);
    try {
      await _library.run(removeDownload, id);
    } on LibraryWorkException {
      // It stays in the list, and can be taken out again.
    }
    _held.remove(id);
    await _read();
    _pump();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final running in _running.values) {
      running.stop();
    }
    super.dispose();
  }

  Future<void> _change(LibraryWork<int, void> work, int id) async {
    try {
      await _library.run(work, id);
    } on LibraryWorkException {
      // As it was.
    }
  }

  /// Stops the fetch of [id], if there is one, and waits until it ended.
  Future<void> _stop(int id) async {
    final running = _running[id];
    if (running == null) return;
    running.stop();
    await running.ended.future;
  }

  Future<void> _read() async {
    try {
      _downloads = await _library.run(_all, null);
      _byUrl = {for (final download in _downloads) download.url: download};
    } on LibraryWorkException {
      // The list stays as it was.
    }
    _notify();
  }

  /// Starts the next downloads of the queue while fewer than [atOnce] are
  /// being fetched.
  void _pump() {
    if (_disposed) return;
    for (final download in _downloads) {
      if (_running.length >= atOnce) return;
      if (download.state != DownloadState.queued ||
          _running.containsKey(download.id) ||
          _held.contains(download.id)) {
        continue;
      }
      _running[download.id] = _Running(download);
      unawaited(_fetch(download));
    }
  }

  /// The hosts a fetch may talk to: those of the sources that are
  /// switched on, as of now.
  Set<String> get _hosts => {
    for (final source in _sources.sources)
      if (_sources.isEnabled(source.id))
        for (final url in source.baseUrls) url.host,
  };

  Future<void> _fetch(Download download) async {
    final id = download.id;
    final running = _running[id]!;
    final events = ReceivePort();
    events.listen((message) {
      if (message is SendPort) {
        running.control = message;
        // Asked to stop before the fetch could be reached.
        if (running.stopAsked) message.send(null);
      } else if (message is DownloadProgress) {
        running.note(message);
        _notify();
      }
    });
    // Lets whoever called see the list before the first change.
    scheduleMicrotask(_notify);
    try {
      final url = Uri.tryParse(download.url);
      var signedInAgain = false;
      while (!running.stopAsked) {
        // The session of a media server, signed in to now: never kept
        // with the download.
        final headers = url == null
            ? const <String, String>{}
            : await _sessions?.headersFor(url) ?? const <String, String>{};
        if (running.stopAsked) break;
        final end = await _library.run(
          fetchDownload,
          _newRequest(
            id: id,
            hosts: _hosts,
            headers: headers,
            events: events.sendPort,
          ),
        );
        if (end != FetchEnd.refused) break;
        final sessions = _sessions;
        if (!signedInAgain &&
            url != null &&
            sessions != null &&
            sessions.serverOf(url) != null) {
          // The session may have run out: once more with a new one.
          signedInAgain = true;
          sessions.forget(url);
          continue;
        }
        await _library.run(_fail, (id, 'Its server refused the file.'));
        break;
      }
    } on LibraryWorkException {
      // Not started again in this run, or it would go round for ever.
      _held.add(id);
    } finally {
      events.close();
      _running.remove(id);
      running.ended.complete();
      await _read();
      _pump();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }
}

/// One fetch that is under way.
class _Running {
  _Running(Download download)
    : _received = download.received,
      _total = download.size;

  final ended = Completer<void>();
  SendPort? control;
  var stopAsked = false;

  int _received;
  int? _total;
  double? _speed;
  final _clock = Stopwatch();
  int? _measuredAt;
  var _measuredBytes = 0;

  DownloadActivity get activity => DownloadActivity(
    received: _received,
    total: _total,
    bytesPerSecond: _speed,
  );

  void stop() {
    stopAsked = true;
    control?.send(null);
  }

  void note(DownloadProgress progress) {
    if (!_clock.isRunning) _clock.start();
    final now = _clock.elapsedMilliseconds;
    final since = _measuredAt;
    if (since == null || progress.received < _measuredBytes) {
      // The first word, or the file is being fetched from its start again.
      _measuredAt = now;
      _measuredBytes = progress.received;
      if (since != null) _speed = null;
    } else if (now - since >= 1000) {
      final speed = (progress.received - _measuredBytes) * 1000 / (now - since);
      // Evened out, so the time left does not jump about.
      _speed = _speed == null ? speed : _speed! * 0.6 + speed * 0.4;
      _measuredAt = now;
      _measuredBytes = progress.received;
    }
    _received = progress.received;
    _total = progress.total;
  }
}

/// Makes the [DownloadController] available to the widget tree.
class DownloadsScope extends InheritedNotifier<DownloadController> {
  const DownloadsScope({
    super.key,
    required DownloadController? controller,
    required super.child,
  }) : super(notifier: controller);

  /// The controller, or `null` where there is none (some tests); the
  /// calling widget rebuilds whenever it changes.
  static DownloadController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DownloadsScope>()?.notifier;

  /// The controller, without rebuilding on changes (for event handlers).
  static DownloadController? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<DownloadsScope>()?.notifier;
}

// What follows runs in the library isolate.

List<Download> _all(LibraryDb db, void _) => DownloadStore(db).all();

Download? _add(LibraryDb db, (DownloadRequest, String, int?) request) =>
    DownloadStore(db).add(request.$1, root: request.$2, file: request.$3);

void _pause(LibraryDb db, int id) => DownloadStore(db).pause(id);

void _resume(LibraryDb db, int id) => DownloadStore(db).resume(id);

void _fail(LibraryDb db, (int, String) request) =>
    DownloadStore(db).fail(request.$1, request.$2);
