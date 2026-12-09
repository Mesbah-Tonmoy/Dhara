import 'dart:async';
import 'dart:io';

import '../../support/local_server.dart';

/// [length] bytes that start as a Matroska file does, and differ from
/// place to place so that a part put in the wrong spot shows.
List<int> videoBytes(int length) => [
  0x1a,
  0x45,
  0xdf,
  0xa3,
  for (var index = 4; index < length; index++) index % 251,
];

/// Serves [bytes] at [path] the way a file server does: whole, or from
/// where `Range` asks if `If-Range` names this version of the file
/// ([tag], or the date every answer carries).
///
/// With [breakAfter] giving a number, the connection is dropped once that
/// many bytes of an answer are out. With [statusOf] giving a status, that
/// is the answer instead of the file. With [pauseAfter], that many bytes
/// are sent and the rest only once [until] completes.
void serveBytes(
  LocalServer server,
  String path,
  List<int> bytes, {
  String? tag = '"v1"',
  int? Function()? breakAfter,
  int? Function()? statusOf,
  int? pauseAfter,
  Future<void>? until,
}) {
  const modified = 'Wed, 09 Dec 2026 10:00:00 GMT';
  server.routes[path] = (request) async {
    final response = request.response;
    final status = statusOf?.call();
    if (status != null) {
      response.statusCode = status;
      await response.close();
      return;
    }
    response.headers.contentType = ContentType.binary;
    if (tag != null) {
      response.headers
        ..set(HttpHeaders.etagHeader, tag)
        ..set(HttpHeaders.lastModifiedHeader, modified);
    }
    final range = RegExp(
      r'^bytes=(\d+)-$',
    ).firstMatch(request.headers.value(HttpHeaders.rangeHeader) ?? '');
    final condition = request.headers.value(HttpHeaders.ifRangeHeader);
    final same = condition == null || condition == tag || condition == modified;
    var from = 0;
    if (range != null && same) {
      from = int.parse(range[1]!);
      if (from >= bytes.length) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        await response.close();
        return;
      }
      response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $from-${bytes.length - 1}/${bytes.length}',
        );
    }
    response.contentLength = bytes.length - from;
    final cut = breakAfter?.call();
    try {
      if (pauseAfter != null && until != null) {
        final first = (from + pauseAfter).clamp(0, bytes.length);
        response.add(bytes.sublist(from, first));
        await response.flush();
        await until;
        response.add(bytes.sublist(first));
      } else {
        final end = cut == null
            ? bytes.length
            : (from + cut).clamp(0, bytes.length);
        response.add(bytes.sublist(from, end));
        await response.flush();
      }
      // Short of what was promised, the connection is dropped.
      await response.close();
    } on Object {
      // As meant where it breaks off, or the client hung up.
    }
  };
}
