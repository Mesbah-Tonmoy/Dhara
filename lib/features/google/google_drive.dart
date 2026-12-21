import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dhara/core/net/safe_http_client.dart';
import 'package:dhara/features/google/google_auth.dart';
import 'package:dhara/features/sync/sync_file.dart';

/// Gives what goes along with a request to Drive
/// (`GoogleSignIn.accessToken`): asked for anew if [fresh] says that Drive
/// did not take the last one.
typedef GoogleAccess = Future<String> Function({bool fresh});

/// A sync file as it lies in the app's folder in the user's Drive.
class DriveFile {
  const DriveFile({
    required this.id,
    required this.name,
    required this.modified,
    this.size,
  });

  /// What Drive calls it: letters, digits, "-" and "_" only.
  final String id;

  /// Its name: always one a copy of the app gives its sync file.
  final String name;

  /// When it was last written.
  final DateTime modified;

  /// How long Drive says it is, if it says.
  final int? size;
}

/// The app's own folder in the user's Google Drive, as far as the sync
/// needs it (BRIEF section 7, Network): the sync files in it are listed
/// ([list]), read ([read]) and written ([write]). Nothing is ever removed
/// there, and nothing outside that folder is asked for.
///
/// The folder is one the app makes itself, called [folderName], which
/// the user sees in their Drive. The one scope of the sign-in lets the
/// app see what it made itself and none of the user's other files, so a
/// folder of that name the user made is not found, and not used. If the
/// user takes the folder away, the app makes a new one the next time it
/// writes.
///
/// - Talks to `www.googleapis.com` over https only, through a
///   [SafeHttpClient]: no cookies, a time limit and a size limit, and a
///   redirect to another host is refused.
/// - Only files of the name a copy gives its sync file
///   (`dhara-sync-<device>.json.gz`) are listed, and only such a name is
///   written.
/// - Drive's answers are untrusted input: a listing is taken apart
///   strictly, and what a file holds is for `readSyncFile` to judge,
///   exactly as with a file from the sync folder.
///
/// Every method may throw a [GoogleException]; that the sign-in is over
/// ([GoogleFailure.signInEnded]) comes from [GoogleAccess].
class GoogleDrive {
  GoogleDrive({
    required GoogleAccess access,
    SafeHttpClient? http,
    Uri? endpoint,
  }) : _access = access,
       _ownsHttp = http == null,
       _http =
           http ??
           SafeHttpClient(
             isAllowedHost: (name) => name == (endpoint?.host ?? host),
             maxBytes: _maxAnswerBytes,
           ),
       _endpoint = endpoint ?? Uri.https(host);

  static const host = 'www.googleapis.com';

  /// What the app calls the folder it makes for its sync files.
  static const folderName = 'Dhara';

  /// The part of Drive that is asked: the user's own files, of which
  /// the sign-in shows the app only its own.
  static const space = 'drive';

  /// What Drive calls a folder.
  static const _folderType = 'application/vnd.google-apps.folder';

  /// The most Drive takes in one piece. A sync file is far smaller.
  static const maxUploadBytes = 5 * 1024 * 1024;

  /// How many files a page of the listing holds, and how many pages are
  /// read: far more than there are copies of the app.
  static const _pageSize = 100;
  static const _maxPages = 10;

  /// The most an answer that is not a file may be.
  static const _maxAnswerBytes = 512 * 1024;
  static const _fileTime = Duration(minutes: 2);
  static const _fileType = 'application/gzip';

  final GoogleAccess _access;
  final SafeHttpClient _http;
  final bool _ownsHttp;
  final Uri _endpoint;

  /// What Drive calls the app's folder, as the last look found it.
  String? _folder;

  /// Drops the connections, if this made them itself.
  void close() {
    if (_ownsHttp) _http.close();
  }

  /// The sync files in the app's folder, by name; none if the app has
  /// made no folder yet. Drive can hold two files of one name; of such
  /// the one written last is listed.
  Future<List<DriveFile>> list() async {
    // Looked for each time: the user may have taken it away since.
    final folder = _folder = await _findFolder();
    if (folder == null) return const [];
    final latest = <String, DriveFile>{};
    String? page;
    for (var pages = 0; pages < _maxPages; pages++) {
      final url = _endpoint.replace(
        path: '/drive/v3/files',
        queryParameters: {
          'spaces': space,
          'q': "'$folder' in parents and trashed = false",
          'fields': 'nextPageToken,files(id,name,size,modifiedTime)',
          'pageSize': '$_pageSize',
          'pageToken': ?page,
        },
      );
      final response = await _send(
        (headers) => _http.get(url, headers: headers),
      );
      if (!response.isOk) throw _refusal(response);
      final answer = _objectOf(response);
      final files = answer?['files'];
      if (answer == null || files is! List<Object?>) {
        throw const GoogleException(GoogleFailure.unexpected);
      }
      for (final entry in files) {
        if (entry is! Map<String, Object?>) {
          throw const GoogleException(GoogleFailure.unexpected);
        }
        final file = _fileOf(entry);
        if (file == null) continue;
        final known = latest[file.name];
        if (known == null || _isLater(file, known)) latest[file.name] = file;
      }
      final next = answer['nextPageToken'];
      if (next == null) break;
      if (next is! String || next.length > 4096 || !_visible.hasMatch(next)) {
        throw const GoogleException(GoogleFailure.unexpected);
      }
      page = next;
    }
    return latest.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  }

