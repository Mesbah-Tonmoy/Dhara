import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dhara/core/net/media_url.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

/// Why [SafeHttpClient] gave up on a request.
enum SafeHttpFailure {
  /// The URL is not http(s), carries credentials, or its host is not allowed.
  blockedUrl,

  /// The server redirected somewhere the app may not go.
  blockedRedirect,
  tooManyRedirects,

  /// The body is larger than the size limit.
  tooLarge,
  timeout,

  /// Connection, TLS or protocol error.
  network,
}

class SafeHttpException implements Exception {
  const SafeHttpException(this.failure, this.message);

  final SafeHttpFailure failure;

  /// Plain English, safe to show and to log: it never contains a full URL,
  /// a header or anything else that could hold a secret.
  final String message;

  @override
  String toString() => 'SafeHttpException(${failure.name}): $message';
}

/// What is known of a download that may be taken up again after it broke
/// off (see [SafeHttpClient.download]).
class ResumeFrom {
  const ResumeFrom({this.length = 0, this.validator, this.total});

  /// A download that starts now, and may be taken up again later.
  static const start = ResumeFrom();

  /// How many bytes of the file are on the disk and good.
  final int length;

  /// What the server called the file as it was when those bytes came
  /// ([SafeHttpResponse.validator]). Without it nothing can say that the
  /// file is still the same, and the download starts again.
  final String? validator;

  /// How long the server said the whole file is, if it did.
  final int? total;
}

/// A complete response: the body has been read, within the size limit.
class SafeHttpResponse {
  SafeHttpResponse._({
    required this.url,
    required this.statusCode,
    required this.responseTime,
    required this.bodyBytes,
    required Map<String, String> headers,
    required String? charset,
    this.savedFrom,
    this.totalBytes,
  })  : _headers = headers,
        _charset = charset;

  /// After [SafeHttpClient.download]: where in the file the body was
  /// written from. 0 if the whole file came, from its start; more if a
  /// broken download was gone on with from there; `null` if nothing was
  /// written (the server answered with something else than the file).
  final int? savedFrom;

  /// After [SafeHttpClient.download]: how long the whole file is, if the
  /// server said.
  final int? totalBytes;

  /// What the server calls this version of the file, to ask later for the
  /// rest of exactly this one: its `ETag`, unless that is a weak one (which
  /// may stay the same while bytes change), or else its `Last-Modified`.
  /// `null` if it gave neither.
  String? get validator => _validatorOf(header);

  static String? _validatorOf(String? Function(String name) header) {
    final tag = header(HttpHeaders.etagHeader)?.trim() ?? '';
    if (tag.isNotEmpty && !tag.startsWith('W/')) return tag;
    final modified = header(HttpHeaders.lastModifiedHeader)?.trim() ?? '';
    return modified.isEmpty ? null : modified;
  }

  /// The URL that answered, after any redirects.
  final Uri url;
  final int statusCode;

  /// From sending the request until the answer's headers arrived, with
  /// connecting and any redirects included. This is the app's "ping".
  final Duration responseTime;
  final Uint8List bodyBytes;
  final Map<String, String> _headers;
  final String? _charset;

  bool get isOk => statusCode >= 200 && statusCode < 300;

  /// A response header by its lower-case name, e.g. `server`.
  String? header(String name) => _headers[name];

  /// The body as text. UTF-8 unless the server declares Latin-1; bytes that
  /// are not valid text become U+FFFD instead of failing.
  ///
  /// Server-controlled: parse it, never render or run it.
  late final String body = switch (_charset) {
    'iso-8859-1' || 'latin1' || 'windows-1252' => latin1.decode(bodyBytes),
    _ => utf8.decode(bodyBytes, allowMalformed: true),
  };
}

