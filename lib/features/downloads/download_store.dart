import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/features/downloads/download_names.dart';
import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';

/// Where a download stands. Kept in the database by its place in this
/// list: add at the end only.
///
/// That a download is being fetched right now is not one of them: that is
/// known to the queue alone, and after a break every [queued] one is
/// simply taken up again.
enum DownloadState {
  /// Waiting for its turn, or being fetched.
  queued,

  /// Stopped by the user; what is on the disk stays.
  paused,

  /// Given up after it failed several times; [Download.error] says why.
  failed,

  /// Whole, and on the disk under its name.
  done,
}

/// Where a subtitle file of a download stands. Kept by its place in this
/// list: add at the end only.
enum DownloadSubtitleState {
  toFetch,
  saved,

  /// Not to be had (gone, too large, no subtitle file). The video does
  /// without it.
  givenUp,
}

/// A subtitle file to save with a video.
@immutable
class DownloadSubtitleRequest {
  const DownloadSubtitleRequest({required this.url, required this.serverName});

  /// Must come from the library, never from raw input.
  final String url;

  /// What its server calls the file.
  final String serverName;
}

/// How many subtitle files are saved with one video at most: a folder
/// may hold one for every language.
const maxSubtitlesOfAVideo = 40;

/// A video to save to the disk.
@immutable
class DownloadRequest {
  const DownloadRequest({
    required this.url,
    required this.serverName,
    required this.title,
    required this.label,
    this.year,
    this.season,
    this.episode,
    this.height,
    this.size,
    this.subtitles = const [],
  });

  /// The video's address, as the library has it and as playback and the
  /// history know the video.
  final String url;

  /// What its server calls the file. Only a name with a video's extension
  /// is taken.
  final String serverName;

  /// The film or show it belongs to, which names its folder on the disk.
  final String title;
  final int? year;

  /// What to call the video where it is shown: "The Bay · S1 · E2".
  final String label;

  final int? season;
  final int? episode;

  /// The height of its picture, if its name tells.
  final int? height;

  /// How large the index says it is.
  final int? size;

  final List<DownloadSubtitleRequest> subtitles;
}

/// A subtitle file of a [Download], saved beside the video.
@immutable
class DownloadSubtitle {
  const DownloadSubtitle({
    required this.id,
    required this.url,
    required this.name,
    required this.state,
  });

  final int id;
  final String url;

  /// Its file's name, in the folder of the video.
  final String name;
  final DownloadSubtitleState state;
}

/// A video that was saved to the disk, or is being saved.
@immutable
class Download {
  const Download({
    required this.id,
    required this.url,
    required this.label,
    required this.title,
    required this.root,
    required this.folder,
    required this.name,
    required this.received,
    required this.state,
    required this.addedAt,
    this.season,
    this.episode,
    this.height,
    this.size,
    this.validator,
    this.error,
    this.doneAt,
    this.subtitles = const [],
  });

  final int id;
  final String url;
  final String label;
  final String title;
  final int? season;
  final int? episode;
  final int? height;

  /// The downloads folder as it was when this was added. A change of the
  /// setting does not move what is there.
  final String root;

  /// The title's folder in [root], and the file's name in that. Both were
  /// made by `download_names.dart`.
  final String folder;
  final String name;

  /// How long the whole file is, once that is known.
  final int? size;

  /// How many bytes of it are on the disk and good.
  final int received;

  /// What the server called the version of the file those bytes are of;
  /// see `SafeHttpResponse.validator`.
  final String? validator;

  final DownloadState state;

  /// Why it failed, in plain English that is safe to show.
  final String? error;

  final DateTime addedAt;
  final DateTime? doneAt;
  final List<DownloadSubtitle> subtitles;

  /// Where the whole file lies, with [separator] between the parts.
  /// Throws an [ArgumentError] if what the database holds would lead out
  /// of [root]: a path is never made of names that are not safe ones.
  String path({required String separator}) =>
      downloadPath(root, folder, name, separator: separator);

  /// [path] as this system writes it: with the mark that parts the
  /// downloads folder itself.
  String get localPath => path(separator: localSeparator);

  /// The mark that parts the folders of [root]: this system's.
  String get localSeparator => root.contains(_backslash) ? _backslash : '/';

  static final _backslash = String.fromCharCode(0x5C);

  /// Where the file lies while it is being fetched.
  String partPath({required String separator}) =>
      '${path(separator: separator)}$partSuffix';

  /// Where the file of [subtitle] lies.
  String subtitlePath(DownloadSubtitle subtitle, {required String separator}) =>
      downloadPath(root, folder, subtitle.name, separator: separator);

  /// How much of it is there, from 0 to 1; `null` while its size is not
  /// known.
  double? get fraction {
    final size = this.size;
    if (size == null || size <= 0) return null;
    return (received / size).clamp(0, 1).toDouble();
  }
}