  /// What [file] holds; `null` if it is no longer there, or is longer
  /// than [maxBytes].
  Future<Uint8List?> read(DriveFile file, {required int maxBytes}) async {
    final size = file.size;
    if (size != null && size > maxBytes) return null;
    final url = _endpoint.replace(
      path: '/drive/v3/files/${file.id}',
      queryParameters: {'alt': 'media'},
    );
    final SafeHttpResponse response;
    try {
      response = await _send(
        (headers) => _http.get(
          url,
          headers: headers,
          maxBytes: maxBytes,
          timeout: _fileTime,
        ),
      );
    } on GoogleException catch (error) {
      if (error.failure == GoogleFailure.tooLarge) return null;
      rethrow;
    }
    if (response.statusCode == 404) return null;
    if (!response.isOk) throw _refusal(response);
    return response.bodyBytes;
  }

  /// Writes [bytes] as the sync file [name]: in place of [replacing], the
  /// file of that name the listing gave, or as a new file in the app's
  /// folder if there is none (or it is gone since).
  ///
  /// [name] has to be a sync file's name, and [replacing] a file of that
  /// name: anything else is an [ArgumentError], and nothing is sent.
  Future<void> write(
    String name,
    List<int> bytes, {
    DriveFile? replacing,
  }) async {
    if (syncDeviceOf(name) == null) {
      throw ArgumentError.value(name, 'name', 'not a sync file');
    }
    if (replacing != null && replacing.name != name) {
      throw ArgumentError.value(replacing.name, 'replacing', 'another file');
    }
    if (bytes.length > maxUploadBytes) {
      throw const GoogleException(GoogleFailure.tooLarge);
    }

    if (replacing != null) {
      final url = _endpoint.replace(
        path: '/upload/drive/v3/files/${replacing.id}',
        queryParameters: {'uploadType': 'media', 'fields': 'id'},
      );
      final response = await _send(
        (headers) => _http.patchBytes(
          url,
          bytes,
          contentType: _fileType,
          headers: headers,
          timeout: _fileTime,
        ),
      );
      if (response.isOk) return;
      if (response.statusCode != 404) throw _refusal(response);
    }

    // A new file goes into the app's folder, which is made first if
    // there is none. If the folder is gone since it was last looked
    // for, it is looked for, or made, once more.
    final known = _folder;
    if (known != null && await _create(name, bytes, known)) return;
    final folder = _folder = await _findFolder() ?? await _makeFolder();
    if (!await _create(name, bytes, folder)) {
      throw const GoogleException(GoogleFailure.unexpected);
    }
  }

  /// The app's folder: of the folders called [folderName] that the app
  /// can see (those it made itself) the one made first, so that two
  /// copies that each made one settle on the same; `null` if there is
  /// none.
  Future<String?> _findFolder() async {
    final url = _endpoint.replace(
      path: '/drive/v3/files',
      queryParameters: {
        'spaces': space,
        'q':
            "mimeType = '$_folderType' and name = '$folderName' "
            'and trashed = false',
        'orderBy': 'createdTime',
        'fields': 'files(id,name,mimeType)',
        'pageSize': '10',
      },
    );
    final response = await _send((headers) => _http.get(url, headers: headers));
    if (!response.isOk) throw _refusal(response);
    final files = _objectOf(response)?['files'];
    if (files is! List<Object?>) {
      throw const GoogleException(GoogleFailure.unexpected);
    }
    for (final entry in files) {
      if (entry is! Map<String, Object?>) {
        throw const GoogleException(GoogleFailure.unexpected);
      }
      final id = entry['id'];
      if (entry['name'] == folderName &&
          entry['mimeType'] == _folderType &&
          id is String &&
          _id.hasMatch(id)) {
        return id;
      }
    }
    return null;
  }

  /// Makes the app's folder, in the user's Drive; returns what Drive
  /// calls it.
  Future<String> _makeFolder() async {
    final url = _endpoint.replace(
      path: '/drive/v3/files',
      queryParameters: {'fields': 'id'},
    );
    final response = await _send(
      (headers) => _http.postJson(url, const {
        'name': folderName,
        'mimeType': _folderType,
      }, headers: headers),
    );
    if (!response.isOk) throw _refusal(response);
    final id = _objectOf(response)?['id'];
    if (id is! String || !_id.hasMatch(id)) {
      throw const GoogleException(GoogleFailure.unexpected);
    }
    return id;
  }