/// The only way the app talks to source servers (BRIEF section 7, Network).
///
/// - `http` and `https` only, and only to hosts [isAllowedHost] accepts.
///   Private addresses are not blocked: many BDIX servers use 10.x or
///   172.16.x.
/// - Redirects are followed by hand, at most [maxRedirects] times, and only
///   to the host first asked or to another allowed host. Request headers
///   (which may carry a session token or the TMDB key) are never sent on
///   to a different host, nor from an https address down to plain http.
/// - Every request has a total time limit and a body size limit. The size
///   limit counts decompressed bytes.
/// - No cookies are kept and no proxy is used: dart:io would take one from
///   the environment (`HTTP_PROXY`, `HTTPS_PROXY`), and every request, with
///   its headers, would go through it.
class SafeHttpClient {
  SafeHttpClient({
    required bool Function(String host) isAllowedHost,
    this.timeout = const Duration(seconds: 15),
    this.maxBytes = 4 * 1024 * 1024,
    this.maxRedirects = 5,
  })  : _isAllowedHost = isAllowedHost,
        _inner = HttpClient()
          ..findProxy = null
          ..userAgent = 'Dhara'
          ..connectionTimeout = const Duration(seconds: 8)
          ..idleTimeout = const Duration(seconds: 15);

  final bool Function(String host) _isAllowedHost;
  final HttpClient _inner;

  /// Total time allowed for one call, redirects and body included.
  final Duration timeout;
  final int maxBytes;
  final int maxRedirects;

  /// Fetches [url]. Any status code is returned as a response; a
  /// [SafeHttpException] means the request was refused or did not finish.
  Future<SafeHttpResponse> get(
    Uri url, {
    Map<String, String> headers = const {},
    Duration? timeout,
    int? maxBytes,
  }) =>
      _send('GET', url, headers, null, timeout, maxBytes);

  /// Posts [body] as JSON. Unlike [get] this never follows a redirect: the
  /// 3xx response is returned as it is.
  Future<SafeHttpResponse> postJson(
    Uri url,
    Object? body, {
    Map<String, String> headers = const {},
    Duration? timeout,
    int? maxBytes,
  }) =>
      _send(
        'POST',
        url,
        headers,
        _Body(utf8.encode(jsonEncode(body)), _jsonType),
        timeout,
        maxBytes,
      );

  /// Posts [fields] as a form (`application/x-www-form-urlencoded`), the
  /// way a sign-in service takes what it is asked. Like [postJson] it never
  /// follows a redirect, so what the fields hold (a code, a token) reaches
  /// the host of [url] and nobody else.
  Future<SafeHttpResponse> postForm(
    Uri url,
    Map<String, String> fields, {
    Map<String, String> headers = const {},
    Duration? timeout,
    int? maxBytes,
  }) =>
      _send(
        'POST',
        url,
        headers,
        _Body(utf8.encode(Uri(queryParameters: fields).query), _formType),
        timeout,
        maxBytes,
      );

  /// Posts [bytes] as they are, named as [contentType]: a file sent to a
  /// service that keeps it. [maxBytes] is for the answer, as everywhere;
  /// how much is sent is the caller's to limit. Never follows a redirect.
  Future<SafeHttpResponse> postBytes(
    Uri url,
    List<int> bytes, {
    required String contentType,
    Map<String, String> headers = const {},
    Duration? timeout,
    int? maxBytes,
  }) =>
      _send(
        'POST',
        url,
        headers,
        _Body(bytes, contentType),
        timeout,
        maxBytes,
      );

  /// The same as [postBytes] with the method `PATCH`: what a service
  /// keeps under [url] is replaced by [bytes].
  Future<SafeHttpResponse> patchBytes(
    Uri url,
    List<int> bytes, {
    required String contentType,
    Map<String, String> headers = const {},
    Duration? timeout,
    int? maxBytes,
  }) =>
      _send(
        'PATCH',
        url,
        headers,
        _Body(bytes, contentType),
        timeout,
        maxBytes,
      );

  static const _jsonType = 'application/json; charset=utf-8';
  static const _formType = 'application/x-www-form-urlencoded';

  /// Finds out where [url] leads and what answers there, without
  /// downloading it: redirects are followed under the same rules as [get],
  /// and the connection is dropped as soon as the final answer's headers
  /// are in. Made for media files, which are far too large to fetch.
  ///
  /// With [head] the first [head] bytes of the file are waited for as
  /// well, and are the returned response's body: fewer if the file is
  /// shorter, none if the server answers with something else than the
  /// file (not 200 or 206). Without it the body is empty.
  Future<SafeHttpResponse> probe(
    Uri url, {
    Map<String, String> headers = const {},
    Duration? timeout,
    int head = 0,
  }) =>
      _send(
        'GET',
        url,
        // Asks for no more than that (one byte at least), for servers
        // that would otherwise start sending the whole file.
        {
          HttpHeaders.rangeHeader: 'bytes=0-${head > 1 ? head - 1 : 0}',
          ...headers,
        },
        null,
        timeout,
        0,
        readBody: false,
        head: head,
      );

