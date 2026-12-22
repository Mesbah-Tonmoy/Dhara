import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/core/file_head.dart';
import 'package:dhara/core/net/safe_http_client.dart';
import 'package:dhara/features/downloads/download_names.dart';
import 'package:dhara/features/downloads/download_store.dart';
import 'package:dhara/features/downloads/video_signature.dart';
import 'package:dhara/features/player/subtitle_file.dart';
import 'package:flutter/foundation.dart';

/// Fetches one download to the disk (BRIEF section 7, Network and Files).
/// What is here runs in the library isolate, where the database is: a
/// fast server sends many pieces a second, and none of them holds up a
/// frame.

/// No download is longer than this. Every request has a size limit; this
/// is the one of a video, well above any film.
const maxDownloadBytes = 128 * 1024 * 1024 * 1024;

/// How one run of [fetchDownload] ended.
enum FetchEnd {
  /// The file is whole and lies under its name.
  done,

  /// It was asked to stop, or the download is no longer in the queue.
  stopped,

  /// Given up; the download says why.
  failed,

  /// The server wants a session it was not given, or no longer takes the
  /// one it was given. The download is as it was: whoever started the
  /// fetch can sign in again and start another.
  refused,

  /// There is no such download.
  gone,
}

/// How far a download is, as its fetch reports it while it runs.
@immutable
class DownloadProgress {
  const DownloadProgress(this.id, this.received, this.total);

  final int id;

  /// Bytes of the file on the disk.
  final int received;

  /// How long the whole file is, if its server said.
  final int? total;
}

/// What [fetchDownload] is to do.
@immutable
class FetchRequest {
  const FetchRequest({
    required this.id,
    required this.hosts,
    this.headers = const {},
    this.events,
    this.retryAfter = const [
      Duration(seconds: 2),
      Duration(seconds: 8),
      Duration(seconds: 30),
    ],
    this.stallTimeout = const Duration(seconds: 30),
    this.attemptTimeout = const Duration(hours: 6),
    this.reportEvery = const Duration(milliseconds: 250),
    this.noteEvery = const Duration(seconds: 2),
  });

  /// The download, by its id in the database.
  final int id;

  /// The hosts of the sources that are switched on: the fetch talks to
  /// these and to no other, also when a server sends it on.
  final Set<String> hosts;

  /// What the video's server wants with every request (the session of an
  /// Emby or Jellyfin server). Held in memory for this fetch only; sent to
  /// the video's own server and to no other.
  final Map<String, String> headers;

  /// Hears first a port that stops the fetch when anything is sent to it,
  /// then [DownloadProgress] values.
  final SendPort? events;

  /// How long to wait before each further try after one that got nowhere.
  /// After the last, the download has failed. A try that brought more of
  /// the file starts the count again.
  final List<Duration> retryAfter;

  /// How long nothing may arrive before a try is given up.
  final Duration stallTimeout;

  /// How long one try may take in all; the next goes on from there.
  final Duration attemptTimeout;

  /// How often [events] hears how far the download is, at most.
  final Duration reportEvery;

  /// How often that is written to the database, at most. After a crash a
  /// download goes on from what was written last.
  final Duration noteEvery;
}

/// Fetches the download [FetchRequest.id] to its place in the downloads
/// folder, going on from what an earlier run left, and its subtitle files
/// with it. Returns when the file is whole, when the download has failed
/// for good, or when it was stopped. Never throws for anything a server
/// or the disk does.
///
/// The file is a `.part` until it is whole and was found to start as a
/// video file does; only then does it get its name.
Future<FetchEnd> fetchDownload(LibraryDb db, FetchRequest request) async {
  final client = SafeHttpClient(isAllowedHost: request.hosts.contains);
  final stop = Completer<void>();
  final control = ReceivePort();
  control.listen((_) {
    if (!stop.isCompleted) stop.complete();
    // Ends the request under way at once.
    client.close();
  });
  request.events?.send(control.sendPort);
  try {
    return await _Fetch(DownloadStore(db), client, request, stop).run();
  } finally {
    control.close();
    client.close();
  }
}

/// Takes the download [id] out of the database and removes its files from
/// the disk: the video, whole or in part, and its subtitle files; and the
/// title's folder, if that leaves it empty. Returns the download as it
/// was, or `null` if there was none. Whoever calls this has stopped the
/// download's fetch first.
///
/// Only paths made anew from the names in the database, through
/// `downloadPath`, are removed: nothing outside the downloads folder.
Future<Download?> removeDownload(LibraryDb db, int id) async {
  final download = DownloadStore(db).remove(id);
  if (download == null) return null;
  final separator = Platform.pathSeparator;
  final paths = <String>[];
  try {
    final video = download.path(separator: separator);
    paths
      ..add(video)
      ..add('$video$partSuffix');
    for (final subtitle in download.subtitles) {
      final path = download.subtitlePath(subtitle, separator: separator);
      paths
        ..add(path)
        ..add('$path$partSuffix');
    }
  } on ArgumentError {
    // Names that are not safe ones: no path is made of them.
  }
  for (final path in paths) {
    await _remove(File(path));
  }
  if (paths.isNotEmpty) {
    try {
      // Not if anything is left in it.
      await File(paths.first).parent.delete();
    } on FileSystemException {
      // Not empty, or not there.
    }
  }
  return download;
}

