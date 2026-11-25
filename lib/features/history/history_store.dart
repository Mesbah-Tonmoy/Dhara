import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/features/home/home_store.dart';
import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';

/// A video that was watched, as the history keeps it: the last time only.
@immutable
class WatchedVideo {
  const WatchedVideo({
    required this.url,
    required this.watchedAt,
    required this.position,
    required this.duration,
    required this.finished,
  });

  /// As it was played; server-controlled text.
  final String url;
  final DateTime watchedAt;

  /// Where it was left that time; the whole [duration] if it was watched
  /// to the end.
  final Duration position;
  final Duration duration;
  final bool finished;
}

/// Reads and writes the watch history in the library database: which
/// videos were watched, when, and how far.
///
/// The player writes it together with the resume positions (see
/// `ResumeStore`). A video is known by its URL, so one played from a
/// pasted address is kept too.
///
/// Every value goes into SQL as a parameter, never as text.
class HistoryStore {
  HistoryStore(this._library, {DateTime Function() now = DateTime.now})
    : _clock = now;

  /// How many videos the history keeps; older ones are dropped by [trim].
  static const maxEntries = 5000;

  final LibraryDb _library;
  final DateTime Function() _clock;

  Database get _db => _library.db;

  /// Notes that [url] was watched just now (or [at]) up to [positionMs];
  /// replaces what was known about it.
  void record(
    String url, {
    required int positionMs,
    required int durationMs,
    required bool finished,
    int? at,
  }) {
    _db
      ..execute(
        'INSERT INTO watch_history '
        '(url, watched_at, position_ms, duration_ms, finished) '
        'VALUES (?1, ?2, ?3, ?4, ?5) ON CONFLICT (url) DO UPDATE SET '
        'watched_at = excluded.watched_at, '
        'position_ms = excluded.position_ms, '
        'duration_ms = excluded.duration_ms, finished = excluded.finished',
        [
          url,
          at ?? _clock().millisecondsSinceEpoch,
          // Watched to the end: nothing is left of it.
          if (finished) durationMs else positionMs,
          durationMs,
          if (finished) 1 else 0,
        ],
      )
      // Watched again: that it was once taken out no longer counts.
      ..execute('DELETE FROM history_gone WHERE url = ?', [url]);
  }

  /// What was watched, the latest first.
  List<WatchedVideo> entries({int limit = 100, int offset = 0}) => [
    for (final row in _db.select(
      'SELECT url, watched_at, position_ms, duration_ms, finished '
      'FROM watch_history ORDER BY watched_at DESC, url LIMIT ? OFFSET ?',
      [limit, offset],
    ))
      WatchedVideo(
        url: row['url'] as String,
        watchedAt: DateTime.fromMillisecondsSinceEpoch(
          row['watched_at'] as int,
        ),
        position: Duration(milliseconds: row['position_ms'] as int),
        duration: Duration(milliseconds: row['duration_ms'] as int),
        finished: row['finished'] == 1,
      ),
  ];

  int count() =>
      _db.select('SELECT count(*) AS n FROM watch_history').single['n'] as int;

  /// Takes [url] out of the history. Its resume position is not touched.
  void remove(String url) {
    _db.execute('DELETE FROM watch_history WHERE url = ?', [url]);
    _noteGone(url);
  }

  /// Empties the history. Resume positions are not touched.
  void clear() {
    _db.execute('DELETE FROM watch_history');
    _noteCleared();
  }

  /// When the whole history was cleared last, in milliseconds; 0 if it
  /// never was.
  int get clearedAt => switch (_db.select(
    "SELECT value FROM marks WHERE name = 'history_cleared_at'",
  )) {
    final rows when rows.isNotEmpty => rows.single['value'] as int,
    _ => 0,
  };

  /// Notes that [url] was taken out just now, so that a copy of the app
  /// on another PC that still has it takes it out too, and does not bring
  /// it back (see `SyncStore`).
  void _noteGone(String url) => _db.execute(
    'INSERT INTO history_gone (url, gone_at) VALUES (?1, ?2) '
    'ON CONFLICT (url) DO UPDATE SET gone_at = excluded.gone_at',
    [url, _clock().millisecondsSinceEpoch],
  );

  /// Notes that the whole history was cleared just now. What was taken
  /// out one by one before needs no note any more.
  void _noteCleared() => _db
    ..execute(
      "INSERT INTO marks (name, value) VALUES ('history_cleared_at', ?1) "
      'ON CONFLICT (name) DO UPDATE SET value = excluded.value',
      [_clock().millisecondsSinceEpoch],
    )
    ..execute('DELETE FROM history_gone');

  /// Drops all but the [keep] most recently watched videos and returns
  /// how many were dropped.
  int trim({int keep = maxEntries}) {
    _db.execute(
      'DELETE FROM watch_history WHERE url NOT IN '
      '(SELECT url FROM watch_history ORDER BY watched_at DESC LIMIT ?)',
      [keep],
    );
    return _db.updatedRows;
  }
}

