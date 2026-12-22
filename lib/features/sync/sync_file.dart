import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

/// A film or show, named so that another copy of the app can find its own
/// entry for it: by its TMDB id if it has one, and by the names its files
/// give it (the keys of the library, such as `m|vivarium|2019`).
///
/// The number a library gives a title is its own and says nothing on
/// another PC.
class SyncedTitle {
  const SyncedTitle({
    required this.kind,
    this.tmdbId,
    this.keys = const [],
    this.name = '',
    this.year,
  });

  /// 0 for a film, 1 for a show.
  final int kind;
  final int? tmdbId;
  final List<String> keys;

  /// For showing it while this PC's library does not have it.
  final String name;
  final int? year;
}

/// A title on My List, or one that was taken off it.
class SyncedListing {
  const SyncedListing({
    required this.title,
    required this.at,
    this.gone = false,
  });

  final SyncedTitle title;

  /// When it was put on the list, or taken off (milliseconds).
  final int at;

  /// Taken off.
  final bool gone;
}

/// A video that was watched, with where it was left, or one that was taken
/// out of the history. Where a video is to be resumed from is this too:
/// the place it was left at when it was watched last, unless it was
/// watched to the end.
class SyncedWatch {
  const SyncedWatch({
    required this.url,
    required this.at,
    this.gone = false,
    this.positionMs = 0,
    this.durationMs = 0,
    this.finished = false,
  });

  final String url;

  /// When it was watched last, or taken out.
  final int at;
  final bool gone;
  final int positionMs;
  final int durationMs;
  final bool finished;
}

/// What one copy of the app knows of what its user did: My List and the
/// watch history (which says where each video was left), with when each
/// of them last changed, so that copies can tell which of two is the newer.
///
/// Every copy writes one file of its own into the sync folder and reads
/// the others'. What was removed stays in it, marked as gone, or another
/// copy would bring it back.
class SyncFile {
  const SyncFile({
    required this.device,
    required this.writtenAt,
    this.historyClearedAt = 0,
    this.history = const [],
    this.myList = const [],
  });

  /// The copy that wrote it: a name made up at random, which says nothing
  /// about the PC or its user.
  final String device;
  final int writtenAt;

  /// When the whole history was cleared last; 0 if never. Whatever was
  /// watched before that is gone.
  final int historyClearedAt;
  final List<SyncedWatch> history;
  final List<SyncedListing> myList;
}

/// Whether two files say the same, whenever each was written: then the
/// one that lies in the folder need not be written again.
bool saysTheSame(SyncFile a, SyncFile b) {
  if (a.device != b.device ||
      a.historyClearedAt != b.historyClearedAt ||
      a.history.length != b.history.length ||
      a.myList.length != b.myList.length) {
    return false;
  }
  for (var at = 0; at < a.history.length; at++) {
    final one = a.history[at];
    final other = b.history[at];
    if (one.url != other.url ||
        one.at != other.at ||
        one.gone != other.gone ||
        one.positionMs != other.positionMs ||
        one.durationMs != other.durationMs ||
        one.finished != other.finished) {
      return false;
    }
  }
  for (var at = 0; at < a.myList.length; at++) {
    final one = a.myList[at];
    final other = b.myList[at];
    if (one.at != other.at ||
        one.gone != other.gone ||
        one.title.kind != other.title.kind ||
        one.title.tmdbId != other.title.tmdbId ||
        one.title.name != other.title.name ||
        one.title.year != other.title.year ||
        one.title.keys.join('\n') != other.title.keys.join('\n')) {
      return false;
    }
  }
  return true;
}

/// The name of the file the copy called [device] writes.
String syncFileName(String device) => 'dhara-sync-$device.json.gz';

/// The copy a file in the sync folder says it is of, by its name; `null`
/// if the name is not one a copy of the app gives its file.
String? syncDeviceOf(String fileName) => RegExp(
  r'^dhara-sync-([a-z0-9-]{8,64})\.json\.gz$',
).firstMatch(fileName)?[1];

/// Whether [device] is a name a copy can have.
bool isSyncDevice(String device) =>
    RegExp(r'^[a-z0-9-]{8,64}$').hasMatch(device);

/// The most a sync file may be: as it lies in the folder, and unpacked
/// (the most rows a file may hold come to less than that).
const maxSyncFileBytes = 16 * 1024 * 1024;
const maxSyncUnpackedBytes = 32 * 1024 * 1024;

/// The most other copies whose files are read from one place in one sync.
/// Nobody has that many PCs; files beyond it are counted and not read, so
/// that a folder full of them does not fill the memory.
const maxSyncCopies = 32;

