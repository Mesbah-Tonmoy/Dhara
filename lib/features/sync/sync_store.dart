import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/features/history/history_store.dart';
import 'package:dhara/features/sync/sync_file.dart';
import 'package:sqlite3/sqlite3.dart';

/// The server an address lies on: scheme, host and port. Only videos on
/// a server of the source list go into a sync file or are taken from one.
String syncServerOf(Uri url) => '${url.scheme}://${url.host}:${url.port}';

/// What merging the files of other copies changed in this library.
class SyncMerged {
  const SyncMerged({this.history = 0, this.myList = 0, this.waiting = 0});

  /// How many videos of the history were added, changed or taken out.
  final int history;

  /// How many titles were put on My List or taken off it.
  final int myList;

  /// How many titles another copy has on its list that this library does
  /// not have (yet). They are looked for again at every merge.
  final int waiting;

  bool get changedAnything => history > 0 || myList > 0;
}

/// Writes out what this copy of the app knows of My List and the watch
/// history ([export]), and takes in what other copies wrote ([merge]).
///
/// Of two states of one thing the one that changed later holds, whichever
/// copy it comes from, and "taken out" is a state like any other. So it
/// does not matter how often or in which order files are merged: the
/// same files always give the same library. It rests on the clocks of the
/// PCs being roughly right.
///
/// Every value goes into SQL as a parameter, never as text.
class SyncStore {
  SyncStore(this._library, {DateTime Function() now = DateTime.now})
    : _clock = now;

  /// How long it is remembered that something was taken out. A copy that
  /// was not opened for longer than this can bring such a thing back.
  static const keepGoneFor = Duration(days: 180);

  /// A time further ahead of this PC's clock than this is another PC's
  /// wrong clock: such an entry would win against everything, for ever.
  static const _clockSlack = Duration(days: 1);

  final LibraryDb _library;
  final DateTime Function() _clock;

  Database get _db => _library.db;

  /// What this copy knows, as the file the copy called [device] writes.
  /// Only videos on one of [servers] (see [syncServerOf]) are in it: what
  /// was played from a pasted address stays on this PC.
  SyncFile export({required String device, required Set<String> servers}) {
    final now = _clock().millisecondsSinceEpoch;
    final keepFrom = now - keepGoneFor.inMilliseconds;
    // What was taken out long ago needs no note any more.
    _db
      ..execute('DELETE FROM history_gone WHERE gone_at < ?', [keepFrom])
      ..execute('DELETE FROM my_list_gone WHERE gone_at < ?', [keepFrom]);

    bool onServer(String address) {
      final url = Uri.tryParse(address);
      return url != null && servers.contains(syncServerOf(url));
    }

    return SyncFile(
      device: device,
      writtenAt: now,
      historyClearedAt: HistoryStore(_library).clearedAt,
      history: [
        for (final row in _db.select(
          'SELECT url, watched_at, position_ms, duration_ms, finished '
          'FROM watch_history ORDER BY watched_at DESC, url',
        ))
          if (onServer(row['url'] as String))
            SyncedWatch(
              url: row['url'] as String,
              at: row['watched_at'] as int,
              positionMs: row['position_ms'] as int,
              durationMs: row['duration_ms'] as int,
              finished: row['finished'] == 1,
            ),
        for (final row in _db.select(
          'SELECT url, gone_at FROM history_gone ORDER BY gone_at DESC, url',
        ))
          if (onServer(row['url'] as String))
            SyncedWatch(
              url: row['url'] as String,
              at: row['gone_at'] as int,
              gone: true,
            ),
      ],
      myList: [
        for (final row in _db.select(
          'SELECT m.title, m.added_at AS at, 0 AS gone, t.kind, t.tmdb_id, '
          't.name, t.year FROM my_list m JOIN titles t ON t.id = m.title '
          'UNION ALL '
          'SELECT g.title, g.gone_at, 1, t.kind, t.tmdb_id, t.name, t.year '
          'FROM my_list_gone g JOIN titles t ON t.id = g.title '
          'ORDER BY at DESC, title',
        ))
          if (_named(row) case final title?)
            SyncedListing(
              title: title,
              at: row['at'] as int,
              gone: row['gone'] == 1,
            ),
      ],
    );
  }