  /// Fetches [url] into [file], for an answer too large to hold in memory:
  /// the body goes to the file as it arrives, replacing what the file
  /// held. Redirects are followed under the same rules as [get].
  ///
  /// Only a plain "200 OK" is saved; with any other status the file is not
  /// touched, and the response says what the server answered. The returned
  /// response has an empty body.
  ///
  /// The body may be [maxBytes] long at most. The call may take [timeout]
  /// in all, and fails as soon as nothing has arrived for [stallTimeout].
  /// [onProgress] hears how many bytes are saved, and how many there will
  /// be if the server said.
  ///
  /// After a [SafeHttpException], or a [FileSystemException] if the file
  /// cannot be written, the file may hold a part of the body: the caller
  /// removes it, or keeps it to go on from.
  ///
  /// **Taking a download up again.** With [resume] the download is one
  /// that can go on after it broke off. The server is asked not to pack
  /// the file, so that its bytes can be counted. If [resume] names a
  /// length and a validator and [file] holds at least that much, the
  /// server is asked for the rest only (`Range`), and only if the file is
  /// still the one the validator names (`If-Range`):
  ///
  /// - "206" with exactly that rest: [file] is cut to that length and the
  ///   rest is written behind it. [SafeHttpResponse.savedFrom] is the
  ///   length gone on from.
  /// - "200": the file changed on the server, or the server knows no
  ///   ranges. It comes whole and replaces what [file] held;
  ///   [SafeHttpResponse.savedFrom] is 0.
  /// - anything else, or a rest that is not the one asked for (another
  ///   place in the file, another length of the whole than
  ///   [ResumeFrom.total], a packed body): [file] is not touched and
  ///   [SafeHttpResponse.savedFrom] is `null`.
  ///
  /// [maxBytes] is for the whole file, and [onProgress] hears how much of
  /// the whole file is on the disk.
  ///
  /// [onSaving] is told once, before the first byte of the body is
  /// written and before [file] is touched: from where in the file the
  /// body will be written (0 for the whole file), how long the whole file
  /// is if the server said, and what the server calls this version of it
  /// ([SafeHttpResponse.validator]). Whoever keeps a note of what [file]
  /// holds can write it down before the file changes.
  Future<SafeHttpResponse> download(
    Uri url,
    File file, {
    required int maxBytes,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(hours: 1),
    Duration stallTimeout = const Duration(seconds: 30),
    void Function(int received, int? total)? onProgress,
    void Function(int from, int? total, String? validator)? onSaving,
    ResumeFrom? resume,
  }) =>
      _send(
        'GET',
        url,
        headers,
        null,
        timeout,
        maxBytes,
        save: _Save(file, stallTimeout, onProgress, resume, onSaving),
      );

  /// Drops every connection, including requests still running.
  void close() => _inner.close(force: true);

  Future<SafeHttpResponse> _send(
    String method,
    Uri url,
    Map<String, String> headers,
    _Body? body,
    Duration? timeout,
    int? maxBytes, {
    bool readBody = true,
    int head = 0,
    _Save? save,
  }) {
    final limit = timeout ?? this.timeout;
    final call = _Call();
    return _run(
      call,
      method,
      url,
      headers,
      body,
      maxBytes ?? this.maxBytes,
      readBody: readBody,
      head: head,
      save: save,
    ).timeout(
      limit,
      onTimeout: () {
        call.cancel();
        throw SafeHttpException(
          SafeHttpFailure.timeout,
          '${url.host} did not answer within ${limit.inSeconds} s.',
        );
      },
    );
  }

