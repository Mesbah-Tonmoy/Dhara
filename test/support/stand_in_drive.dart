import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dhara/core/net/safe_http_client.dart';
import 'package:dhara/features/google/google_drive.dart';

/// A file as [StandInDrive] holds it.
class StoredFile {
  StoredFile(this.name, this.bytes, this.modified, this.parents);

  final String name;
  Uint8List bytes;
  DateTime modified;

  /// Where it was put: what Drive calls the folder, or `"root"`.
  final List<Object?> parents;

  /// In the bin.
  var trashed = false;
}

/// A folder as [StandInDrive] holds it.
class StoredFolder {
  StoredFolder(this.name, this.created);

  final String name;
  final DateTime created;

  /// In the bin, and with it what is in it.
  var trashed = false;
}

/// Stands in for the Drive API (`www.googleapis.com`) on the loopback
/// interface, holding files in memory: lists the app's folder in pages,
/// gives a file's bytes, takes a new file in two parts and new bytes for
/// an old one, and refuses whoever comes without a token it knows.
class StandInDrive {
  StandInDrive._(this._server) {
    _server.listen(_answer);
  }

  static Future<StandInDrive> start() async =>
      StandInDrive._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;

  /// The files, by what Drive calls them.
  final files = <String, StoredFile>{};

  /// The folders, by what Drive calls them.
  final folders = <String, StoredFolder>{};

  /// The app's folder, made as the app makes it if there is none yet.
  String get appFolder {
    for (final MapEntry(key: id, value: folder) in folders.entries) {
      if (folder.name == GoogleDrive.folderName && !folder.trashed) return id;
    }
    return makeFolder(GoogleDrive.folderName);
  }

  /// Makes a folder; returns what Drive calls it.
  String makeFolder(String name) {
    final id = 'folder_${++_made}-x';
    folders[id] = StoredFolder(name, _now());
    return id;
  }

  /// The tokens that are taken.
  var accepted = {'access-1'};

  /// Every request, oldest first: its method and its address.
  final asked = <(String, Uri)>[];

  /// Sees every request before Drive does; one it answers itself (it
  /// returns `true`) Drive does not look at.
  FutureOr<bool> Function(HttpRequest request)? intercept;

  /// A listing holds no more files a page than this, whatever is asked.
  var pageLimit = 1000;

  var _made = 0;
  var _time = DateTime.utc(2026, 12, 18, 10);

  Uri url(String path) => Uri.parse('http://127.0.0.1:${_server.port}$path');

  /// A Drive that asks here, with a client that may ask nobody else.
  GoogleDrive drive(GoogleAccess access) => GoogleDrive(
    access: access,
    http: SafeHttpClient(
      isAllowedHost: (host) => host == '127.0.0.1',
      timeout: const Duration(seconds: 5),
      maxBytes: 512 * 1024,
    ),
    endpoint: url('/'),
  );

  /// Puts a file there as if a copy of the app had written it, into the
  /// app's folder unless [parents] says where; returns what Drive calls
  /// it.
  String put(String name, List<int> bytes, {List<Object?>? parents}) {
    parents ??= [appFolder];
    final id = 'file_${++_made}-x';
    files[id] = StoredFile(name, Uint8List.fromList(bytes), _now(), parents);
    return id;
  }

  /// The methods of all requests so far.
  Set<String> get methods => {for (final (method, _) in asked) method};

  Future<void> close() => _server.close(force: true);

  DateTime _now() => _time = _time.add(const Duration(seconds: 1));

  Future<void> _answer(HttpRequest request) async {
    asked.add((request.method, request.uri));
    if (await intercept?.call(request) ?? false) return;

    final token = request.headers.value(HttpHeaders.authorizationHeader);
    if (!accepted.any((known) => token == 'Bearer $known')) {
      await request.drain<void>();
      return _refuse(request, 401, 'authError');
    }

    final path = request.uri.path;
    final query = request.uri.queryParameters;
    const meta = '/drive/v3/files';
    const upload = '/upload/drive/v3/files';
    switch (request.method) {
      case 'GET' when path == meta:
        return _list(request, query);
      case 'GET' when path.startsWith('$meta/') && query['alt'] == 'media':
        final file = files[path.substring(meta.length + 1)];
        if (file == null) return _refuse(request, 404, 'notFound');
        request.response
          ..headers.contentType = ContentType.binary
          ..add(file.bytes);
        return request.response.close();
      case 'POST' when path == upload && query['uploadType'] == 'multipart':
        return _create(request);
      case 'POST' when path == meta:
        // A file without content: only a folder is made that way here.
        final Object? said;
        try {
          said = jsonDecode(utf8.decode(await _bodyOf(request)));
        } on FormatException {
          return _refuse(request, 400, 'parseError');
        }
        if (request.headers.contentType?.mimeType != 'application/json' ||
            said is! Map<String, Object?> ||
            said['name'] is! String ||
            said['mimeType'] != _folderType) {
          return _refuse(request, 400, 'badContent');
        }
        return _json(request, {'id': makeFolder(said['name']! as String)});
      case 'PATCH'
          when path.startsWith('$upload/') && query['uploadType'] == 'media':
        final id = path.substring(upload.length + 1);
        final file = files[id];
        final bytes = await _bodyOf(request);
        if (file == null) return _refuse(request, 404, 'notFound');
        file
          ..bytes = bytes
          ..modified = _now();
        return _json(request, {'id': id});
      default:
        await request.drain<void>();
        return _refuse(request, 400, 'badRequest');
    }
  }

  static const _folderType = 'application/vnd.google-apps.folder';

  bool _inBin(StoredFile file) =>
      file.trashed ||
      file.parents.any((parent) => folders[parent]?.trashed ?? false);