Future<void> _remove(File file) async {
  try {
    if (await file.exists()) await file.delete();
  } on FileSystemException {
    // In use, or gone meanwhile: it stays.
  }
}

/// What a try came to.
sealed class _Step {
  const _Step();
}

class _Done extends _Step {
  const _Done();
}

class _Refused extends _Step {
  const _Refused();
}

/// For good: trying again would change nothing.
class _Failed extends _Step {
  const _Failed(this.message);

  final String message;
}

/// For now: the next try may get further.
class _Again extends _Step {
  const _Again(this.message);

  final String message;
}

class _Fetch {
  _Fetch(this._store, this._client, this._request, this._stop);

  final DownloadStore _store;
  final SafeHttpClient _client;
  final FetchRequest _request;
  final Completer<void> _stop;

  int get _id => _request.id;
  bool get _stopped => _stop.isCompleted;

  Future<FetchEnd> run() async {
    var failures = 0;
    while (true) {
      final download = _store.byId(_id);
      if (download == null) return FetchEnd.gone;
      if (download.state != DownloadState.queued) return FetchEnd.stopped;
      final step = await _attempt(download);
      if (_stopped) return FetchEnd.stopped;
      switch (step) {
        case _Done():
          return FetchEnd.done;
        case _Refused():
          return FetchEnd.refused;
        case _Failed(:final message):
          _store.fail(_id, message);
          return FetchEnd.failed;
        case _Again(:final message):
          final now = _store.byId(_id);
          final further = now != null && now.received > download.received;
          failures = further ? 1 : failures + 1;
          if (failures > _request.retryAfter.length) {
            _store.fail(_id, message);
            return FetchEnd.failed;
          }
          await Future.any([
            Future<void>.delayed(_request.retryAfter[failures - 1]),
            _stop.future,
          ]);
          if (_stopped) return FetchEnd.stopped;
      }
    }
  }