/// The most rows of one kind that are taken from a file. A copy keeps
/// 5,000 watched videos; what was removed is kept besides, for a while.
const maxSyncRows = 50000;

const _maxUrl = 4096;
const _maxTime = 4102444800000 * 2; // far beyond the year 2100
const _maxLength = 30 * 24 * 60 * 60 * 1000; // of a video: a month
const _maxId = 0x7fffffffffff;
const _maxKeys = 32;
const _maxKey = 400;
const _maxName = 400;
const _minYear = 1870;
const _maxYear = 2200;

/// [file] as the bytes of its file: JSON, packed with gzip.
///
///     {"dhara_sync": 1, "device": "…", "written_at": …,
///      "history_cleared_at": …,
///      "history": [[url, at, gone, position_ms, duration_ms, finished], …],
///      "my_list": [{"kind": 0, "tmdb": 123, "keys": ["m|…"], "name": "…",
///                   "year": 2019, "at": …, "gone": 0}, …]}
List<int> writeSyncFile(SyncFile file) {
  int flag(bool value) => value ? 1 : 0;
  return gzip.encode(
    utf8.encode(
      jsonEncode({
        'dhara_sync': 1,
        'device': file.device,
        'written_at': file.writtenAt,
        'history_cleared_at': file.historyClearedAt,
        'history': [
          for (final row in file.history)
            [
              row.url,
              row.at,
              flag(row.gone),
              row.positionMs,
              row.durationMs,
              flag(row.finished),
            ],
        ],
        'my_list': [
          for (final row in file.myList)
            {
              'kind': row.title.kind,
              'tmdb': ?row.title.tmdbId,
              'keys': row.title.keys,
              'name': row.title.name,
              'year': ?row.title.year,
              'at': row.at,
              'gone': flag(row.gone),
            },
        ],
      }),
    ),
  );
}

/// Why a file in the sync folder was not taken.
enum SyncFileProblem {
  /// It is not a sync file of the app: another file, a damaged one, one
  /// that is still being brought over.
  notASyncFile,

  /// It was written by a newer version of the app, in a form this one
  /// does not read.
  newerKind,

  /// It is larger than a sync file may be.
  tooLarge,
}

/// What [readSyncFile] made of a file.
class SyncFileRead {
  const SyncFileRead.taken(SyncFile this.file, {this.leftOut = 0})
    : problem = null;
  const SyncFileRead.refused(SyncFileProblem this.problem)
    : file = null,
      leftOut = 0;

  final SyncFile? file;
  final SyncFileProblem? problem;

  /// How many of its rows were not taken: a video that lies on no server
  /// of this copy's source list, or a row that is not what a row may be.
  final int leftOut;
}

/// Reads a sync file another copy of the app wrote.
///
/// It is untrusted input: it comes out of a folder other programs write
/// to. It is unpacked within a limit and taken apart strictly: every
/// value has to be of its type and within its range, and a video's
/// address is only taken if it is an http(s) address for which
/// [isOnSource] holds, that is, if it lies on a server of the source
/// list. A row that fails is left out and counted; a file that is not of
/// the shape at all is refused whole.
///
/// Never throws for anything the bytes hold.
SyncFileRead readSyncFile(
  List<int> bytes, {
  required bool Function(Uri url) isOnSource,
}) {
  const notOne = SyncFileRead.refused(SyncFileProblem.notASyncFile);
  const tooLarge = SyncFileRead.refused(SyncFileProblem.tooLarge);
  if (bytes.isEmpty) return notOne;
  if (bytes.length > maxSyncFileBytes) return tooLarge;

  final Uint8List? unpacked;
  try {
    unpacked = _unpack(bytes, maxSyncUnpackedBytes);
  } on FormatException {
    return notOne;
  }
  if (unpacked == null) return tooLarge;

  final Object? all;
  try {
    all = jsonDecode(utf8.decode(unpacked));
  } on FormatException {
    return notOne;
  }
  if (all is! Map<String, Object?>) return notOne;
  final kind = all['dhara_sync'];
  if (kind is! int || kind < 1) return notOne;
  if (kind > 1) return const SyncFileRead.refused(SyncFileProblem.newerKind);

  final device = all['device'];
  final writtenAt = _time(all['written_at']);
  final cleared = all['history_cleared_at'];
  final history = all['history'];
  final myList = all['my_list'];
  if (device is! String ||
      !isSyncDevice(device) ||
      writtenAt == null ||
      cleared is! int ||
      cleared < 0 ||
      cleared > _maxTime ||
      history is! List<Object?> ||
      myList is! List<Object?>) {
    return notOne;
  }
  if (history.length > maxSyncRows || myList.length > maxSyncRows) {
    return tooLarge;
  }

  var leftOut = 0;
  String? address(Object? value) {
    if (value is! String || value.isEmpty || value.length > _maxUrl) {
      return null;
    }
    final url = Uri.tryParse(value);
    if (url == null ||
        (url.scheme != 'http' && url.scheme != 'https') ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        !isOnSource(url)) {
      return null;
    }
    return value;
  }

  final takenHistory = <SyncedWatch>[];
  for (final row in history) {
    final watch = _watch(row, address);
    watch == null ? leftOut++ : takenHistory.add(watch);
  }
  final takenList = <SyncedListing>[];
  for (final row in myList) {
    final listing = _listing(row);
    listing == null ? leftOut++ : takenList.add(listing);
  }
  return SyncFileRead.taken(
    SyncFile(
      device: device,
      writtenAt: writtenAt,
      historyClearedAt: cleared,
      history: takenHistory,
      myList: takenList,
    ),
    leftOut: leftOut,
  );
}