  /// Lists what the app made, as far as the question `q` asks for it.
  /// Of that language it knows what the app uses: `and` between
  /// `mimeType = '…'`, `name = '…'`, `trashed = false` and
  /// `'…' in parents`.
  Future<void> _list(HttpRequest request, Map<String, String> query) {
    if (query['spaces'] != 'drive') {
      return _refuse(request, 400, 'invalid');
    }
    String? type;
    String? name;
    String? parent;
    var bin = true;
    for (final clause in (query['q'] ?? '').split(' and ')) {
      final part = clause.trim();
      if (part.isEmpty) continue;
      final typed = RegExp(r"^mimeType = '([^']*)'$").firstMatch(part);
      final named = RegExp(r"^name = '([^']*)'$").firstMatch(part);
      final inside = RegExp(r"^'([^']*)' in parents$").firstMatch(part);
      if (typed != null) {
        type = typed[1];
      } else if (named != null) {
        name = named[1];
      } else if (inside != null) {
        parent = inside[1];
      } else if (part == 'trashed = false') {
        bin = false;
      } else {
        return _refuse(request, 400, 'invalid');
      }
    }
    final found = [
      for (final MapEntry(key: id, value: folder) in folders.entries)
        if ((type == null || type == _folderType) &&
            (name == null || name == folder.name) &&
            (parent == null || parent == 'root') &&
            (bin || !folder.trashed))
          (
            folder.created,
            {'id': id, 'name': folder.name, 'mimeType': _folderType},
          ),
      for (final MapEntry(key: id, value: file) in files.entries)
        if ((type == null || type == 'application/gzip') &&
            (name == null || name == file.name) &&
            (parent == null || file.parents.contains(parent)) &&
            (bin || !_inBin(file)))
          (
            file.modified,
            {
              'id': id,
              'name': file.name,
              'size': '${file.bytes.length}',
              'modifiedTime': file.modified.toIso8601String(),
              'mimeType': 'application/gzip',
            },
          ),
    ];
    if (query['orderBy'] == 'createdTime') {
      found.sort((a, b) => a.$1.compareTo(b.$1));
    }
    final listed = [for (final (_, entry) in found) entry];
    final asked = int.tryParse(query['pageSize'] ?? '') ?? 100;
    final size = asked < pageLimit ? asked : pageLimit;
    final from = int.tryParse(query['pageToken'] ?? '') ?? 0;
    final to = from + size < listed.length ? from + size : listed.length;
    return _json(request, {
      'kind': 'drive#fileList',
      'incompleteSearch': false,
      if (to < listed.length) 'nextPageToken': '$to',
      'files': listed.sublist(from, to),
    });
  }

  /// A new file, sent as Drive documents it: `multipart/related`, the
  /// first part saying what it is called and where it goes, the second
  /// what it holds.
  Future<void> _create(HttpRequest request) async {
    final boundary = request.headers.contentType?.parameters['boundary'];
    final type = request.headers.contentType?.mimeType;
    // One byte a sign, so that what the file holds stays as it is.
    final body = latin1.decode(await _bodyOf(request));
    final parts = boundary == null
        ? const <String>[]
        : body.split('--$boundary');
    if (type != 'multipart/related' ||
        parts.length != 4 ||
        parts.first.isNotEmpty ||
        parts.last != '--') {
      return _refuse(request, 400, 'badContent');
    }
    final (aboutHead, about) = _partOf(parts[1]);
    final (mediaHead, media) = _partOf(parts[2]);
    final Object? said;
    try {
      said = jsonDecode(utf8.decode(latin1.encode(about)));
    } on FormatException {
      return _refuse(request, 400, 'parseError');
    }
    if (!aboutHead.contains('Content-Type: application/json; charset=UTF-8') ||
        !mediaHead.startsWith('Content-Type: ') ||
        said is! Map<String, Object?> ||
        said['name'] is! String) {
      return _refuse(request, 400, 'badContent');
    }
    final parents = switch (said['parents']) {
      final List<Object?> parents => parents,
      _ => const <Object?>['root'],
    };
    // A folder that is not there takes no file.
    if (parents.any((parent) => parent != 'root' && folders[parent] == null)) {
      return _refuse(request, 404, 'notFound');
    }
    final id = put(
      said['name']! as String,
      latin1.encode(media),
      parents: parents,
    );
    return _json(request, {'id': id});
  }

  /// The headers and the content of one part: between the line that
  /// begins it and the line break before the next.
  static (String, String) _partOf(String part) {
    final end = part.indexOf('\r\n\r\n');
    if (!part.startsWith('\r\n') || !part.endsWith('\r\n') || end < 0) {
      return ('', '');
    }
    return (part.substring(2, end), part.substring(end + 4, part.length - 2));
  }

  static Future<Uint8List> _bodyOf(HttpRequest request) async {
    final bytes = BytesBuilder(copy: false);
    await request.forEach(bytes.add);
    return bytes.takeBytes();
  }

  static Future<void> _json(HttpRequest request, Object? body) {
    request.response
      ..headers.contentType = ContentType.json
      ..headers.set(HttpHeaders.setCookieHeader, 'seen=1')
      ..write(jsonEncode(body));
    return request.response.close();
  }

  /// Says no the way Drive does.
  static Future<void> _refuse(HttpRequest request, int status, String reason) {
    request.response.statusCode = status;
    return _json(request, driveError(status, reason));
  }
}

/// An answer of Drive that says no, as its documentation shows it.
Map<String, Object?> driveError(int status, String reason) => {
  'error': {
    'errors': [
      {'domain': 'global', 'reason': reason, 'message': 'No.'},
    ],
    'code': status,
    'message': 'No.',
  },
};