  Future<SafeHttpResponse> _run(
    _Call call,
    String method,
    Uri url,
    Map<String, String> headers,
    _Body? body,
    int maxBytes, {
    required bool readBody,
    int head = 0,
    _Save? save,
  }) async {
    if (!_isWebUrl(url) || !_isAllowedHost(url.host)) {
      throw const SafeHttpException(
        SafeHttpFailure.blockedUrl,
        'The address is not an enabled http or https source.',
      );
    }

    // Where a download that broke off goes on from, and what is asked of
    // the server for that. Nothing of it is a secret, and wherever the
    // file is fetched from in the end has to hear it: it goes along on
    // every redirect.
    final resume = save?.resume;
    var from = 0;
    if (resume != null &&
        resume.length > 0 &&
        (resume.validator ?? '').isNotEmpty &&
        await _lengthOf(save!.file) >= resume.length) {
      from = resume.length;
    }
    final asked = <String, String>{
      if (resume != null) HttpHeaders.acceptEncodingHeader: 'identity',
      if (from > 0) ...{
        HttpHeaders.rangeHeader: 'bytes=$from-',
        HttpHeaders.ifRangeHeader: resume!.validator!,
      },
    };

    var current = url;
    final watch = Stopwatch()..start();
    try {
      for (var redirects = 0;; redirects++) {
        final request = await _inner.openUrl(method, current);
        call.request = request;
        if (call.cancelled) {
          request.abort();
          throw const _Cancelled();
        }
        request.followRedirects = false;
        asked.forEach(request.headers.set);
        if (carriesHeaders(url, current)) {
          headers.forEach(request.headers.set);
        }
        if (body != null) {
          request.headers.set(HttpHeaders.contentTypeHeader, body.type);
          // With the length given the body goes out in one piece. Without
          // it dart:io sends it "chunked", which some servers (Emby, for
          // one) do not read.
          request.contentLength = body.bytes.length;
          request.add(body.bytes);
        }

        final response = await request.close();
        final location = response.headers.value(HttpHeaders.locationHeader);
        if (method != 'GET' || !response.isRedirect || location == null) {
          final responseTime = watch.elapsed;
          final answered = _headerMap(response.headers);
          final charset = _charsetOf(response.headers);
          final isTheFile = response.statusCode == HttpStatus.ok ||
              response.statusCode == HttpStatus.partialContent;
          if (save != null) {
            final saved =
                await _saveAnswer(call, response, maxBytes, save, from);
            return SafeHttpResponse._(
              url: current,
              statusCode: response.statusCode,
              responseTime: responseTime,
              headers: answered,
              charset: charset,
              bodyBytes: Uint8List(0),
              savedFrom: saved?.from,
              totalBytes: saved?.total,
            );
          }
          return SafeHttpResponse._(
            url: current,
            statusCode: response.statusCode,
            responseTime: responseTime,
            headers: answered,
            charset: charset,
            bodyBytes: readBody
                ? await _readBody(call, response, maxBytes)
                : head > 0 && isTheFile
                    ? await _readHead(call, response, head)
                    : _dropBody(response),
          );
        }

        // Not interested in a redirect's body.
        _dropBody(response);
        if (redirects >= maxRedirects) {
          throw SafeHttpException(
            SafeHttpFailure.tooManyRedirects,
            '${url.host} redirected more than $maxRedirects times.',
          );
        }
        current = _redirectTarget(url, current, location);
      }
    } on SocketException {
      throw _networkError(url, 'could not be reached');
    } on TlsException {
      throw _networkError(url, 'failed the TLS (https) check');
    } on HttpException {
      throw _networkError(url, 'sent a broken answer');
    } on FormatException {
      // A body that says it is packed and is not.
      throw _networkError(url, 'sent a broken answer');
    }
  }

  /// Whether the request headers go along to [current], where a request
  /// for [first] was sent on to by redirects.
  ///
  /// They may hold a session token or a key: meant for the first host
  /// only, and, if the request was encrypted, not for anyone listening on
  /// the way either. A server that sends an https request on to plain
  /// http gets the request, but not the headers.
  @visibleForTesting
  static bool carriesHeaders(Uri first, Uri current) =>
      current.host == first.host &&
      (first.scheme != 'https' || current.scheme == 'https');

  /// Where a redirect from [current] may go, or a [SafeHttpException].
  Uri _redirectTarget(Uri first, Uri current, String location) {
    final Uri target;
    try {
      target = current.resolve(location);
    } on FormatException {
      throw _blockedRedirect(first);
    }
    final allowed = _isWebUrl(target) &&
        (target.host == first.host || _isAllowedHost(target.host));
    if (!allowed) throw _blockedRedirect(first);
    return target;
  }

  /// Hangs up without reading what the server is sending.
  static Uint8List _dropBody(HttpClientResponse response) {
    unawaited(response.listen((_) {}).cancel());
    return Uint8List(0);
  }