SyncedWatch? _watch(Object? row, String? Function(Object?) address) {
  if (row is! List<Object?> || row.length < 6) return null;
  final url = address(row[0]);
  final at = _time(row[1]);
  final gone = _flag(row[2]);
  final position = _length(row[3]);
  final duration = _length(row[4]);
  final finished = _flag(row[5]);
  if (url == null ||
      at == null ||
      gone == null ||
      position == null ||
      duration == null ||
      finished == null) {
    return null;
  }
  return SyncedWatch(
    url: url,
    at: at,
    gone: gone,
    positionMs: position,
    durationMs: duration,
    finished: finished,
  );
}

SyncedListing? _listing(Object? row) {
  if (row is! Map<String, Object?>) return null;
  final kind = row['kind'];
  final tmdb = row['tmdb'];
  final keys = row['keys'];
  final name = row['name'];
  final year = row['year'];
  final at = _time(row['at']);
  final gone = _flag(row['gone']);
  if (kind is! int ||
      (kind != 0 && kind != 1) ||
      (tmdb != null && (tmdb is! int || tmdb < 1 || tmdb > _maxId)) ||
      keys is! List<Object?> ||
      keys.length > _maxKeys ||
      name is! String ||
      (year != null && (year is! int || year < _minYear || year > _maxYear)) ||
      at == null ||
      gone == null) {
    return null;
  }
  final takenKeys = <String>[];
  for (final key in keys) {
    if (key is! String || key.isEmpty || key.length > _maxKey) return null;
    takenKeys.add(key);
  }
  // Something another copy can find it by.
  if (tmdb == null && takenKeys.isEmpty) return null;
  return SyncedListing(
    title: SyncedTitle(
      kind: kind,
      tmdbId: tmdb as int?,
      keys: takenKeys,
      name: name.length <= _maxName ? name : name.substring(0, _maxName),
      year: year as int?,
    ),
    at: at,
    gone: gone,
  );
}

/// A time in milliseconds, if [value] is one that can be.
int? _time(Object? value) =>
    value is int && value > 0 && value <= _maxTime ? value : null;

/// A position in a video or its length, in milliseconds.
int? _length(Object? value) =>
    value is int && value >= 0 && value <= _maxLength ? value : null;

bool? _flag(Object? value) => switch (value) {
  0 => false,
  1 => true,
  _ => null,
};

/// What [packed] holds once unpacked, or `null` if that is more than
/// [max] bytes: a small file must not be able to fill the memory.
/// Throws a [FormatException] if it is not gzip.
Uint8List? _unpack(List<int> packed, int max) {
  final out = _Limited(max);
  final input = gzip.decoder.startChunkedConversion(out);
  const piece = 64 * 1024;
  try {
    for (var at = 0; at < packed.length && !out.full; at += piece) {
      final end = at + piece < packed.length ? at + piece : packed.length;
      input.add(packed.sublist(at, end));
    }
    // Closed either way, so that what unpacks is let go of; once the limit
    // is reached, whatever else comes out is dropped.
    input.close();
  } on FormatException {
    if (out.full) return null;
    rethrow;
  } on Exception catch (error) {
    // dart:io reports damaged gzip data in more than one way.
    throw FormatException('not gzip: ${error.runtimeType}');
  }
  return out.full ? null : out.bytes.takeBytes();
}

/// Takes bytes up to a limit and no further.
class _Limited implements Sink<List<int>> {
  _Limited(this.max);

  final int max;
  final bytes = BytesBuilder(copy: false);
  var full = false;

  @override
  void add(List<int> chunk) {
    if (full) return;
    if (bytes.length + chunk.length > max) {
      full = true;
      bytes.clear();
      return;
    }
    bytes.add(chunk);
  }

  @override
  void close() {}
}