/// A video of the history with what the library knows about it, for the
/// History page.
@immutable
class HistoryItem {
  const HistoryItem({
    required this.video,
    this.title,
    this.fileName,
    this.sourceId,
    this.season,
    this.episode,
    this.episodeName,
    this.stillPath,
    this.otherCopies = const [],
  });

  /// When and how far it was watched. Its position is where the player
  /// would go on, if it still can.
  final WatchedVideo video;

  /// The film or show it is a copy of; `null` for a video that is not in
  /// the index (played from a pasted address) or is neither.
  final TitleCard? title;

  /// Its name in the index and the source it is on, if it is there.
  /// Server-controlled text.
  final String? fileName;
  final String? sourceId;
  final int? season;
  final int? episode;
  final String? episodeName;
  final String? stillPath;

  /// The addresses of the other copies of this film or episode that were
  /// watched before this one: a video that went on from another server
  /// (or was watched there another day) is in the history once, as the
  /// copy watched last.
  final List<String> otherCopies;
}

/// The history with titles, and the changes the History page makes.
extension HistoryPage on HistoryStore {
  /// The [limit] videos watched last, the latest first, each with its
  /// title if it has one. [sourceIds] are the enabled sources: a title's
  /// card counts only their videos (the history itself lists everything).
  ///
  /// The history is kept by address, and a film on three servers has
  /// three. Here each film and each episode is listed once, as the copy
  /// watched last; the others are its [HistoryItem.otherCopies]. Trailers,
  /// samples and videos that are in no title stay one each.
  List<HistoryItem> items({
    required Iterable<String> sourceIds,
    int limit = 300,
  }) {
    final rows = _db.select(
      'SELECT h.url, h.watched_at, h.finished, h.duration_ms, '
      // What can be resumed is where the player would go on.
      'ifnull(p.position_ms, h.position_ms) AS position_ms, '
      'f.name, s.source_id, m.title, m.season, m.episode, m.extra, '
      'coalesce(e.name, m.episode_name) AS episode_name, e.still_path '
      'FROM (SELECT * FROM watch_history ORDER BY watched_at DESC LIMIT ?) h '
      'LEFT JOIN playback p ON p.url = h.url '
      // By the short number of the address first: that is what is indexed.
      'LEFT JOIN files f ON f.id = (SELECT min(id) FROM files '
      'WHERE url_key = dhara_url_key(h.url) AND $fileUrlAloneSql = h.url) '
      'LEFT JOIN folders d ON d.id = f.folder '
      'LEFT JOIN sources s ON s.id = d.source '
      'LEFT JOIN file_meta m ON m.file = f.id '
      'LEFT JOIN episodes e ON e.title = m.title AND e.season = m.season '
      'AND e.episode = m.episode '
      'ORDER BY h.watched_at DESC, h.url',
      [limit],
    );
    final titles = {
      for (final card in HomeStore(_library, sourceIds: sourceIds).cards(
        {
          for (final row in rows)
            if (row['title'] case final int title) title,
        }.toList(),
        whateverItsState: true,
        evenWithoutVideos: true,
      ))
        card.id: card,
    };
    // The rows come latest first: the first of a video is the one to
    // show, and the later ones are its other copies.
    final copies = <String, List<String>>{};
    final shown = <Row>[];
    for (final row in rows) {
      final title = row['title'];
      final video = title == null || row['extra'] != null
          ? null
          : '$title|${row['season']}|${row['episode']}';
      final others = video == null ? null : copies[video];
      if (others != null) {
        others.add(row['url'] as String);
        continue;
      }
      if (video != null) copies[video] = [];
      shown.add(row);
    }
    return [
      for (final row in shown)
        HistoryItem(
          otherCopies: row['title'] == null || row['extra'] != null
              ? const []
              : copies['${row['title']}|${row['season']}|${row['episode']}']!,
          video: WatchedVideo(
            url: row['url'] as String,
            watchedAt: DateTime.fromMillisecondsSinceEpoch(
              row['watched_at'] as int,
            ),
            position: Duration(milliseconds: row['position_ms'] as int),
            duration: Duration(milliseconds: row['duration_ms'] as int),
            finished: row['finished'] == 1,
          ),
          title: titles[row['title']],
          fileName: row['name'] as String?,
          sourceId: row['source_id'] as String?,
          season: row['season'] as int?,
          episode: row['episode'] as int?,
          episodeName: row['episode_name'] as String?,
          stillPath: row['still_path'] as String?,
        ),
    ];
  }

  /// Takes [url] out of the history and forgets where it was left, so that
  /// it does not come back as something to continue. With [otherCopies]
  /// (see [HistoryItem.otherCopies]), those go with it: the video would
  /// otherwise be back in the list as the copy watched before.
  void forget(String url, {List<String> otherCopies = const []}) =>
      _library.transaction(() {
        for (final each in [url, ...otherCopies]) {
          _db
            ..execute('DELETE FROM watch_history WHERE url = ?', [each])
            ..execute('DELETE FROM playback WHERE url = ?', [each]);
          _noteGone(each);
        }
      });

  /// Empties the history and forgets every position.
  void forgetAll() => _library.transaction(() {
    _db
      ..execute('DELETE FROM watch_history')
      ..execute('DELETE FROM playback');
    _noteCleared();
  });
}