  /// The first [length] bytes of what the server is sending, fewer if
  /// that is all there is; then hangs up.
  Future<Uint8List> _readHead(
    _Call call,
    HttpClientResponse response,
    int length,
  ) {
    final done = Completer<Uint8List>();
    final bytes = BytesBuilder(copy: false);

    void finish() {
      if (done.isCompleted) return;
      final all = bytes.takeBytes();
      done.complete(
        all.length > length ? Uint8List.sublistView(all, 0, length) : all,
      );
    }

    call.body = response.listen(
      (chunk) {
        if (done.isCompleted) return;
        bytes.add(chunk);
        if (bytes.length < length) return;
        unawaited(call.body?.cancel());
        finish();
      },
      onError: (Object error, StackTrace stack) {
        if (!done.isCompleted) done.completeError(error, stack);
      },
      onDone: finish,
      cancelOnError: true,
    );
    return done.future;
  }

  Future<Uint8List> _readBody(
    _Call call,
    HttpClientResponse response,
    int maxBytes,
  ) {
    final done = Completer<Uint8List>();
    final bytes = BytesBuilder(copy: false);

    void tooLarge() {
      unawaited(call.body?.cancel());
      done.completeError(
        SafeHttpException(
          SafeHttpFailure.tooLarge,
          'The answer is larger than ${maxBytes ~/ 1024} KB.',
        ),
      );
    }

    call.body = response.listen(
      (chunk) {
        if (done.isCompleted) return;
        if (bytes.length + chunk.length > maxBytes) return tooLarge();
        bytes.add(chunk);
      },
      onError: (Object error, StackTrace stack) {
        if (!done.isCompleted) done.completeError(error, stack);
      },
      onDone: () {
        if (!done.isCompleted) done.complete(bytes.takeBytes());
      },
      cancelOnError: true,
    );
    // No need to read at all when the server admits it is too much.
    if (response.contentLength > maxBytes) tooLarge();
    return done.future;
  }

  /// How long [file] is; 0 if it is not there or cannot be looked at.
  static Future<int> _lengthOf(File file) async {
    try {
      return await file.exists() ? await file.length() : 0;
    } on FileSystemException {
      return 0;
    }
  }

  /// Decides what the answer to a download is, and saves it if it is the
  /// file or the rest of it that was asked for ([from] on, if not 0).
  /// `null` if it is neither: nothing is written then.
  Future<_Saved?> _saveAnswer(
    _Call call,
    HttpClientResponse response,
    int maxBytes,
    _Save save,
    int from,
  ) async {
    final resume = save.resume;
    if (resume != null) {
      // A body that was packed all the same: its bytes are not the
      // file's, and cannot be counted or gone on from.
      final packing =
          response.headers.value(HttpHeaders.contentEncodingHeader) ?? '';
      if (packing.isNotEmpty && packing.toLowerCase() != 'identity') {
        _dropBody(response);
        return null;
      }
    }
    final length = response.contentLength < 0 ? null : response.contentLength;

    if (response.statusCode == HttpStatus.ok) {
      await _saveBody(
        call,
        response,
        save,
        from: 0,
        total: length,
        maxBytes: maxBytes,
      );
      return _Saved(0, length);
    }

    if (response.statusCode == HttpStatus.partialContent && from > 0) {
      final range = RegExp(r'^bytes (\d+)-(\d+)/(\d+|\*)$').firstMatch(
        response.headers.value(HttpHeaders.contentRangeHeader)?.trim() ?? '',
      );
      final first = range == null ? null : int.tryParse(range[1]!);
      final last = range == null ? null : int.tryParse(range[2]!);
      final total = range == null ? null : int.tryParse(range[3]!);
      final fits = first == from &&
          last != null &&
          last >= from &&
          // To the end of the file, where its length is given.
          (total == null || last == total - 1) &&
          // As long as it says it is.
          (length == null || length == last - from + 1) &&
          // And the file is as long as it was.
          (resume?.total == null || total == null || total == resume!.total);
      if (!fits) {
        _dropBody(response);
        return null;
      }
      // A server that does not give the length of the whole file sends
      // the rest to its end all the same: that was asked for.
      final whole = total ?? last + 1;
      await _saveBody(
        call,
        response,
        save,
        from: from,
        total: whole,
        maxBytes: maxBytes,
      );
      return _Saved(from, whole);
    }

    _dropBody(response);
    return null;
  }

