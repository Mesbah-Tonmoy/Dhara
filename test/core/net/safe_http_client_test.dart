// Runs against a server on the loopback interface, so it works anywhere.
// "127.0.0.1" and "localhost" reach the same server but are different hosts
// to the client, which is what the redirect rules are about.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dhara/core/net/safe_http_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HttpServer server;
  late SafeHttpClient client;
  late List<HttpRequest> seen;

  /// What the server does for each path.
  late Map<String, FutureOr<void> Function(HttpRequest)> routes;

  Uri at(String path, {String host = '127.0.0.1'}) =>
      Uri.parse('http://$host:${server.port}$path');

  void redirect(HttpRequest request, String location) {
    request.response
      ..statusCode = HttpStatus.found
      ..headers.set(HttpHeaders.locationHeader, location)
      ..close();
  }

  setUp(() async {
    seen = [];
    routes = {
      '/hello': (request) => request.response
        ..write('hello')
        ..close(),
    };
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      seen.add(request);
      final route = routes[request.uri.path];
      if (route == null) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      } else {
        await route(request);
      }
    });
    client = SafeHttpClient(
      isAllowedHost: const {'127.0.0.1', 'localhost'}.contains,
      timeout: const Duration(seconds: 5),
    );
  });

  tearDown(() async {
    client.close();
    await server.close(force: true);
  });

  Matcher failsWith(SafeHttpFailure failure) => throwsA(
        isA<SafeHttpException>().having((e) => e.failure, 'failure', failure),
      );

  test('returns status, headers, body and the URL that answered', () async {
    routes['/page'] = (request) => request.response
      ..headers.set('server', 'TestServer/1.0')
      ..write('<html>ok</html>')
      ..close();

    final response = await client.get(at('/page'));

    expect(response.statusCode, 200);
    expect(response.isOk, isTrue);
    expect(response.body, '<html>ok</html>');
    expect(response.header('server'), 'TestServer/1.0');
    expect(response.url, at('/page'));
    expect(seen.single.headers.value('user-agent'), 'Dhara');
  });

  test('measures the time to the answer, not the time to read the body',
      () async {
    routes['/slow-body'] = (request) async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      request.response.write('start');
      await request.response.flush();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await request.response.close();
    };

    final response = await client.get(at('/slow-body'));

    expect(
        response.responseTime, greaterThan(const Duration(milliseconds: 140)));
    expect(response.responseTime, lessThan(const Duration(milliseconds: 600)));
  });

  test('an error status is a response, not an exception', () async {
    final response = await client.get(at('/missing'));

    expect(response.statusCode, 404);
    expect(response.isOk, isFalse);
  });

  test('sends the headers it is given', () async {
    await client.get(at('/hello'), headers: {'X-Emby-Token': 'abc'});

    expect(seen.single.headers.value('x-emby-token'), 'abc');
  });

  test('an answer that says it is packed and is not is a broken answer, '
      'not an error nothing expects', () async {
    routes['/packed'] = (request) => request.response
      ..headers.set(HttpHeaders.contentEncodingHeader, 'gzip')
      ..write('this is not gzip at all')
      ..close();

    await expectLater(
      client.get(at('/packed')),
      failsWith(SafeHttpFailure.network),
    );
  });

  test('a redirect to a port that does not exist is refused', () async {
    routes['/away'] = (request) =>
        redirect(request, 'http://127.0.0.1:99999/hello');

    await expectLater(
      client.get(at('/away')),
      failsWith(SafeHttpFailure.blockedRedirect),
    );
  });

  group('refuses, without contacting anyone,', () {
    test('a host that is not allowed', () async {
      final strict = SafeHttpClient(isAllowedHost: (host) => false);
      addTearDown(strict.close);

      await expectLater(
        strict.get(at('/hello')),
        failsWith(SafeHttpFailure.blockedUrl),
      );
      expect(seen, isEmpty);
    });

    test('anything that is not plain http or https', () async {
      for (final url in [
        'file:///C:/Windows/win.ini',
        'ftp://127.0.0.1/',
        'smb://127.0.0.1/share',
        'http://user:pass@127.0.0.1:${server.port}/hello',
        '/hello',
        // A port that does not exist: `Uri` takes any number.
        'http://127.0.0.1:99999/hello',
        'http://127.0.0.1:0/hello',
      ]) {
        await expectLater(
          client.get(Uri.parse(url)),
          failsWith(SafeHttpFailure.blockedUrl),
          reason: url,
        );
      }
      expect(seen, isEmpty);
    });
  });

  group('redirects', () {
    test('are followed on the same host, relative or absolute', () async {
      routes['/a'] = (request) => redirect(request, 'b');
      routes['/b'] = (request) => redirect(request, at('/hello').toString());

      final response = await client.get(at('/a'), headers: {'X-Token': 't'});

      expect(response.body, 'hello');
      expect(response.url, at('/hello'));
      expect(seen.last.headers.value('x-token'), 't');
    });

    test('may go to another allowed host, without the request headers',
        () async {
      routes['/a'] = (request) =>
          redirect(request, at('/hello', host: 'localhost').toString());

      final response = await client.get(at('/a'), headers: {'X-Token': 't'});

      expect(response.body, 'hello');
      expect(response.url.host, 'localhost');
      expect(seen.first.headers.value('x-token'), 't');
      expect(seen.last.headers.value('x-token'), isNull);
    });

    test(
        'take the request headers along on the first host only, and not '
        'from https down to http', () {
      bool carries(String first, String current) =>
          SafeHttpClient.carriesHeaders(Uri.parse(first), Uri.parse(current));

      expect(carries('http://10.0.0.1/a', 'http://10.0.0.1/b'), isTrue);
      expect(carries('http://10.0.0.1/a', 'https://10.0.0.1/a'), isTrue);
      expect(carries('https://t.example/a', 'https://t.example/b'), isTrue);
      expect(carries('http://10.0.0.1:8096/a', 'http://10.0.0.1/a'), isTrue);

      expect(carries('http://10.0.0.1/a', 'http://10.0.0.2/a'), isFalse);
      expect(carries('https://t.example/a', 'http://t.example/a'), isFalse);
      expect(carries('https://t.example/a', 'https://u.example/a'), isFalse);
    });

    test('to a host that is not allowed are blocked', () async {
      routes['/a'] = (request) => redirect(request, 'http://example.com/x');

      await expectLater(
        client.get(at('/a')),
        failsWith(SafeHttpFailure.blockedRedirect),
      );
      expect(seen, hasLength(1));
    });

    test('to the first host are fine even if it is not on the list', () async {
      // The caller vouches for the first host by asking for it; here the
      // list only knows "localhost".
      final narrow = SafeHttpClient(
        isAllowedHost: (host) => host == 'localhost',
      );
      addTearDown(narrow.close);
      routes['/a'] = (request) => redirect(request, '/hello');

      final response = await narrow.get(at('/a', host: 'localhost'));

      expect(response.body, 'hello');
    });

    test('to other schemes or broken addresses are blocked', () async {
      for (final location in [
        'file:///C:/Windows/win.ini',
        'ftp://127.0.0.1/',
        'javascript:alert(1)',
        'http://user:pass@127.0.0.1/',
        'http://[broken',
      ]) {
        routes['/a'] = (request) => redirect(request, location);

        await expectLater(
          client.get(at('/a')),
          failsWith(SafeHttpFailure.blockedRedirect),
          reason: location,
        );
      }
    });

    test('are capped', () async {
      routes['/loop'] = (request) => redirect(request, '/loop');

      await expectLater(
        client.get(at('/loop')),
        failsWith(SafeHttpFailure.tooManyRedirects),
      );
      expect(seen, hasLength(client.maxRedirects + 1));
    });

    test('are not followed for a POST', () async {
      routes['/login'] = (request) => redirect(request, '/hello');

      final response = await client.postJson(at('/login'), {'a': 1});

      expect(response.statusCode, 302);
      expect(seen, hasLength(1));
    });
  });

  group('the size limit', () {
    test('stops a body that says it is too large', () async {
      routes['/big'] = (request) => request.response
        ..contentLength = 2000
        ..add(List.filled(2000, 0x61))
        ..close();

      await expectLater(
        client.get(at('/big'), maxBytes: 1000),
        failsWith(SafeHttpFailure.tooLarge),
      );
    });

    test('stops a body of unknown length once it gets too large', () async {
      routes['/stream'] = (request) async {
        // Chunked (no Content-Length): 1 MB in small pieces, unless the
        // client hangs up first, as it should.
        try {
          for (var i = 0; i < 256; i++) {
            request.response.add(List.filled(4096, 0x61));
            await request.response.flush();
            await Future<void>.delayed(const Duration(milliseconds: 1));
          }
          await request.response.close();
        } on Object {
          // Client went away.
        }
      };

      await expectLater(
        client.get(at('/stream'), maxBytes: 64 * 1024),
        failsWith(SafeHttpFailure.tooLarge),
      );
    });

    test('counts decompressed bytes', () async {
      final bomb = gzip.encode(List.filled(1024 * 1024, 0x61));
      expect(bomb.length, lessThan(8 * 1024));
      routes['/gzip'] = (request) => request.response
        ..headers.set(HttpHeaders.contentEncodingHeader, 'gzip')
        ..add(bomb)
        ..close();

      await expectLater(
        client.get(at('/gzip'), maxBytes: 64 * 1024),
        failsWith(SafeHttpFailure.tooLarge),
      );
    });

    test('lets a body of exactly the limit through', () async {
      routes['/exact'] = (request) => request.response
        ..add(List.filled(1000, 0x61))
        ..close();

      final response = await client.get(at('/exact'), maxBytes: 1000);

      expect(response.bodyBytes, hasLength(1000));
    });
  });

  group('the time limit', () {
    test('ends a request the server never answers', () async {
      routes['/silent'] = (request) => Completer<void>().future;

      await expectLater(
        client.get(at('/silent'), timeout: const Duration(milliseconds: 300)),
        failsWith(SafeHttpFailure.timeout),
      );
    });

    test('covers a body that stalls half way', () async {
      routes['/stall'] = (request) async {
        request.response.write('first part');
        await request.response.flush();
        // Never finishes.
      };

      await expectLater(
        client.get(at('/stall'), timeout: const Duration(milliseconds: 300)),
        failsWith(SafeHttpFailure.timeout),
      );
    });
  });

  test('reports a server that cannot be reached', () async {
    final url = at('/hello');
    await server.close(force: true);

    await expectLater(client.get(url), failsWith(SafeHttpFailure.network));
  });

  test('error messages name the host but never the path or query', () async {
    routes['/secret'] = (request) => redirect(request, 'ftp://elsewhere/');

    try {
      await client.get(at('/secret', host: 'localhost').replace(query: 'k=v'));
      fail('The redirect was followed');
    } on SafeHttpException catch (error) {
      expect(error.message, contains('localhost'));
      expect(error.message, isNot(contains('secret')));
      expect(error.message, isNot(contains('k=v')));
      expect(error.toString(), isNot(contains('k=v')));
    }
  });

  group('text decoding', () {
    test('is UTF-8 by default and never fails on bad bytes', () async {
      routes['/utf8'] = (request) => request.response
        ..add(utf8.encode('বাংলা সিনেমা'))
        ..add([0xFF])
        ..close();

      final response = await client.get(at('/utf8'));

      expect(response.body, 'বাংলা সিনেমা\u{FFFD}');
    });

    test('is Latin-1 when the server says so', () async {
      routes['/latin1'] = (request) => request.response
        ..headers.set('content-type', 'text/html; charset=ISO-8859-1')
        ..add(latin1.encode('Amélie'))
        ..close();

      final response = await client.get(at('/latin1'));

      expect(response.body, 'Amélie');
    });
  });

  group('probe', () {
    test('reports where a URL leads without downloading it', () async {
      var sent = 0;
      routes['/a'] = (request) => redirect(request, '/big.mkv');
      routes['/big.mkv'] = (request) async {
        try {
          for (var i = 0; i < 200; i++) {
            request.response.add(List.filled(64 * 1024, 0));
            sent += 64 * 1024;
            await request.response.flush();
            await Future<void>.delayed(const Duration(milliseconds: 1));
          }
          await request.response.close();
        } on Object {
          // The client hung up.
        }
      };

      final response = await client.probe(at('/a'));

      expect(response.url, at('/big.mkv'));
      expect(response.statusCode, 200);
      expect(response.bodyBytes, isEmpty);
      expect(seen.last.headers.value('range'), 'bytes=0-0');
      // Far more than the client's size limit would have allowed anyway;
      // the point is that it did not wait for it.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(sent, lessThan(200 * 64 * 1024));
    });

    test('follows the same redirect rules as get', () async {
      routes['/out'] = (request) => redirect(request, 'http://example.com/v');
      routes['/loop'] = (request) => redirect(request, '/loop');

      await expectLater(
        client.probe(at('/out')),
        failsWith(SafeHttpFailure.blockedRedirect),
      );
      await expectLater(
        client.probe(at('/loop')),
        failsWith(SafeHttpFailure.tooManyRedirects),
      );
    });

    test('returns an error status like any other answer', () async {
      final response = await client.probe(at('/missing'));

      expect(response.statusCode, 404);
    });

    test('with a head, gives the first bytes of the file and hangs '
        'up', () async {
      var sent = 0;
      routes['/a'] = (request) => redirect(request, '/big.mkv');
      // A server that knows no "Range": it sends all of it.
      routes['/big.mkv'] = (request) async {
        try {
          for (var chunk = 0; chunk < 400; chunk++) {
            request.response.add(List.filled(64 * 1024, chunk + 1));
            sent++;
            await request.response.flush();
            await Future<void>.delayed(const Duration(milliseconds: 1));
          }
          await request.response.close();
        } on Object {
          // The client hung up.
        }
      };
      routes['/short.mkv'] = (request) => request.response
        ..statusCode = HttpStatus.partialContent
        ..add([1, 2, 3])
        ..close();
      routes['/page'] = (request) => request.response
        ..statusCode = HttpStatus.forbidden
        ..write('Sign in first')
        ..close();

      final big = await client.probe(at('/a'), head: 1024);
      final short = await client.probe(at('/short.mkv'), head: 1024);
      final refused = await client.probe(at('/page'), head: 1024);

      expect(big.url, at('/big.mkv'));
      // No more than was asked for, though far more came.
      expect(big.bodyBytes, List.filled(1024, 1));
      expect(
        seen.map((request) => request.headers.value('range')),
        everyElement('bytes=0-1023'),
      );
      // A file shorter than that is given whole.
      expect(short.bodyBytes, [1, 2, 3]);
      // What is not the file is not read.
      expect(refused.statusCode, 403);
      expect(refused.bodyBytes, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(sent, lessThan(400));
    });
  });

  test('postJson sends a JSON body and returns the answer', () async {
    routes['/login'] = (request) async {
      final body = await utf8.decodeStream(request);
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'echo': jsonDecode(body)}));
      await request.response.close();
    };

    final response = await client.postJson(
      at('/login'),
      {'Username': 'guest', 'Pw': ''},
      headers: {'X-Auth': 'x'},
    );

    expect(seen.single.method, 'POST');
    // Sent with its length, not chunked: Emby ignores a chunked body.
    expect(seen.single.headers.contentLength, 28);
    expect(seen.single.headers.chunkedTransferEncoding, isFalse);
    expect(seen.single.headers.contentType?.mimeType, 'application/json');
    expect(seen.single.headers.value('x-auth'), 'x');
    expect(jsonDecode(response.body), {
      'echo': {'Username': 'guest', 'Pw': ''},
    });
  });

  group('postForm', () {
    test('sends the fields as a form and returns the answer', () async {
      late String sent;
      routes['/token'] = (request) async {
        sent = await utf8.decodeStream(request);
        request.response
          // What a sign-in service answers while the user has not agreed yet.
          ..statusCode = 428
          ..headers.contentType = ContentType.json
          ..write('{"error":"authorization_pending"}');
        await request.response.close();
      };
      const fields = {
        'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
        'code': 'a b+c/d=e&f',
        'name': 'ধারা',
      };

      final response = await client.postForm(at('/token'), fields);

      final request = seen.single;
      expect(request.method, 'POST');
      expect(
        request.headers.value(HttpHeaders.contentTypeHeader),
        'application/x-www-form-urlencoded',
      );
      // With its length, in one piece, like every body the client sends.
      expect(request.headers.contentLength, utf8.encode(sent).length);
      expect(request.headers.chunkedTransferEncoding, isFalse);
      // Every sign that means something in a form is escaped.
      expect(sent, isNot(contains(' ')));
      expect('&'.allMatches(sent), hasLength(fields.length - 1));
      expect(Uri.splitQueryString(sent), fields);
      // Any status is an answer, to be read by whoever asked.
      expect(response.statusCode, 428);
      expect(jsonDecode(response.body), {'error': 'authorization_pending'});
    });

    test('never follows a redirect: the fields reach the host that was '
        'asked and nobody else', () async {
      for (final status in const [301, 302, 303, 307, 308]) {
        seen.clear();
        routes['/token'] = (request) async {
          await request.drain<void>();
          request.response
            ..statusCode = status
            ..headers.set(
              HttpHeaders.locationHeader,
              at('/hello', host: 'localhost').toString(),
            );
          await request.response.close();
        };

        final response = await client.postForm(at('/token'), {'code': 'x'});

        expect(response.statusCode, status);
        expect(seen.map((request) => request.uri.path), ['/token']);
      }
    });

    test('refuses a host that is not allowed, without contacting anyone',
        () async {
      await expectLater(
        client.postForm(at('/token', host: 'localhost.localdomain'), const {}),
        failsWith(SafeHttpFailure.blockedUrl),
      );
      expect(seen, isEmpty);
    });
  });

  group('postBytes and patchBytes', () {
    // Not text: every value a byte can have, twice over.
    final bytes = [for (var i = 0; i < 512; i++) i % 256];

    test('send the bytes as they are, named as the caller says', () async {
      for (final method in const ['POST', 'PATCH']) {
        seen.clear();
        late List<int> sent;
        routes['/upload'] = (request) async {
          sent = [
            for (final chunk in await request.toList()) ...chunk,
          ];
          request.response
            ..headers.contentType = ContentType.json
            ..write('{"id":"1"}');
          await request.response.close();
        };
        final send = method == 'POST' ? client.postBytes : client.patchBytes;

        final response = await send(
          at('/upload'),
          bytes,
          contentType: 'multipart/related; boundary=dhara',
          headers: {'Authorization': 'Bearer t'},
        );

        final request = seen.single;
        expect(request.method, method);
        expect(
          request.headers.value(HttpHeaders.contentTypeHeader),
          'multipart/related; boundary=dhara',
        );
        expect(request.headers.contentLength, bytes.length);
        expect(request.headers.chunkedTransferEncoding, isFalse);
        expect(request.headers.value('authorization'), 'Bearer t');
        expect(sent, bytes);
        expect(jsonDecode(response.body), {'id': '1'});
      }
    });

    test('never follow a redirect', () async {
      routes['/upload'] = (request) async {
        await request.drain<void>();
        request.response
          ..statusCode = HttpStatus.temporaryRedirect
          ..headers.set(HttpHeaders.locationHeader, '/hello');
        await request.response.close();
      };

      final posted = await client.postBytes(
        at('/upload'),
        bytes,
        contentType: 'application/gzip',
      );
      final patched = await client.patchBytes(
        at('/upload'),
        bytes,
        contentType: 'application/gzip',
      );

      expect(posted.statusCode, 307);
      expect(patched.statusCode, 307);
      expect(seen.map((request) => request.uri.path), ['/upload', '/upload']);
    });

    test('the size limit is for the answer', () async {
      routes['/upload'] = (request) async {
        await request.drain<void>();
        request.response.write('x' * 2000);
        await request.response.close();
      };

      await expectLater(
        client.patchBytes(
          at('/upload'),
          bytes,
          contentType: 'application/gzip',
          maxBytes: 1000,
        ),
        failsWith(SafeHttpFailure.tooLarge),
      );
    });
  });

  group('download', () {
late Directory folder;

    setUp(() => folder = Directory.systemTemp.createTempSync('dhara-http-'));
    tearDown(() => folder.deleteSync(recursive: true));

    File target([String name = 'file.bin']) =>
        File('${folder.path}${Platform.pathSeparator}$name');

    test('saves a large body to a file as it arrives', () async {
      final body = List.generate(300000, (i) => i % 251);
      routes['/file'] = (request) async {
        request.response
          ..contentLength = body.length
          ..headers.contentType = ContentType.binary;
        for (var from = 0; from < body.length; from += 50000) {
          request.response.add(body.sublist(from, from + 50000));
          await request.response.flush();
        }
        await request.response.close();
      };
      target().writeAsStringSync('what was there before');
      final progress = <(int, int?)>[];

      final response = await client.download(
        at('/file'),
        target(),
        maxBytes: 1000000,
        onProgress: (received, total) => progress.add((received, total)),
      );

      expect(response.statusCode, 200);
      expect(response.bodyBytes, isEmpty);
      expect(response.header('content-type'), 'application/octet-stream');
      expect(target().readAsBytesSync(), body);
      expect(progress.last, (300000, 300000));
      expect(progress.length, greaterThan(1));
      // Like every request: no cookie, nothing about the user.
      expect(seen.single.cookies, isEmpty);
      expect(seen.single.headers.value('user-agent'), 'Dhara');
    });

    test('saves nothing unless the answer is a plain 200', () async {
      routes['/gone'] = (request) => request.response
        ..statusCode = HttpStatus.notFound
        ..write('no such file')
        ..close();

      final response = await client.download(
        at('/gone'),
        target(),
        maxBytes: 1000,
      );

      expect(response.statusCode, 404);
      expect(target().existsSync(), isFalse);
    });

    test('follows the same redirect rules as get', () async {
      routes['/moved'] = (request) => redirect(request, '/hello');
      routes['/away'] =
          (request) => redirect(request, 'http://example.invalid/file');

      final response =
          await client.download(at('/moved'), target(), maxBytes: 1000);
      expect(response.url, at('/hello'));
      expect(target().readAsStringSync(), 'hello');

      await expectLater(
        client.download(at('/away'), target('other.bin'), maxBytes: 1000),
        failsWith(SafeHttpFailure.blockedRedirect),
      );
      await expectLater(
        client.download(
          Uri.parse('http://example.invalid/file'),
          target('other.bin'),
          maxBytes: 1000,
        ),
        failsWith(SafeHttpFailure.blockedUrl),
      );
      expect(target('other.bin').existsSync(), isFalse);
    });

    test('stops a body that is too large, said or not', () async {
      routes['/big'] = (request) => request.response
        ..contentLength = 2000
        ..add(List.filled(2000, 0x61))
        ..close();
      routes['/stream'] = (request) async {
        try {
          for (var i = 0; i < 64; i++) {
            request.response.add(List.filled(4096, 0x61));
            await request.response.flush();
            await Future<void>.delayed(const Duration(milliseconds: 1));
          }
          await request.response.close();
        } on Object {
          // The client hung up, as it should.
        }
      };

      await expectLater(
        client.download(at('/big'), target(), maxBytes: 1000),
        failsWith(SafeHttpFailure.tooLarge),
      );
      // Refused before a byte was written.
      expect(target().existsSync(), isFalse);

      await expectLater(
        client.download(at('/stream'), target(), maxBytes: 10000),
        failsWith(SafeHttpFailure.tooLarge),
      );
      expect(target().lengthSync(), lessThanOrEqualTo(10000));
    });

    test('gives up on a body that stops arriving', () async {
      routes['/stall'] = (request) async {
        request.response.add(List.filled(1000, 0x61));
        await request.response.flush();
        // Never finishes.
      };

      await expectLater(
        client.download(
          at('/stall'),
          target(),
          maxBytes: 100000,
          stallTimeout: const Duration(milliseconds: 300),
        ),
        failsWith(SafeHttpFailure.timeout),
      );
    });

    test('says so when the file cannot be written', () async {
      final nowhere = File(
        '${folder.path}${Platform.pathSeparator}missing'
        '${Platform.pathSeparator}file.bin',
      );

      await expectLater(
        client.download(at('/hello'), nowhere, maxBytes: 1000),
        throwsA(isA<FileSystemException>()),
      );
    });

    group('taking a download up again', () {
      final body = List.generate(300000, (i) => i % 251);
      const modified = 'Wed, 09 Dec 2026 10:00:00 GMT';

      /// Serves [bytes] as a file server does: whole, or from where `Range`
      /// asks if `If-Range` names this version of the file ([tag] or
      /// [modified]). With [breakAfter] the connection is dropped once
      /// that many bytes of an answer are out.
      void serveFile(
        String path,
        List<int> bytes, {
        String? tag = '"v1"',
        bool ranges = true,
        int? breakAfter,
      }) {
        routes[path] = (request) async {
          final response = request.response
            ..headers.contentType = ContentType.binary
            ..headers.set(HttpHeaders.lastModifiedHeader, modified);
          if (tag != null) response.headers.set(HttpHeaders.etagHeader, tag);
          final range = RegExp(r'^bytes=(\d+)-$')
              .firstMatch(request.headers.value(HttpHeaders.rangeHeader) ?? '');
          final condition = request.headers.value(HttpHeaders.ifRangeHeader);
          final same =
              condition == null || condition == tag || condition == modified;
          var from = 0;
          if (ranges && range != null && same) {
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
          final end = breakAfter == null ? bytes.length : from + breakAfter;
          try {
            response.add(bytes.sublist(from, end));
            await response.flush();
            // Short of what was promised: the connection is dropped.
            await response.close();
          } on Object {
            // As meant, where it breaks off.
          }
        };
      }

      test('a download that may be taken up again asks for the file as it '
          'is, and hears what the server calls it', () async {
        serveFile('/film', body);

        final response = await client.download(
          at('/film'),
          target(),
          maxBytes: 1000000,
          resume: ResumeFrom.start,
        );

        expect(response.statusCode, 200);
        expect(response.savedFrom, 0);
        expect(response.totalBytes, body.length);
        expect(response.validator, '"v1"');
        expect(target().readAsBytesSync(), body);
        expect(seen.single.headers.value('accept-encoding'), 'identity');
        expect(seen.single.headers.value('range'), isNull);
        expect(seen.single.headers.value('if-range'), isNull);
      });

      test('goes on where it broke off', () async {
        serveFile('/film', body, breakAfter: 100000);
        await expectLater(
          client.download(
            at('/film'),
            target(),
            maxBytes: 1000000,
            resume: ResumeFrom.start,
          ),
          failsWith(SafeHttpFailure.network),
        );
        final had = target().lengthSync();
        expect(had, inInclusiveRange(1, 100000));
        expect(target().readAsBytesSync(), body.sublist(0, had));

        serveFile('/film', body);
        final progress = <(int, int?)>[];
        final response = await client.download(
          at('/film'),
          target(),
          maxBytes: 1000000,
          resume: ResumeFrom(length: had, validator: '"v1"', total: 300000),
          onProgress: (received, total) => progress.add((received, total)),
        );

        expect(response.statusCode, 206);
        expect(response.savedFrom, had);
        expect(response.totalBytes, 300000);
        expect(target().readAsBytesSync(), body);
        expect(seen.last.headers.value('range'), 'bytes=$had-');
        expect(seen.last.headers.value('if-range'), '"v1"');
        // Counted over the whole file, not over the rest.
        expect(progress.first.$1, greaterThan(had));
        expect(progress.last, (300000, 300000));
      });

      test('goes on from the length it is told, whatever lies behind it',
          () async {
        serveFile('/film', body);
        // More on the disk than is known to be good.
        target().writeAsBytesSync([
          ...body.sublist(0, 50000),
          ...List.filled(7000, 0xee),
        ]);

        final response = await client.download(
          at('/film'),
          target(),
          maxBytes: 1000000,
          resume: const ResumeFrom(length: 50000, validator: '"v1"'),
        );

        expect(response.savedFrom, 50000);
        expect(target().readAsBytesSync(), body);
      });

      test('takes the date of the file where the server gives no better name',
          () async {
        serveFile('/film', body, tag: 'W/"weak"');
        target().writeAsBytesSync(body.sublist(0, 1000));

        final first = await client.get(at('/film'), maxBytes: 1000000);
        // A weak name may stay while the bytes change: not gone by.
        expect(first.validator, modified);

        final response = await client.download(
          at('/film'),
          target(),
          maxBytes: 1000000,
          resume: ResumeFrom(length: 1000, validator: first.validator),
        );
        expect(response.savedFrom, 1000);
        expect(target().readAsBytesSync(), body);

        routes['/bare'] = (request) => request.response
          ..write('x')
          ..close();
        expect((await client.get(at('/bare'))).validator, isNull);
      });

      test('starts again when the file changed on the server', () async {
        final changed = List.generate(200000, (i) => (i * 7) % 253);
        serveFile('/film', changed, tag: '"v2"');
        target().writeAsBytesSync(body.sublist(0, 80000));

        final response = await client.download(
          at('/film'),
          target(),
          maxBytes: 1000000,
          resume: const ResumeFrom(
            length: 80000,
            validator: '"v1"',
            total: 300000,
          ),
        );

        // The rest was asked for, on the condition that it is still "v1".
        expect(seen.single.headers.value('range'), 'bytes=80000-');
        expect(response.statusCode, 200);
        expect(response.savedFrom, 0);
        expect(response.totalBytes, 200000);
        expect(response.validator, '"v2"');
        expect(target().readAsBytesSync(), changed);
      });

      test('starts again on a server that knows no ranges', () async {
        serveFile('/film', body, ranges: false);
        target().writeAsBytesSync(body.sublist(0, 80000));

        final response = await client.download(
          at('/film'),
          target(),
          maxBytes: 1000000,
          resume: const ResumeFrom(length: 80000, validator: '"v1"'),
        );

        expect(response.savedFrom, 0);
        expect(target().readAsBytesSync(), body);
      });

      test('asks for the whole file when nothing says the rest would fit',
          () async {
        serveFile('/film', body);

        // Nothing to name the file by.
        target().writeAsBytesSync(body.sublist(0, 80000));
        var response = await client.download(
          at('/film'),
          target(),
          maxBytes: 1000000,
          resume: const ResumeFrom(length: 80000),
        );
        expect(seen.last.headers.value('range'), isNull);
        expect(response.savedFrom, 0);
        expect(target().readAsBytesSync(), body);

        // Less on the disk than was thought.
        target().writeAsBytesSync(body.sublist(0, 500));
        response = await client.download(
          at('/film'),
          target(),
          maxBytes: 1000000,
          resume: const ResumeFrom(length: 80000, validator: '"v1"'),
        );
        expect(seen.last.headers.value('range'), isNull);
        expect(response.savedFrom, 0);
        expect(target().readAsBytesSync(), body);

        // No file at all.
        target().deleteSync();
        response = await client.download(
          at('/film'),
          target(),
          maxBytes: 1000000,
          resume: const ResumeFrom(length: 80000, validator: '"v1"'),
        );
        expect(seen.last.headers.value('range'), isNull);
        expect(target().readAsBytesSync(), body);
      });

      test('writes nothing when the answer is not the rest that was asked for',
          () async {
        final had = body.sublist(0, 80000);
        void answer(
          String path,
          int status, {
          String? range,
          String? packing,
          int? length,
        }) {
          routes[path] = (request) {
            final response = request.response..statusCode = status;
            if (range != null) {
              response.headers.set(HttpHeaders.contentRangeHeader, range);
            }
            if (packing != null) {
              response.headers.set(HttpHeaders.contentEncodingHeader, packing);
            }
            if (length != null) response.contentLength = length;
            response
              ..add(List.filled(100, 0x61))
              ..close();
          };
        }

        // From another place in the file.
        answer('/elsewhere', 206, range: 'bytes 0-99/300000');
        answer('/later', 206, range: 'bytes 90000-90099/300000');
        // Not to the end of the file.
        answer('/short', 206, range: 'bytes 80000-80099/300000');
        // A file of another length than it was.
        answer('/other', 206, range: 'bytes 80000-80099/80100');
        // Not as long as it says.
        answer(
          '/wrong',
          206,
          range: 'bytes 80000-299999/300000',
          length: 100,
        );
        // Without saying which part it is.
        answer('/unsaid', 206);
        answer('/odd', 206, range: 'lines 80000-299999/300000');
        // Packed, though asked not to.
        answer('/packed', 206, range: 'bytes 80000-80099/80100', packing: 'br');
        // No such part, or no such file.
        answer('/beyond', 416);
        answer('/gone', 404);

        for (final path in const [
          '/elsewhere',
          '/later',
          '/short',
          '/other',
          '/wrong',
          '/unsaid',
          '/odd',
          '/packed',
          '/beyond',
          '/gone',
        ]) {
          target().writeAsBytesSync(had);
          final response = await client.download(
            at(path),
            target(),
            maxBytes: 1000000,
            resume: const ResumeFrom(
              length: 80000,
              validator: '"v1"',
              total: 300000,
            ),
          );
          expect(response.savedFrom, isNull, reason: path);
          expect(target().readAsBytesSync(), had, reason: path);
        }

        // A part nobody asked for is not written either.
        target().deleteSync();
        final unasked = await client.download(
          at('/elsewhere'),
          target(),
          maxBytes: 1000000,
          resume: ResumeFrom.start,
        );
        expect(unasked.savedFrom, isNull);
        expect(target().existsSync(), isFalse);
        final plain =
            await client.download(at('/elsewhere'), target(), maxBytes: 1000);
        expect(plain.savedFrom, isNull);
        expect(target().existsSync(), isFalse);
      });

      test('a packed answer to a whole download is not kept either', () async {
        routes['/packed'] = (request) => request.response
          ..headers.set(HttpHeaders.contentEncodingHeader, 'br')
          ..add(List.filled(100, 0x61))
          ..close();

        final response = await client.download(
          at('/packed'),
          target(),
          maxBytes: 1000000,
          resume: ResumeFrom.start,
        );

        expect(response.savedFrom, isNull);
        expect(target().existsSync(), isFalse);
      });

      test('a rest that ends before the file is whole is no success', () async {
        // Sent in pieces, so the connection does not say it was cut short.
        routes['/cut'] = (request) => request.response
          ..statusCode = HttpStatus.partialContent
          ..headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes 80000-299999/300000',
          )
          ..add(body.sublist(80000, 80100))
          ..close();
        target().writeAsBytesSync(body.sublist(0, 80000));

        await expectLater(
          client.download(
            at('/cut'),
            target(),
            maxBytes: 1000000,
            resume: const ResumeFrom(length: 80000, validator: '"v1"'),
          ),
          failsWith(SafeHttpFailure.network),
        );
        // What did come is kept, to go on from.
        expect(target().readAsBytesSync(), body.sublist(0, 80100));
      });

      test('the whole file may be no longer than the limit', () async {
        serveFile('/film', body);
        final had = body.sublist(0, 80000);
        target().writeAsBytesSync(had);

        await expectLater(
          client.download(
            at('/film'),
            target(),
            // More than the rest, less than the whole.
            maxBytes: 250000,
            resume: const ResumeFrom(length: 80000, validator: '"v1"'),
          ),
          failsWith(SafeHttpFailure.tooLarge),
        );
        expect(target().readAsBytesSync(), had);
      });

      test('a rest that comes longer than it said is cut off', () async {
        routes['/more'] = (request) async {
          // No length given, so more can come than the range says.
          request.response
            ..statusCode = HttpStatus.partialContent
            ..headers.set(
              HttpHeaders.contentRangeHeader,
              'bytes 1000-1999/2000',
            );
          try {
            for (var i = 0; i < 64; i++) {
              request.response.add(List.filled(4096, 0x61));
              await request.response.flush();
              await Future<void>.delayed(const Duration(milliseconds: 1));
            }
            await request.response.close();
          } on Object {
            // The client hung up, as it should.
          }
        };
        target().writeAsBytesSync(List.filled(1000, 0x62));

        await expectLater(
          client.download(
            at('/more'),
            target(),
            maxBytes: 1000000,
            resume: const ResumeFrom(length: 1000, validator: '"v1"'),
          ),
          failsWith(SafeHttpFailure.tooLarge),
        );
        expect(target().lengthSync(), lessThanOrEqualTo(2000));
      });

      test('what is asked of the server goes along on a redirect, the '
          'caller\'s own headers only to the first host', () async {
        serveFile('/film', body);
        routes['/moved'] = (request) => redirect(
              request,
              '${at('/film', host: 'localhost')}',
            );
        target().writeAsBytesSync(body.sublist(0, 80000));

        final response = await client.download(
          at('/moved'),
          target(),
          maxBytes: 1000000,
          headers: const {'x-token': 'secret'},
          resume: const ResumeFrom(length: 80000, validator: '"v1"'),
        );

        expect(response.savedFrom, 80000);
        expect(target().readAsBytesSync(), body);
        expect(seen, hasLength(2));
        expect(seen.first.headers.value('x-token'), 'secret');
        expect(seen.last.headers.value('x-token'), isNull);
        for (final request in seen) {
          expect(request.headers.value('range'), 'bytes=80000-');
          expect(request.headers.value('if-range'), '"v1"');
          expect(request.headers.value('accept-encoding'), 'identity');
        }
      });

      test('says what is coming before the file is touched', () async {
        serveFile('/film', body);
        target().writeAsBytesSync(body.sublist(0, 80000));
        final told = <(int, int?, String?, int)>[];
        void note(int from, int? total, String? validator) =>
            told.add((from, total, validator, target().lengthSync()));

        // The rest of the same file...
        await client.download(
          at('/film'),
          target(),
          maxBytes: 1000000,
          resume: const ResumeFrom(length: 50000, validator: '"v1"'),
          onSaving: note,
        );
        // ...and a file that is another one by now, which comes whole.
        await client.download(
          at('/film'),
          target(),
          maxBytes: 1000000,
          resume: const ResumeFrom(length: 50000, validator: '"v0"'),
          onSaving: note,
        );
        // Nothing is said where nothing is written.
        await client.download(
          at('/nothing'),
          target(),
          maxBytes: 1000000,
          resume: ResumeFrom.start,
          onSaving: note,
        );

        expect(told, [
          (50000, 300000, '"v1"', 80000),
          (0, 300000, '"v1"', 300000),
        ]);
      });

      test('a download that is not one to take up again is as it was',
          () async {
        serveFile('/film', body);

        final response =
            await client.download(at('/film'), target(), maxBytes: 1000000);

        expect(response.savedFrom, 0);
        expect(seen.single.headers.value('accept-encoding'), isNot('identity'));
        expect(seen.single.headers.value('range'), isNull);
        expect(target().readAsBytesSync(), body);
      });
    });
  });
}