  /// A title of this library, named so that another copy can find its
  /// own entry for it; `null` if it has nothing to be found by.
  SyncedTitle? _named(Row row) {
    final keys = [
      for (final key in _db.select(
        'SELECT key FROM title_keys WHERE title = ? ORDER BY key LIMIT 32',
        [row['title']],
      ))
        key['key'] as String,
    ];
    final tmdb = row['tmdb_id'] as int?;
    if (tmdb == null && keys.isEmpty) return null;
    return SyncedTitle(
      kind: row['kind'] as int,
      tmdbId: tmdb,
      keys: keys,
      name: row['name'] as String,
      year: row['year'] as int?,
    );
  }

  /// Takes in what other copies wrote ([files], as [readSyncFile] gave
  /// them), all in one transaction, and says what that changed.
  SyncMerged merge(List<SyncFile> files) => _library.transaction(() {
    final latest = _clock().add(_clockSlack).millisecondsSinceEpoch;
    final history = _mergeHistory(files, latest);
    final (myList, waiting) = _mergeList(files, latest);
    return SyncMerged(history: history, myList: myList, waiting: waiting);
  });

  int _mergeHistory(List<SyncFile> files, int latest) {
    var changed = 0;

    // A history that was cleared elsewhere, later than here.
    var cleared = HistoryStore(_library).clearedAt;
    for (final file in files) {
      final theirs = file.historyClearedAt;
      if (theirs > cleared && theirs <= latest) cleared = theirs;
    }
    if (cleared > HistoryStore(_library).clearedAt) {
      _db.execute('DELETE FROM watch_history WHERE watched_at <= ?', [cleared]);
      changed += _db.updatedRows;
      _db
        ..execute('DELETE FROM playback WHERE updated_at <= ?', [cleared])
        ..execute('DELETE FROM history_gone WHERE gone_at <= ?', [cleared])
        ..execute(
          "INSERT INTO marks (name, value) VALUES ('history_cleared_at', ?1) "
          'ON CONFLICT (name) DO UPDATE SET value = excluded.value',
          [cleared],
        );
    }

    // Of what the files say about one video, the latest.
    final newest = <String, SyncedWatch>{};
    for (final file in files) {
      for (final watch in file.history) {
        if (watch.at <= cleared || watch.at > latest) continue;
        final known = newest[watch.url];
        if (known == null || watch.at > known.at) newest[watch.url] = watch;
      }
    }

    for (final watch in newest.values) {
      final here = _db.select(
        'SELECT (SELECT watched_at FROM watch_history WHERE url = ?1) AS at, '
        '(SELECT gone_at FROM history_gone WHERE url = ?1) AS gone_at',
        [watch.url],
      ).single;
      final at = here['at'] as int? ?? 0;
      final goneAt = here['gone_at'] as int? ?? 0;
      // What this copy knows is as new or newer: it stays.
      if (watch.at <= at || watch.at <= goneAt) continue;

      if (watch.gone) {
        _db
          ..execute('DELETE FROM watch_history WHERE url = ?', [watch.url])
          ..execute(
            'DELETE FROM playback WHERE url = ?1 AND updated_at <= ?2',
            [watch.url, watch.at],
          )
          ..execute(
            'INSERT INTO history_gone (url, gone_at) VALUES (?1, ?2) '
            'ON CONFLICT (url) DO UPDATE SET gone_at = excluded.gone_at',
            [watch.url, watch.at],
          );
        // Nothing to take out is nothing changed.
        if (at > 0) changed++;
        continue;
      }

      _db
        ..execute(
          'INSERT INTO watch_history '
          '(url, watched_at, position_ms, duration_ms, finished) '
          'VALUES (?1, ?2, ?3, ?4, ?5) ON CONFLICT (url) DO UPDATE SET '
          'watched_at = excluded.watched_at, '
          'position_ms = excluded.position_ms, '
          'duration_ms = excluded.duration_ms, finished = excluded.finished',
          [
            watch.url,
            watch.at,
            watch.positionMs,
            watch.durationMs,
            if (watch.finished) 1 else 0,
          ],
        )
        ..execute('DELETE FROM history_gone WHERE url = ?', [watch.url]);
      // Where it is resumed from follows: nowhere after it was watched
      // to the end, else where it was left that time.
      if (watch.finished || watch.positionMs <= 0 || watch.durationMs <= 0) {
        _db.execute(
          'DELETE FROM playback WHERE url = ?1 AND updated_at <= ?2',
          [watch.url, watch.at],
        );
      } else {
        _db.execute(
          'INSERT INTO playback (url, position_ms, duration_ms, updated_at) '
          'VALUES (?1, ?2, ?3, ?4) ON CONFLICT (url) DO UPDATE SET '
          'position_ms = excluded.position_ms, '
          'duration_ms = excluded.duration_ms, '
          'updated_at = excluded.updated_at '
          'WHERE excluded.updated_at > playback.updated_at',
          [watch.url, watch.positionMs, watch.durationMs, watch.at],
        );
      }
      changed++;
    }
    return changed;
  }