/// Reads and writes the downloads in the library database: what the user
/// asked to have on the disk, where each file lies, and how far it is.
///
/// It touches no file and fetches nothing; the queue does that
/// (`lib/features/downloads`). A row holds what it takes to show and to
/// play a video by itself, since the video may be gone from the index by
/// then and its server from the list.
///
/// Every value goes into SQL as a parameter, never as text.
class DownloadStore {
  DownloadStore(this._library, {DateTime Function() now = DateTime.now})
    : _clock = now;

  final LibraryDb _library;
  final DateTime Function() _clock;

  Database get _db => _library.db;

  static const _columns =
      'id, url, label, title, season, episode, height, root, folder, name, '
      'size, received, validator, state, error, added_at, done_at';

  /// Puts a video in the queue, to be saved in the downloads folder
  /// [root], and gives it and its subtitle files their names on the disk.
  ///
  /// Returns the download; the one that is there already if this video was
  /// asked for before, as it stands. `null` if the server's name for the
  /// file is not a video's: such a file is never saved.
  ///
  /// With [file], the id the index gives the video, the subtitle files
  /// the index found beside it come along, after those of [request].
  Download? add(DownloadRequest request, {required String root, int? file}) {
    final known = byUrl(request.url);
    if (known != null) return known;
    final wanted = savedVideoName(request.serverName);
    if (wanted == null) return null;
    final folder = titleFolderName(request.title, year: request.year);

    return _library.transaction(() {
      final taken = _namesIn(root, folder);
      final name = _free(wanted, taken);
      _db.execute(
        'INSERT INTO downloads (url, label, title, season, episode, height, '
        'root, folder, name, size, state, added_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          request.url,
          request.label,
          request.title,
          request.season,
          request.episode,
          request.height,
          root,
          folder,
          name,
          request.size,
          DownloadState.queued.index,
          _clock().millisecondsSinceEpoch,
        ],
      );
      final id = _db.lastInsertRowId;
      final seen = <String>{};
      final subtitles = [
        ...request.subtitles,
        if (file != null)
          for (final row in _db.select(
            'SELECT name, url FROM subtitles WHERE file = ? '
            'ORDER BY id LIMIT ?',
            [file, maxSubtitlesOfAVideo],
          ))
            DownloadSubtitleRequest(
              url: row['url'] as String,
              serverName: row['name'] as String,
            ),
      ];
      for (final subtitle in subtitles.take(maxSubtitlesOfAVideo)) {
        if (!seen.add(subtitle.url)) continue;
        final beside = subtitleNameBeside(
          name,
          serverVideo: request.serverName,
          serverSubtitle: subtitle.serverName,
        );
        // Not a subtitle file by its name: left on its server.
        if (beside == null) continue;
        _db.execute(
          'INSERT INTO download_subtitles (download, url, name) '
          'VALUES (?, ?, ?)',
          [id, subtitle.url, _free(beside, taken)],
        );
      }
      return byId(id)!;
    });
  }

  /// The names in use in the folder [folder] of [root], in lower case: a
  /// second file of a name would overwrite the first, and Windows takes
  /// "Film.mkv" and "film.mkv" for one name.
  Set<String> _namesIn(String root, String folder) {
    bool same(Object? a, String b) =>
        (a! as String).toLowerCase() == b.toLowerCase();
    final names = <String>{};
    for (final row in _db.select(
      'SELECT id, root, folder, name FROM downloads',
    )) {
      if (!same(row['root'], root) || !same(row['folder'], folder)) continue;
      names.add((row['name'] as String).toLowerCase());
      for (final subtitle in _db.select(
        'SELECT name FROM download_subtitles WHERE download = ?',
        [row['id']],
      )) {
        names.add((subtitle['name'] as String).toLowerCase());
      }
    }
    return names;
  }

  /// [wanted], or the first numbered form of it, that is not in [taken];
  /// it is in [taken] afterwards.
  static String _free(String wanted, Set<String> taken) {
    var name = wanted;
    for (var number = 2; !taken.add(name.toLowerCase()); number++) {
      name = numberedName(wanted, number);
    }
    return name;
  }

  /// Every download, the one asked for first first: the order of the
  /// queue.
  List<Download> all() => [
    for (final row in _db.select(
      'SELECT $_columns FROM downloads ORDER BY added_at, id',
    ))
      _download(row),
  ];

  Download? byId(int id) =>
      _one(_db.select('SELECT $_columns FROM downloads WHERE id = ?', [id]));

  /// The download of the video at [url], if it was ever asked for.
  Download? byUrl(String url) =>
      _one(_db.select('SELECT $_columns FROM downloads WHERE url = ?', [url]));

  /// The downloads among the videos at [urls], by address: what a title's
  /// page shows on the buttons of its videos.
  Map<String, Download> byUrls(Iterable<String> urls) => {
    for (final url in urls.toSet())
      if (byUrl(url) case final download?) url: download,
  };

  Download? _one(ResultSet rows) =>
      rows.isEmpty ? null : _download(rows.single);

  Download _download(Row row) => Download(
    id: row['id'] as int,
    url: row['url'] as String,
    label: row['label'] as String,
    title: row['title'] as String,
    season: row['season'] as int?,
    episode: row['episode'] as int?,
    height: row['height'] as int?,
    root: row['root'] as String,
    folder: row['folder'] as String,
    name: row['name'] as String,
    size: row['size'] as int?,
    received: row['received'] as int,
    validator: row['validator'] as String?,
    state: DownloadState.values[row['state'] as int],
    error: row['error'] as String?,
    addedAt: _time(row['added_at'] as int),
    doneAt: switch (row['done_at']) {
      final int at => _time(at),
      _ => null,
    },
    subtitles: [
      for (final subtitle in _db.select(
        'SELECT id, url, name, state FROM download_subtitles '
        'WHERE download = ? ORDER BY id',
        [row['id']],
      ))
        DownloadSubtitle(
          id: subtitle['id'] as int,
          url: subtitle['url'] as String,
          name: subtitle['name'] as String,
          state: DownloadSubtitleState.values[subtitle['state'] as int],
        ),
    ],
  );

  static DateTime _time(int milliseconds) =>
      DateTime.fromMillisecondsSinceEpoch(milliseconds);

  /// Notes how far a download is: [received] bytes of it are on the disk
  /// and good. With them, when the server said so, how long the whole file
  /// is and what it calls this version of it. Nothing happens to one that
  /// is whole.
  void progress(int id, int received, {int? size, String? validator}) {
    _db.execute(
      'UPDATE downloads SET received = ?1, size = ifnull(?2, size), '
      'validator = ifnull(?3, validator) WHERE id = ?4 AND state <> ?5',
      [received, size, validator, id, DownloadState.done.index],
    );
  }

  /// A body is about to be written to the file: behind its first [from]
  /// bytes, which stay, or from its start. Noted before the file changes,
  /// with what the server said of the file just now, as it said it: how
  /// long the whole of it is (if at all) and what it calls this version.
  /// So whatever the file holds afterwards is of the version named here.
  void saving(int id, {required int from, int? size, String? validator}) {
    _db.execute(
      'UPDATE downloads SET received = ?1, size = ?2, validator = ?3 '
      'WHERE id = ?4 AND state <> ?5',
      [from, size, validator, id, DownloadState.done.index],
    );
  }

  /// The file on the server is no longer the one that was being fetched:
  /// nothing of what is on the disk counts, and what the server called it
  /// and how long it was are forgotten.
  void startAgain(int id) {
    _db.execute(
      'UPDATE downloads SET received = 0, size = NULL, validator = NULL '
      'WHERE id = ?1 AND state <> ?2',
      [id, DownloadState.done.index],
    );
  }

  /// Stops a download that is waiting or being fetched. What is on the
  /// disk stays, to go on from.
  void pause(int id) =>
      _move(id, DownloadState.paused, from: const [DownloadState.queued]);

  /// Puts a download that was stopped or had failed back in the queue.
  void resume(int id) => _move(
    id,
    DownloadState.queued,
    from: const [DownloadState.paused, DownloadState.failed],
  );

  /// Gives a download up, with why in plain English ([message] is shown,
  /// so it must hold no address and no secret).
  void fail(int id, String message) => _move(
    id,
    DownloadState.failed,
    from: const [DownloadState.queued, DownloadState.paused],
    error: message,
  );

  void _move(
    int id,
    DownloadState to, {
    required List<DownloadState> from,
    String? error,
  }) {
    _db.execute(
      'UPDATE downloads SET state = ?1, error = ?2 WHERE id = ?3 '
      'AND state IN (${List.filled(from.length, '?').join(', ')})',
      [to.index, error, id, for (final state in from) state.index],
    );
  }

  /// The file is whole, [size] bytes long, and lies under its name.
  void finish(int id, {required int size}) {
    _db.execute(
      'UPDATE downloads SET state = ?1, size = ?2, received = ?2, '
      'error = NULL, done_at = ?3 WHERE id = ?4 AND state <> ?1',
      [DownloadState.done.index, size, _clock().millisecondsSinceEpoch, id],
    );
  }

  /// Notes what became of a subtitle file.
  void subtitleIs(int subtitle, DownloadSubtitleState state) {
    _db.execute('UPDATE download_subtitles SET state = ? WHERE id = ?', [
      state.index,
      subtitle,
    ]);
  }

  /// Takes a download out, whatever its state, and returns it as it was,
  /// so that whoever asked can remove its files; `null` if there is none.
  Download? remove(int id) => _library.transaction(() {
    final download = byId(id);
    if (download == null) return null;
    _db.execute('DELETE FROM downloads WHERE id = ?', [id]);
    return download;
  });
}