  /// Puts [bytes] into [folder] as a new file called [name]. Returns
  /// `false` if that folder is no longer there.
  Future<bool> _create(String name, List<int> bytes, String folder) async {
    // Two parts, as Drive asks for a new file: what it is called and
    // where it goes, then what it holds. What parts them is made up anew
    // each time, at random, so that nothing a file holds can end a part.
    final random = Random.secure();
    final boundary = [
      'dhara',
      for (var i = 0; i < 16; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    final about = jsonEncode({
      'name': name,
      'parents': [folder],
    });
    final body = BytesBuilder(copy: false)
      ..add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Type: application/json; charset=UTF-8\r\n\r\n'
          '$about\r\n'
          '--$boundary\r\n'
          'Content-Type: $_fileType\r\n\r\n',
        ),
      )
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--'));
    final url = _endpoint.replace(
      path: '/upload/drive/v3/files',
      queryParameters: {'uploadType': 'multipart', 'fields': 'id'},
    );
    final sent = body.takeBytes();
    final response = await _send(
      (headers) => _http.postBytes(
        url,
        sent,
        contentType: 'multipart/related; boundary=$boundary',
        headers: headers,
        timeout: _fileTime,
      ),
    );
    if (response.statusCode == 404) return false;
    if (!response.isOk) throw _refusal(response);
    return true;
  }

  /// Sends a request with what the sign-in gives for it; once more, with
  /// a new one, if Drive did not take the first.
  Future<SafeHttpResponse> _send(
    Future<SafeHttpResponse> Function(Map<String, String> headers) request,
  ) async {
    var response = await _sendWith(request, fresh: false);
    if (response.statusCode == 401) {
      response = await _sendWith(request, fresh: true);
    }
    return response;
  }

  Future<SafeHttpResponse> _sendWith(
    Future<SafeHttpResponse> Function(Map<String, String> headers) request, {
    required bool fresh,
  }) async {
    final token = await _access(fresh: fresh);
    try {
      return await request({'authorization': 'Bearer $token'});
    } on SafeHttpException catch (error) {
      throw GoogleException(switch (error.failure) {
        SafeHttpFailure.network ||
        SafeHttpFailure.timeout => GoogleFailure.unreachable,
        SafeHttpFailure.tooLarge => GoogleFailure.tooLarge,
        // Sent on to another host, among others: not followed.
        _ => GoogleFailure.unexpected,
      });
    }
  }

  /// Why Drive said no, from the status and from what its answer calls
  /// the reason.
  static GoogleException _refusal(SafeHttpResponse response) {
    final status = response.statusCode;
    if (status >= 500 || status == 429) {
      return const GoogleException(GoogleFailure.unreachable);
    }
    return GoogleException(switch (_reasonOf(response)) {
      'storageQuotaExceeded' => GoogleFailure.driveFull,
      'userRateLimitExceeded' ||
      'rateLimitExceeded' ||
      'dailyLimitExceeded' => GoogleFailure.unreachable,
      // The Drive API is not switched on in the Google Cloud project.
      'accessNotConfigured' || 'SERVICE_DISABLED' => GoogleFailure.appRefused,
      _ => GoogleFailure.unexpected,
    });
  }

  /// The reason an answer of Drive names for its refusal, if it does:
  /// `{"error": {"errors": [{"reason": "…"}], "details": [{"reason": "…"}]}}`.
  static Object? _reasonOf(SafeHttpResponse response) {
    final error = _objectOf(response)?['error'];
    if (error is! Map<String, Object?>) return null;
    for (final list in [error['errors'], error['details']]) {
      if (list is! List<Object?>) continue;
      for (final entry in list) {
        if (entry is Map<String, Object?> && entry['reason'] is String) {
          return entry['reason'];
        }
      }
    }
    return null;
  }

  static Map<String, Object?>? _objectOf(SafeHttpResponse response) {
    try {
      final decoded = jsonDecode(response.body);
      return decoded is Map<String, Object?> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  /// An entry of the listing as a sync file; `null` if it is not one: of
  /// another name, or without an id and a time that can be gone by.
  static DriveFile? _fileOf(Map<String, Object?> entry) {
    final name = entry['name'];
    if (name is! String || syncDeviceOf(name) == null) return null;
    final id = entry['id'];
    final time = entry['modifiedTime'];
    final modified = time is String && time.length <= 40
        ? DateTime.tryParse(time)
        : null;
    if (id is! String || !_id.hasMatch(id) || modified == null) return null;
    final size = entry['size'];
    return DriveFile(
      id: id,
      name: name,
      modified: modified,
      // Drive writes a length as text.
      size: size is String && _length.hasMatch(size) ? int.parse(size) : null,
    );
  }

  static bool _isLater(DriveFile file, DriveFile than) {
    final order = file.modified.compareTo(than.modified);
    return order > 0 || (order == 0 && file.id.compareTo(than.id) > 0);
  }

  static final _id = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  static final _length = RegExp(r'^[0-9]{1,15}$');
  static final _visible = RegExp(r'^[\x21-\x7E]+$');
}