  /// Writes the body to the file as it arrives: from the start of the
  /// file, replacing what it held, or behind its first [from] bytes.
  /// [total] is how long the file will be, if that is known; it may be
  /// [maxBytes] long at most.
  Future<void> _saveBody(
    _Call call,
    HttpClientResponse response,
    _Save save, {
    required int from,
    required int? total,
    required int maxBytes,
  }) async {
    SafeHttpException tooLarge() => SafeHttpException(
          SafeHttpFailure.tooLarge,
          'The answer is larger than ${maxBytes ~/ (1024 * 1024)} MB.',
        );

    if (total != null && total > maxBytes) {
      _dropBody(response);
      throw tooLarge();
    }
    // The rest of a file is as long as the server said, and no longer.
    final limit = from > 0 && total != null ? total : maxBytes;
    save.onSaving?.call(
      from,
      total,
      SafeHttpResponse._validatorOf(response.headers.value),
    );
    final RandomAccessFile out;
    try {
      if (from == 0) {
        out = await save.file.open(mode: FileMode.write);
      } else {
        out = await save.file.open(mode: FileMode.writeOnlyAppend);
        await out.truncate(from);
        await out.setPosition(from);
      }
    } on FileSystemException {
      _dropBody(response);
      rethrow;
    }
    var received = from;
    try {
      // Each piece is written before the next is taken, so a disk slower
      // than the connection cannot fill the memory.
      await for (final chunk in response.timeout(save.stallTimeout)) {
        // The whole call ran out of time while this was waiting.
        if (call.cancelled) throw const _Cancelled();
        received += chunk.length;
        if (received > limit) throw tooLarge();
        await out.writeFrom(chunk);
        save.onProgress?.call(received, total);
      }
      // A body sent in pieces can end early without the connection saying
      // so: a file shorter than the server said is not the whole of it.
      if (total != null && received < total) {
        throw const SafeHttpException(
          SafeHttpFailure.network,
          'The answer ended before the file was whole.',
        );
      }
    } on TimeoutException {
      throw SafeHttpException(
        SafeHttpFailure.timeout,
        'Nothing more arrived within ${save.stallTimeout.inSeconds} s.',
      );
    } finally {
      await out.close();
    }
  }

  static bool _isWebUrl(Uri url) =>
      allowedUrlSchemes.contains(url.scheme) &&
      url.host.isNotEmpty &&
      url.userInfo.isEmpty &&
      hasUsablePort(url);

  static SafeHttpException _blockedRedirect(Uri first) => SafeHttpException(
        SafeHttpFailure.blockedRedirect,
        '${first.host} redirected to an address that is not allowed.',
      );

  static SafeHttpException _networkError(Uri first, String what) =>
      SafeHttpException(SafeHttpFailure.network, '${first.host} $what.');

  static Map<String, String> _headerMap(HttpHeaders headers) {
    final map = <String, String>{};
    headers.forEach((name, values) => map[name] = values.join(', '));
    return map;
  }

  static String? _charsetOf(HttpHeaders headers) {
    try {
      return headers.contentType?.charset?.toLowerCase();
    } on Exception {
      // A Content-Type that cannot be parsed: treat as undeclared.
      return null;
    }
  }
}

/// Where the body of a download goes.
class _Save {
  const _Save(
    this.file,
    this.stallTimeout,
    this.onProgress,
    this.resume,
    this.onSaving,
  );

  final File file;
  final Duration stallTimeout;
  final void Function(int received, int? total)? onProgress;

  /// Not `null` for a download that can be taken up again.
  final ResumeFrom? resume;
  final void Function(int from, int? total, String? validator)? onSaving;
}

/// What a download wrote: from where in the file, and how long the whole
/// file is if the server said.
class _Saved {
  const _Saved(this.from, this.total);

  final int from;
  final int? total;
}

/// What a request sends: its bytes, and what kind of thing they are.
class _Body {
  const _Body(this.bytes, this.type);

  final List<int> bytes;
  final String type;
}

/// The parts of a running call that a timeout has to stop.
class _Call {
  HttpClientRequest? request;
  StreamSubscription<List<int>>? body;
  bool cancelled = false;

  void cancel() {
    cancelled = true;
    request?.abort();
    unawaited(body?.cancel());
  }
}

/// Ends a call that timed out while connecting. Nobody sees it: the caller
/// already got the timeout error.
class _Cancelled implements Exception {
  const _Cancelled();
}