  /// Returns how many titles were put on the list or taken off, and how
  /// many are on another copy's list that this library does not have.
  (int, int) _mergeList(List<SyncFile> files, int latest) {
    // Of what the files say about one title of this library, the latest.
    final newest = <int, SyncedListing>{};
    // The same for titles this library does not have (yet). Nothing is
    // kept of them: the files stay where they are, so such a title is
    // found by a later merge, once the library has it.
    final unknown = <String, SyncedListing>{};
    for (final file in files) {
      for (final listing in file.myList) {
        if (listing.at > latest) continue;
        final title = _titleFor(listing.title);
        if (title == null) {
          final name = _nameOf(listing.title);
          final known = unknown[name];
          if (known == null || listing.at > known.at) unknown[name] = listing;
          continue;
        }
        final known = newest[title];
        if (known == null || listing.at > known.at) newest[title] = listing;
      }
    }
    final waiting = unknown.values.where((listing) => !listing.gone).length;

    var changed = 0;
    for (final MapEntry(key: title, value: listing) in newest.entries) {
      final here = _db.select(
        'SELECT (SELECT added_at FROM my_list WHERE title = ?1) AS at, '
        '(SELECT gone_at FROM my_list_gone WHERE title = ?1) AS gone_at',
        [title],
      ).single;
      final at = here['at'] as int? ?? 0;
      final goneAt = here['gone_at'] as int? ?? 0;
      if (listing.at <= at || listing.at <= goneAt) continue;

      if (listing.gone) {
        _db
          ..execute('DELETE FROM my_list WHERE title = ?', [title])
          ..execute(
            'INSERT INTO my_list_gone (title, gone_at) VALUES (?1, ?2) '
            'ON CONFLICT (title) DO UPDATE SET gone_at = excluded.gone_at',
            [title, listing.at],
          );
        if (at > 0) changed++;
      } else {
        _db
          ..execute(
            'INSERT INTO my_list (title, added_at) VALUES (?1, ?2) '
            'ON CONFLICT (title) DO UPDATE SET added_at = excluded.added_at',
            [title, listing.at],
          )
          ..execute('DELETE FROM my_list_gone WHERE title = ?', [title]);
        // It was on the list already: only since when is new.
        if (at == 0) changed++;
      }
    }
    return (changed, waiting);
  }

  /// The title of this library that [named] is: the one with its TMDB id,
  /// else one a file name of it leads to, unless that one is known to be
  /// another film (it has another TMDB id). `null` if there is none.
  int? _titleFor(SyncedTitle named) {
    final tmdb = named.tmdbId;
    if (tmdb != null) {
      final rows = _db.select(
        'SELECT id FROM titles WHERE kind = ? AND tmdb_id = ?',
        [named.kind, tmdb],
      );
      if (rows.isNotEmpty) return rows.first['id'] as int;
    }
    for (final key in named.keys) {
      final rows = _db.select(
        'SELECT t.id FROM title_keys k JOIN titles t ON t.id = k.title '
        'WHERE k.key = ?1 AND t.kind = ?2 '
        'AND (t.tmdb_id IS NULL OR ?3 IS NULL OR t.tmdb_id = ?3)',
        [key, named.kind, tmdb],
      );
      if (rows.isNotEmpty) return rows.first['id'] as int;
    }
    return null;
  }

  /// One name for a title this library does not have, to count it once
  /// however many files name it.
  static String _nameOf(SyncedTitle named) => switch (named.tmdbId) {
    final int tmdb => 'tmdb:${named.kind}:$tmdb',
    null => 'key:${named.kind}:${named.keys.first}',
  };
}