  Future<_Step> _attempt(Download download) async {
    final separator = Platform.pathSeparator;
    final String path;
    final url = Uri.tryParse(download.url);
    try {
      path = download.path(separator: separator);
    } on ArgumentError {
      return const _Failed('The name of this download is not a safe one.');
    }
    if (url == null) {
      return const _Failed('The address of this video cannot be read.');
    }
    final file = File(path);
    final part = File('$path$partSuffix');
    var saving = false;
    try {
      await file.parent.create(recursive: true);
      if (await FileSystemEntity.type(path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        // The app was closed between giving the file its name and noting
        // that: it is whole, and exactly as long as its server said.
        if (download.validator != null &&
            download.received == download.size &&
            !await part.exists() &&
            await FileSystemEntity.isFile(path) &&
            await file.length() == download.size) {
          await _subtitles(download, url, lastTry: true);
          _store.finish(_id, size: download.received);
          return const _Done();
        }
        // Not one of the app's: the app's own names are given once each.
        return const _Failed(
          'A file of that name is already in the downloads folder.',
        );
      }
      await _subtitles(download, url, lastTry: false);
      if (_stopped) return const _Again('Stopped.');

      // Only what was noted as good counts, and only if it is there.
      final have = await part.exists() ? await part.length() : 0;
      final from = math.min(download.received, have);
      final lastReport = Stopwatch()..start();
      final lastNote = Stopwatch()..start();
      final response = await _client.download(
        url,
        part,
        maxBytes: maxDownloadBytes,
        headers: _request.headers,
        timeout: _request.attemptTimeout,
        stallTimeout: _request.stallTimeout,
        resume: ResumeFrom(
          length: from,
          validator: download.validator,
          // What the index says of a file's length may be rounded; the
          // length the server gave is there once it named the file.
          total: download.validator == null ? null : download.size,
        ),
        onSaving: (from, total, validator) {
          saving = true;
          _store.saving(_id, from: from, size: total, validator: validator);
          _report(from, total);
        },
        onProgress: (received, total) {
          if (lastNote.elapsed >= _request.noteEvery) {
            lastNote.reset();
            _store.progress(_id, received);
          }
          if (lastReport.elapsed >= _request.reportEvery) {
            lastReport.reset();
            _report(received, total);
          }
        },
      );

      if (response.savedFrom == null) {
        return switch (response.statusCode) {
          HttpStatus.unauthorized || HttpStatus.forbidden => const _Refused(),
          HttpStatus.notFound || HttpStatus.gone => const _Failed(
            'Its server no longer has this file.',
          ),
          // Packed, though asked not to: its bytes are not the file's.
          HttpStatus.ok => const _Failed(
            'Its server sends this file in a form that cannot be saved.',
          ),
          // No such rest, or not the rest that was asked for: what is on
          // the disk is of no use.
          HttpStatus.requestedRangeNotSatisfiable ||
          HttpStatus.partialContent => await _startAgain(
            part,
            const _Again('The file on its server is not what it was.'),
          ),
          final status => _Again(
            'Its server answered with an error ($status).',
          ),
        };
      }

      final length = await part.length();
      _store.progress(_id, length);
      final total = response.totalBytes;
      if (total != null && length != total) {
        return const _Again('The file did not come whole.');
      }
      // A server can send anything under a video's name. What does not
      // start as a video file does is not kept.
      if (videoContainerOf(await fileHead(part, videoSignatureBytes)) == null) {
        return await _startAgain(
          part,
          const _Failed('What its server sent is not a video file.'),
        );
      }
      await part.rename(path);
      await _subtitles(download, url, lastTry: true);
      _store.finish(_id, size: length);
      _report(length, length);
      return const _Done();
    } on SafeHttpException catch (error) {
      // What came before it broke off is good, and is gone on from.
      if (saving) await _noteWhatIsThere(part);
      return switch (error.failure) {
        SafeHttpFailure.timeout ||
        SafeHttpFailure.network => _Again(error.message),
        SafeHttpFailure.blockedUrl => const _Failed(
          'Its server is not among the servers that are switched on.',
        ),
        SafeHttpFailure.blockedRedirect ||
        SafeHttpFailure.tooManyRedirects => _Failed(error.message),
        SafeHttpFailure.tooLarge => await _startAgain(
          part,
          const _Failed('The file is larger than a download may be.'),
        ),
      };
    } on FileSystemException {
      if (saving) await _noteWhatIsThere(part);
      return const _Failed(
        'The file could not be written: the disk may be full, or the '
        'downloads folder cannot be reached.',
      );
    }
  }

  void _report(int received, int? total) =>
      _request.events?.send(DownloadProgress(_id, received, total));

  Future<void> _noteWhatIsThere(File part) async {
    try {
      if (await part.exists()) _store.progress(_id, await part.length());
    } on FileSystemException {
      // What was noted last stands.
    }
  }

  /// Forgets what is on the disk of this download, and returns [step].
  Future<_Step> _startAgain(File part, _Step step) async {
    _store.startAgain(_id);
    await _remove(part);
    return step;
  }

  /// Fetches the subtitle files that are still to be fetched. One that
  /// its server does not have, or that is no small file, or that does not
  /// start as a subtitle file does (a server can send anything under such
  /// a name), or whose name a file already has, is given up; one
  /// that could not be reached is tried again with the video's next try,
  /// and given up at the [lastTry]. The video never waits for them long,
  /// and never fails for them.
  Future<void> _subtitles(
    Download download,
    Uri video, {
    required bool lastTry,
  }) async {
    final now = _store.byId(_id);
    if (now == null) return;
    for (final subtitle in now.subtitles) {
      if (subtitle.state != DownloadSubtitleState.toFetch) continue;
      if (_stopped) return;
      void giveUp() =>
          _store.subtitleIs(subtitle.id, DownloadSubtitleState.givenUp);

      final url = Uri.tryParse(subtitle.url);
      final String path;
      try {
        path = download.subtitlePath(
          subtitle,
          separator: Platform.pathSeparator,
        );
      } on ArgumentError {
        giveUp();
        continue;
      }
      if (url == null) {
        giveUp();
        continue;
      }
      final part = File('$path$partSuffix');
      try {
        final response = await _client.download(
          url,
          part,
          maxBytes: maxSubtitleFileBytes,
          // The session of the video's server, for a file on that server.
          headers: _sameServer(url, video) ? _request.headers : const {},
          timeout: const Duration(seconds: 60),
          stallTimeout: _request.stallTimeout,
        );
        if (response.savedFrom == 0 &&
            subtitleKindOf(await fileHead(part, subtitleHeadBytes)) != null &&
            // Nothing that lies there is written over.
            await FileSystemEntity.type(path, followLinks: false) ==
                FileSystemEntityType.notFound) {
          await part.rename(path);
          _store.subtitleIs(subtitle.id, DownloadSubtitleState.saved);
        } else {
          await _remove(part);
          giveUp();
        }
      } on SafeHttpException catch (error) {
        await _remove(part);
        final passing =
            error.failure == SafeHttpFailure.timeout ||
            error.failure == SafeHttpFailure.network;
        // Stopped: it is as it was.
        if (_stopped) return;
        if (lastTry || !passing) giveUp();
      } on FileSystemException {
        await _remove(part);
        if (lastTry) giveUp();
      }
    }
  }

  static bool _sameServer(Uri a, Uri b) =>
      a.scheme == b.scheme && a.host == b.host && a.port == b.port;
}
