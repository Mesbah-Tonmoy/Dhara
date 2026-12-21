// Against a stand-in for the Drive API on the loopback interface, which
// holds files in memory and speaks as Google's reference says.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dhara/features/google/google_auth.dart';
import 'package:dhara/features/google/google_drive.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/stand_in_drive.dart';

const _own = 'dhara-sync-dhara-0000000000000001.json.gz';
const _other = 'dhara-sync-dhara-0000000000000002.json.gz';

void main() {
  late StandInDrive server;
  late GoogleDrive drive;

  /// What the sign-in is asked for: `true` for a new token.
  late List<bool> tokensAsked;

  /// What the sign-in gives: the first when asked, the next ones each
  /// time a new one is asked for.
  late List<String> tokens;

  // Not text: every value a byte can have, and line breaks in it.
  final bytes = Uint8List.fromList([
    for (var i = 0; i < 700; i++) i % 256,
    ...utf8.encode('\r\n--dhara\r\n'),
  ]);

  Matcher fails(GoogleFailure failure) => throwsA(
    isA<GoogleException>().having((e) => e.failure, 'failure', failure),
  );

  /// Whether [request] looks for the app's folder.
  bool looksForFolder(HttpRequest request) =>
      request.uri.queryParameters['q']?.contains('mimeType') ?? false;

  /// Answers the next request (or every one) with [status] and [body].
  /// The look for the app's folder, which is there, is left to Drive;
  /// with [folder] it is that look alone which gets the answer.
  void answerWith(
    int status,
    Object? body, {
    bool always = false,
    bool folder = false,
  }) {
    if (!folder) server.appFolder;
    server.intercept = (request) async {
      if (looksForFolder(request) != folder) return false;
      if (!always) server.intercept = null;
      await request.drain<void>();
      request.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(body is String ? body : jsonEncode(body));
      await request.response.close();
      return true;
    };
  }

  setUp(() async {
    server = await StandInDrive.start();
    tokensAsked = [];
    tokens = ['access-1'];
    var given = 0;
    drive = server.drive(({bool fresh = false}) async {
      tokensAsked.add(fresh);
      if (fresh && given < tokens.length - 1) given++;
      return tokens[given];
    });
    addTearDown(drive.close);
    addTearDown(server.close);
  });

  group('listing', () {
    test('asks for the app\'s own folder, and takes only sync files', () async {
      final own = server.put(_own, [1, 2, 3]);
      final other = server.put(_other, [4, 5]);
      server
        ..put('notes.txt', [6])
        ..put('$_own.tmp', [7])
        ..put('dhara-sync-UPPER-CASE.json.gz', [8])
        // Not in the app's folder: Drive does not list it there.
        ..put(_other, [9], parents: const ['root']);
      // In the bin, and written last: not listed either.
      server.files[server.put(_other, [9, 9, 9])]!.trashed = true;

      final files = await drive.list();

      // First the folder the app made, then what is in it.
      final [(lookupMethod, lookup), (method, asked)] = server.asked;
      expect(lookupMethod, 'GET');
      expect(lookup.path, '/drive/v3/files');
      expect(lookup.queryParameters, {
        'spaces': 'drive',
        'q':
            "mimeType = 'application/vnd.google-apps.folder' and "
            "name = 'Dhara' and trashed = false",
        'orderBy': 'createdTime',
        'fields': 'files(id,name,mimeType)',
        'pageSize': '10',
      });
      expect(method, 'GET');
      expect(asked.path, '/drive/v3/files');
      expect(asked.queryParameters, {
        'spaces': 'drive',
        'q': "'${server.appFolder}' in parents and trashed = false",
        'fields': 'nextPageToken,files(id,name,size,modifiedTime)',
        'pageSize': '100',
      });
      expect(tokensAsked, [false, false]);
      expect(files.map((file) => (file.name, file.id, file.size)), [
        (_own, own, 3),
        (_other, other, 2),
      ]);
      expect(files.first.modified.isBefore(files.last.modified), isTrue);
    });

    test('of two files with one name, lists the one written last', () async {
      server.put(_own, [1]);
      final later = server.put(_own, [2, 2]);
      final first = server.put(_other, [3]);
      final second = server.put(_other, [4]);
      // The first of them is written again, after the second.
      server.files[first]!
        ..bytes = Uint8List.fromList([5, 5, 5])
        ..modified = server.files[second]!.modified.add(
          const Duration(seconds: 5),
        );

      final files = await drive.list();

      expect(files.map((file) => (file.name, file.id)), [
        (_own, later),
        (_other, first),
      ]);
    });

    test('reads a listing that comes in pages', () async {
      final names = [
        for (var i = 10; i < 17; i++)
          'dhara-sync-dhara-00000000000000$i.json.gz',
      ];
      for (final name in names) {
        server.put(name, [1]);
      }
      server.pageLimit = 3;

      final files = await drive.list();

      expect(files.map((file) => file.name), names);
      expect(
        server.asked.map((request) => request.$2.queryParameters['pageToken']),
        [null, null, '3', '6'],
        reason: 'the look for the folder, then three pages',
      );
    });

    test('lists nothing, and asks no more, while the app has made no '
        'folder; one the user made is not the app\'s', () async {
      expect(await drive.list(), isEmpty);
      expect(server.asked, hasLength(1));

      // Drive shows the app only what the app made, so a folder of the
      // user's is not in its answer. One of another name, or one in the
      // bin, is not asked for.
      server.makeFolder('Films');
      final binned = server.makeFolder('Dhara');
      server.folders[binned]!.trashed = true;
      server.put(_own, [1], parents: [binned]);
      server.asked.clear();

      expect(await drive.list(), isEmpty);
      expect(server.asked, hasLength(1));
    });

    test(
      'of two folders the app made, the one made first is the one',
      () async {
        final first = server.makeFolder('Dhara');
        final second = server.makeFolder('Dhara');
        server
          ..put(_own, [1], parents: [second])
          ..put(_other, [2, 2], parents: [first]);

        final files = await drive.list();

        expect(files.map((file) => file.name), [_other]);
        // And a new file goes there too.
        await drive.write(_own, bytes);
        expect(server.files.values.last.parents, [first]);
      },
    );

    test('takes no answer about the folder that is not one, and no '
        'folder that is not as Drive documents it', () async {
      for (final answer in <Object?>[
        'not json',
        <String, Object?>{},
        {'files': 'none'},
        {
          'files': ['a folder'],
        },
      ]) {
        answerWith(200, answer, folder: true);
        await expectLater(
          drive.list(),
          fails(GoogleFailure.unexpected),
          reason: '$answer',
        );
      }

      const type = 'application/vnd.google-apps.folder';
      answerWith(200, {
        'files': [
          {'id': '../x', 'name': 'Dhara', 'mimeType': type},
          {'id': "a' or 'b", 'name': 'Dhara', 'mimeType': type},
          {'id': 7, 'name': 'Dhara', 'mimeType': type},
          {'id': 'id-1', 'name': 'Other', 'mimeType': type},
          {'id': 'id-2', 'name': 'Dhara', 'mimeType': 'application/gzip'},
          {'id': 'id-3', 'name': 'Dhara'},
        ],
      }, folder: true);
      server.asked.clear();

      expect(await drive.list(), isEmpty);
      expect(server.asked, hasLength(1), reason: 'no folder, no listing');
    });

    test('stops at ten pages, whatever Drive says comes after', () async {
      answerWith(200, {
        'files': <Object?>[],
        'nextPageToken': 'again',
      }, always: true);

      expect(await drive.list(), isEmpty);
      expect(server.asked, hasLength(11), reason: 'the folder, ten pages');
    });

    test('leaves out entries that are not as Drive documents them', () async {
      Map<String, Object?> entry(String number, {Object? id, Object? time}) => {
        'id': id ?? 'id-$number',
        'name': 'dhara-sync-dhara-000000000000000$number.json.gz',
        'size': '10',
        'modifiedTime': time ?? '2026-12-18T10:00:00.000Z',
      };
      answerWith(200, {
        'files': [
          entry('1'),
          entry('2', id: '../../etc'),
          entry('3', id: 'a/b'),
          entry('4', id: 'a?alt=media&x'),
          entry('5', id: ''),
          entry('6', id: 7),
          entry('7', id: 'a' * 129),
          entry('8', time: 'yesterday'),
          entry('9', time: 7),
          {...entry('a')}..remove('modifiedTime'),
          {...entry('b'), 'name': 7},
          {
            ...entry('c'),
            'name': '../dhara-sync-dhara-0000000000000001.json.gz',
          },
          // A length that is none is no length; the file is still one.
          {...entry('d'), 'size': '-5'},
          {...entry('e'), 'size': 12},
          {...entry('f')}..remove('size'),
        ],
      });

      final files = await drive.list();

      expect(files.map((file) => (file.id, file.size)), [
        ('id-1', 10),
        ('id-d', null),
        ('id-e', null),
        ('id-f', null),
      ]);
    });

    test('takes no listing that is not one', () async {
      for (final answer in <Object?>[
        'not json',
        '',
        [<String, Object?>{}],
        <String, Object?>{},
        {'files': 'none'},
        {
          'files': ['a file'],
        },
        {'files': <Object?>[], 'nextPageToken': 7},
        {'files': <Object?>[], 'nextPageToken': 'a b'},
        {'files': <Object?>[], 'nextPageToken': 'a' * 5000},
      ]) {
        answerWith(200, answer);
        await expectLater(
          drive.list(),
          fails(GoogleFailure.unexpected),
          reason: '$answer',
        );
      }
    });
  });

  group('reading', () {
    test('gives what the file holds, byte for byte', () async {
      final id = server.put(_other, bytes);
      final file = (await drive.list()).single;
      server.asked.clear();

      final got = await drive.read(file, maxBytes: 1 << 20);

      expect(got, bytes);
      final (method, asked) = server.asked.single;
      expect(method, 'GET');
      expect(asked.path, '/drive/v3/files/$id');
      expect(asked.queryParameters, {'alt': 'media'});
    });

    test('gives nothing for a file that is gone', () async {
      server.put(_other, bytes);
      final file = (await drive.list()).single;
      server.files.clear();

      expect(await drive.read(file, maxBytes: 1 << 20), isNull);
    });

    test('does not fetch a file the listing says is too long', () async {
      server.put(_other, bytes);
      final file = (await drive.list()).single;
      server.asked.clear();

      expect(await drive.read(file, maxBytes: bytes.length - 1), isNull);
      expect(server.asked, isEmpty);
      expect(await drive.read(file, maxBytes: bytes.length), bytes);
    });

    test('stops a file that comes longer than the listing said', () async {
      final id = server.put(_other, bytes);
      final file = (await drive.list()).single;
      server.files[id]!.bytes = Uint8List(200000);

      expect(await drive.read(file, maxBytes: 1000), isNull);
    });

    test('is not sent on to another host', () async {
      server.put(_other, bytes);
      final file = (await drive.list()).single;
      final seen = <String>[];
      server.intercept = (request) async {
        seen.add('${request.headers.host}${request.uri.path}');
        request.response
          ..statusCode = HttpStatus.found
          ..headers.set(
            HttpHeaders.locationHeader,
            'http://localhost:${request.connectionInfo!.localPort}/elsewhere',
          );
        await request.response.close();
        return true;
      };

      await expectLater(
        drive.read(file, maxBytes: 1 << 20),
        fails(GoogleFailure.unexpected),
      );
      expect(seen, ['127.0.0.1/drive/v3/files/${file.id}']);
    });
  });

  group('writing', () {
    test('a new file goes into the app\'s own folder, with its name and '
        'what it holds', () async {
      await drive.write(_own, bytes);

      // The first time, the folder is looked for and made.
      expect(
        [for (final (method, url) in server.asked) '$method ${url.path}'],
        [
          'GET /drive/v3/files',
          'POST /drive/v3/files',
          'POST /upload/drive/v3/files',
        ],
      );
      expect(server.asked.last.$2.queryParameters, {
        'uploadType': 'multipart',
        'fields': 'id',
      });
      final folder = server.folders.entries.single;
      expect(folder.value.name, 'Dhara');
      final stored = server.files.values.single;
      expect(stored.name, _own);
      expect(stored.parents, [folder.key]);
      expect(stored.bytes, bytes);

      // The next file goes into the same folder, and so does another
      // copy's: no second folder is made.
      await drive.write(_other, bytes);
      final elsewhere = server.drive(
        ({bool fresh = false}) async => 'access-1',
      );
      addTearDown(elsewhere.close);
      await elsewhere.write('dhara-sync-dhara-00000000000000cc.json.gz', bytes);
      expect(server.folders, hasLength(1));
      expect(server.files.values.map((file) => file.parents.single).toSet(), {
        folder.key,
      });
      server.files.removeWhere((id, file) => file.name != _own);
      // And it is there for whoever lists and reads after.
      final file = (await drive.list()).single;
      expect(await drive.read(file, maxBytes: 1 << 20), bytes);
    });

    test('what parts the two parts is new every time', () async {
      final boundaries = <String?>{};
      server.intercept = (request) {
        if (request.uri.path.startsWith('/upload/')) {
          boundaries.add(request.headers.contentType?.parameters['boundary']);
        }
        return false;
      };

      await drive.write(_own, bytes);
      await drive.write(_other, bytes);

      expect(boundaries, hasLength(2));
      for (final boundary in boundaries) {
        expect(boundary, matches(RegExp(r'^dhara[0-9a-f]{32}$')));
      }
      expect(server.files.values.map((file) => file.bytes), [bytes, bytes]);
    });

    test(
      'a file that is there gets new bytes, and stays the one it was',
      () async {
        final id = server.put(_own, [1, 2, 3]);
        final file = (await drive.list()).single;
        server.asked.clear();

        await drive.write(_own, bytes, replacing: file);

        final (method, asked) = server.asked.single;
        expect(method, 'PATCH');
        expect(asked.path, '/upload/drive/v3/files/$id');
        expect(asked.queryParameters, {'uploadType': 'media', 'fields': 'id'});
        expect(server.files.keys, [id]);
        expect(server.files[id]!.bytes, bytes);
        expect(server.files[id]!.name, _own);
      },
    );

    test('a file that is gone since it was listed is made anew', () async {
      server.put(_own, [1, 2, 3]);
      final file = (await drive.list()).single;
      server.files.clear();

      await drive.write(_own, bytes, replacing: file);

      expect(server.files.values.single.bytes, bytes);
      expect(server.files.values.single.name, _own);
    });

    test('nothing but a sync file is written, and none over another', () async {
      server.put(_other, [1]);
      final other = (await drive.list()).single;
      server.asked.clear();

      for (final name in const [
        'notes.txt',
        '',
        '../$_own',
        '$_own.tmp',
        'dhara-sync-.json.gz',
      ]) {
        await expectLater(drive.write(name, bytes), throwsArgumentError);
      }
      await expectLater(
        drive.write(_own, bytes, replacing: other),
        throwsArgumentError,
      );
      expect(server.asked, isEmpty);
      expect(tokensAsked, [false, false], reason: 'the listing alone');
    });

    test('a folder that went since the listing is looked for again, and '
        'made anew if it is gone', () async {
      server.put(_other, [1]);
      await drive.list();
      final gone = server.appFolder;
      server.folders.remove(gone);
      server.asked.clear();

      await drive.write(_own, bytes);

      expect(
        [for (final (method, url) in server.asked) '$method ${url.path}'],
        [
          'POST /upload/drive/v3/files',
          'GET /drive/v3/files',
          'POST /drive/v3/files',
          'POST /upload/drive/v3/files',
        ],
      );
      final made = server.folders.keys.single;
      expect(made, isNot(gone));
      expect(server.files.values.last.name, _own);
      expect(server.files.values.last.parents, [made]);
    });

    test(
      'a folder in the bin is not written into: a new one is made',
      () async {
        final binned = server.appFolder;
        server.folders[binned]!.trashed = true;

        expect(await drive.list(), isEmpty);
        await drive.write(_own, bytes);

        expect(server.folders, hasLength(2));
        expect(server.files.values.single.parents, isNot([binned]));
        expect((await drive.list()).single.name, _own);
      },
    );

    test('a file longer than Drive takes in one piece is not sent', () async {
      await expectLater(
        drive.write(_own, Uint8List(GoogleDrive.maxUploadBytes + 1)),
        fails(GoogleFailure.tooLarge),
      );
      expect(server.asked, isEmpty);
    });

    test('says so when the Drive is full', () async {
      answerWith(403, driveError(403, 'storageQuotaExceeded'));

      await expectLater(
        drive.write(_own, bytes),
        fails(GoogleFailure.driveFull),
      );
    });
  });

  group('the sign-in', () {
    test('goes along with every request, as its token', () async {
      final headers = <String?>[];
      server.intercept = (request) {
        headers.add(request.headers.value(HttpHeaders.authorizationHeader));
        return false;
      };
      server.put(_other, bytes);

      final file = (await drive.list()).single;
      await drive.read(file, maxBytes: 1 << 20);
      await drive.write(_own, bytes);
      await drive.write(_other, bytes, replacing: file);

      // The look for the folder, the listing, and the three after.
      expect(headers, List.filled(5, 'Bearer access-1'));
      expect(tokensAsked, List.filled(5, false));
    });

    test('is asked for a new token, once, when Drive does not take the '
        'one it gave', () async {
      server
        ..accepted = {'access-2'}
        ..put(_other, bytes);
      tokens = ['access-1', 'access-2'];

      final file = (await drive.list()).single;

      expect(tokensAsked, [false, true, false]);
      expect(server.asked, hasLength(3));
      // From then on the new one is what the sign-in gives.
      expect(await drive.read(file, maxBytes: 1 << 20), bytes);
      await drive.write(_own, bytes);
      expect(tokensAsked, [false, true, false, false, false]);
    });

    test('a new token that Drive does not take either ends it', () async {
      server.accepted = {};
      tokens = ['access-1', 'access-2'];

      await expectLater(drive.list(), fails(GoogleFailure.unexpected));
      expect(server.asked, hasLength(2));
      await expectLater(
        drive.write(_own, bytes),
        fails(GoogleFailure.unexpected),
      );
      expect(server.files, isEmpty);
    });

    test('that is over is said to be so, and Drive is not asked', () async {
      final signedOut = server.drive(
        ({bool fresh = false}) async =>
            throw const GoogleException(GoogleFailure.signInEnded),
      );
      addTearDown(signedOut.close);
      server.put(_other, bytes);
      final file = (await drive.list()).single;
      server.asked.clear();

      await expectLater(signedOut.list(), fails(GoogleFailure.signInEnded));
      await expectLater(
        signedOut.read(file, maxBytes: 1 << 20),
        fails(GoogleFailure.signInEnded),
      );
      await expectLater(
        signedOut.write(_own, bytes),
        fails(GoogleFailure.signInEnded),
      );
      expect(server.asked, isEmpty);
    });
  });

  test('says why Drive did not do what it was asked', () async {
    server.put(_other, bytes);
    final file = (await drive.list()).single;
    for (final (status, body, failure) in <(int, Object?, GoogleFailure)>[
      (
        403,
        driveError(403, 'userRateLimitExceeded'),
        GoogleFailure.unreachable,
      ),
      (403, driveError(403, 'rateLimitExceeded'), GoogleFailure.unreachable),
      (403, driveError(403, 'accessNotConfigured'), GoogleFailure.appRefused),
      (
        403,
        {
          'error': {
            'code': 403,
            'status': 'PERMISSION_DENIED',
            'details': [
              {'reason': 'SERVICE_DISABLED'},
            ],
          },
        },
        GoogleFailure.appRefused,
      ),
      (403, driveError(403, 'storageQuotaExceeded'), GoogleFailure.driveFull),
      (403, driveError(403, 'domainPolicy'), GoogleFailure.unexpected),
      (403, {'error': 'no'}, GoogleFailure.unexpected),
      (400, 'Bad request', GoogleFailure.unexpected),
      (429, driveError(429, 'rateLimitExceeded'), GoogleFailure.unreachable),
      (500, 'Internal error', GoogleFailure.unreachable),
      (503, driveError(503, 'backendError'), GoogleFailure.unreachable),
    ]) {
      for (final ask in <Future<Object?> Function()>[
        drive.list,
        () => drive.read(file, maxBytes: 1 << 20),
        () => drive.write(_own, bytes),
        () => drive.write(_other, bytes, replacing: file),
      ]) {
        answerWith(status, body);
        await expectLater(ask(), fails(failure), reason: '$status $body');
      }
    }
    expect(server.files.values.single.bytes, bytes, reason: 'nothing written');
  });

  test('a Drive that cannot be reached is said to be so', () async {
    server.put(_other, bytes);
    final file = (await drive.list()).single;
    await server.close();

    await expectLater(drive.list(), fails(GoogleFailure.unreachable));
    await expectLater(
      drive.read(file, maxBytes: 1 << 20),
      fails(GoogleFailure.unreachable),
    );
    await expectLater(
      drive.write(_own, bytes),
      fails(GoogleFailure.unreachable),
    );
  });

  test('nothing is ever removed, and no cookie is kept', () async {
    final cookies = <String?>[];
    server.intercept = (request) {
      cookies.add(request.headers.value(HttpHeaders.cookieHeader));
      return false;
    };
    server.put(_other, bytes);

    final file = (await drive.list()).single;
    await drive.read(file, maxBytes: 1 << 20);
    await drive.write(_own, bytes);
    final own = (await drive.list()).firstWhere((file) => file.name == _own);
    await drive.write(_own, [1, 2, 3], replacing: own);

    expect(server.methods, {'GET', 'POST', 'PATCH'});
    expect(server.files, hasLength(2));
    expect(cookies, everyElement(isNull));
  });

  test('the app\'s own client talks to Google\'s host for Drive only', () {
    expect(GoogleDrive.host, 'www.googleapis.com');
    expect(GoogleDrive.folderName, 'Dhara');
    expect(GoogleDrive.space, 'drive');
  });
}
