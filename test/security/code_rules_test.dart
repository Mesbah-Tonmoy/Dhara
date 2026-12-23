import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Rules of BRIEF section 7 that can be read off the source: each test
/// fails when code that breaks one is added, and names the file and line.
///
/// They look at the code as text, so they prove that something is absent,
/// not that what is there behaves. What the code does is checked by the
/// tests next to it (`safe_http_client_test.dart`, `secure_player_test.dart`
/// and the others listed in `docs/security-review.md`).
void main() {
  final lib = _dartFiles('lib');
  final runner = [
    for (final file in Directory('windows/runner').listSync(recursive: true))
      if (file is File && RegExp(r'\.(cpp|h|rc|manifest)$').hasMatch(file.path))
        _Source(_slashes(file.path), file.readAsLinesSync()),
  ];

  test('there is code to look at', () {
    expect(lib.length, greaterThan(100));
    expect(runner.length, greaterThan(5));
  });

  group('network', () {
    test('only SafeHttpClient opens a connection', () {
      expect(
        _hits(lib, RegExp(r'\bHttpClient\(')).map((hit) => hit.file).toSet(),
        {'lib/core/net/safe_http_client.dart'},
      );
      expect(
        _hits(
          lib,
          RegExp(
            r'\b(RawSocket|SecureSocket|RawSecureSocket|ServerSocket|'
            r'RawServerSocket|RawDatagramSocket|WebSocket|HttpServer)\b|'
            r'\bSocket\.(connect|startConnect)\b|'
            r'''['"](package:http/|package:dio/|dart:html|dart:js)''',
          ),
        ),
        isEmpty,
      );
    });

    test('no certificate check is switched off and no proxy is read', () {
      expect(
        _hits(
          lib,
          RegExp(
            r'badCertificateCallback|SecurityContext\(|'
            r'Platform\.environment|HttpOverrides',
          ),
        ),
        isEmpty,
      );
      // dart:io takes a proxy from the environment unless it is told not
      // to: the one client is told so, and nothing tells it otherwise.
      expect(
        [
          for (final hit in _hits(lib, RegExp(r'.*findProxy.*')))
            '${hit.file}: ${hit.match[0]!.trim()}',
        ],
        ['lib/core/net/safe_http_client.dart: ..findProxy = null'],
      );
    });

    test('no address of another scheme is written into the code', () {
      expect(
        _hits(
          lib,
          RegExp(
            r'''Uri\.file\(|Uri\.directory\(|['"](file|ftp|smb|data|'''
            r'''javascript|rtmp|rtsp|udp|edl|memory|av|lavf)://?''',
          ),
        ),
        isEmpty,
      );
    });

    test('the only hosts named in the code are TMDB, AniList and, where the '
        'app signs in to it, Google', () {
      final hosts = _hits(
        lib,
        RegExp(
          r'''['"/]((?:[a-z0-9-]+\.)+(?:org|co|com|net|io|app|dev|tv|me|'''
          r'''xyz|info|bd))['"/:]''',
        ),
      );
      expect(
        {for (final hit in hosts) hit.match.group(1)!},
        {
          'api.themoviedb.org',
          'image.tmdb.org',
          'graphql.anilist.co',
          's4.anilist.co',
          // Where the app signs in to Google, for the sync through Drive.
          'oauth2.googleapis.com',
          // In the name of the one scope that is asked for.
          'www.googleapis.com',
          // The page the user types the code on, in a browser of their own.
          // It is shown; the app never contacts it.
          'www.google.com',
        },
      );
      expect(
        {
          for (final hit in hosts)
            if (hit.match.group(1)!.contains('google')) hit.file,
        },
        {
          'lib/features/google/google_auth.dart',
          'lib/features/google/google_drive.dart',
        },
      );
    });

    test('the sign-in to Google asks for one scope, at Google alone, and '
        'shows a code: it opens no page and listens on no port', () {
      const authFile = 'lib/features/google/google_auth.dart';
      final auth = File(authFile).readAsStringSync();

      // One scope, the files the app itself made, named in one place.
      final scopes = _hits(lib, RegExp(r'''auth/[a-z.]+(?=['"])'''));
      expect(
        [for (final hit in scopes) '${hit.file}: ${hit.match[0]}'],
        ['$authFile: auth/drive.file'],
      );

      // Asked of Google's sign-in host over https, and of nobody a caller
      // names: only tests give it another place to ask.
      expect(auth, contains("static const host = 'oauth2.googleapis.com';"));
      expect(auth, contains('_endpoint = endpoint ?? Uri.https(host);'));
      expect(
        auth,
        contains('isAllowedHost: (name) => name == (endpoint?.host ?? host),'),
      );
      expect(_hits(lib, RegExp(r'\bendpoint:')), isEmpty);
      // It is made in one place besides, for the user's account, which
      // gives it the client and nothing else: no client of its own, no
      // other place to ask.
      const accountFile = 'lib/features/google/google_account.dart';
      expect(
        _hits(lib, RegExp(r'\bGoogleAuth\(')).map((hit) => hit.file).toSet(),
        {authFile, accountFile},
      );
      expect(
        [
          for (final hit in _hits(lib, RegExp(r'\bGoogleAuth\([^)]*\)')))
            if (hit.file == accountFile) hit.match[0],
        ],
        ['GoogleAuth(app: app)'],
      );

      // A form, which carries the code, the client's secret or the
      // sign-in itself, is sent from that one file, and so are those.
      expect(
        _hits(lib, RegExp(r'\.postForm\(')).map((hit) => hit.file).toSet(),
        {authFile},
      );
      expect(
        _hits(
          lib,
          RegExp(r'''['"](client_secret|refresh_token|device_code)['"]'''),
        ).map((hit) => hit.file).toSet(),
        {authFile},
      );

      // The page for the code is Google's, or it is the one written here.
      expect(auth, contains("Uri.parse('https://www.google.com/device');"));
      expect(auth, contains("url.scheme == 'https' &&"));
      expect(auth, contains('url.host == signInAddress.host &&'));

      // What opens a page, starts a browser or listens is forbidden for
      // all of the code (the tests above and below); and neither the
      // sign-in nor what talks to Drive touches a file or a setting.
      expect(
        _hits(
          [
            for (final file in lib)
              if (file.path.startsWith('lib/features/google/')) file,
          ],
          RegExp(
            r'dart:io|\bFile\(|\bDirectory\(|KeyValueStore|'
            r'SharedPreferences|shared_preferences|LibraryDb|Clipboard',
          ),
        ),
        isEmpty,
      );
    });

    test('on Drive the app lists, reads and writes sync files in one '
        'folder it makes for them, and removes nothing', () {
      const driveFile = 'lib/features/google/google_drive.dart';
      final source = [
        for (final file in lib)
          if (file.path == driveFile) file,
      ];
      final drive = File(driveFile).readAsStringSync();

      // Google's host for Drive, over https, and nobody a caller names.
      expect(drive, contains("static const host = 'www.googleapis.com';"));
      expect(drive, contains('_endpoint = endpoint ?? Uri.https(host);'));
      expect(
        drive,
        contains('isAllowedHost: (name) => name == (endpoint?.host ?? host),'),
      );
      // It is made in one place besides, for whoever signed in, and is
      // given how to ask as them and nothing else.
      const accountFile = 'lib/features/google/google_account.dart';
      expect(
        _hits(lib, RegExp(r'\bGoogleDrive\(')).map((hit) => hit.file).toSet(),
        {driveFile, accountFile},
      );
      expect(
        [
          for (final hit in _hits(lib, RegExp(r'\bGoogleDrive\([^)]*\)')))
            if (hit.file == accountFile) hit.match[0],
        ],
        ['GoogleDrive(access: access)'],
      );

      // Six requests: the listing of the app's folder, a file's bytes,
      // new bytes for a file, the look for the folder, the making of
      // it, and a new file in it.
      expect(
        [
          for (final hit in _hits(source, RegExp(r"path: '([^']*)'")))
            hit.match[1],
        ],
        [
          '/drive/v3/files',
          r'/drive/v3/files/${file.id}',
          r'/upload/drive/v3/files/${replacing.id}',
          '/drive/v3/files',
          '/drive/v3/files',
          '/upload/drive/v3/files',
        ],
      );
      expect(
        [
          for (final hit in _hits(source, RegExp(r'_http\.(\w+)\(')))
            hit.match[1],
        ],
        // The first drops the connections; it asks for nothing.
        ['close', 'get', 'get', 'patchBytes', 'get', 'postJson', 'postBytes'],
      );
      // Both questions are about what is not in the bin: the files of
      // one folder, and the folders of one name. The only thing made
      // that is no sync file is that folder, and a new file goes into
      // it and nowhere else.
      expect(drive, contains("static const folderName = 'Dhara';"));
      expect(drive, contains("static const space = 'drive';"));
      expect(
        [
          for (final hit in _hits(source, RegExp(r"'spaces': (\w+),")))
            hit.match[1],
        ],
        ['space', 'space'],
      );
      expect(
        drive,
        contains('''          'q': "'\$folder' in parents and trashed = false",'''),
      );
      expect(
        drive,
        contains(
          '''            "mimeType = '\$_folderType' and name = '\$folderName' "\n'''
          "            'and trashed = false',",
        ),
      );
      expect(
        drive,
        contains(
          '_http.postJson(url, const {\n'
          "        'name': folderName,\n"
          "        'mimeType': _folderType,\n"
          '      }, headers: headers),',
        ),
      );
      expect(drive, contains("'parents': [folder],"));

      // Only a sync file is listed, and only one is written; what Drive
      // calls a file goes into an address only if it is letters, digits,
      // "-" and "_".
      expect(
        drive,
        contains(
          'if (name is! String || syncDeviceOf(name) == null) return null;',
        ),
      );
      expect(drive, contains('if (syncDeviceOf(name) == null) {'));
      expect(drive, contains(r"RegExp(r'^[A-Za-z0-9_-]{1,128}$')"));
      expect(drive, contains('!_id.hasMatch(id)'));

      // Whoever syncs asks it for those three things, and switches Drive
      // on and off in one setting, which holds no secret.
      const controllerFile = 'lib/features/sync/sync_controller.dart';
      expect(
        {
          for (final hit in _hits(lib, RegExp(r'\bdrive\.(\w+)\(')))
            '${hit.file}: ${hit.match[1]}',
        },
        {
          '$controllerFile: list',
          '$controllerFile: read',
          '$controllerFile: write',
        },
      );
      expect(
        _hits(lib, RegExp(r'\bdriveKey\b')).map((hit) => hit.file).toSet(),
        {controllerFile},
      );

      // Nothing is removed there, and nothing is shared or moved.
      expect(
        _hits(
          source,
          RegExp(
            r'delete|DELETE|trash(?!ed = false)|permissions|addParents|'
            r'removeParents|'
            r'/copy|/export',
            caseSensitive: false,
          ),
        ),
        isEmpty,
      );
    });
  });

  group('untrusted input', () {
    test('nothing renders a page or runs a script', () {
      expect(
        _hits(
          lib,
          RegExp(
            r'webview|WebView|HtmlElementView|InAppBrowser|dart:ui_web|'
            r'dart:js_interop|package:flutter_html|package:url_launcher|'
            r'launchUrl|dart:mirrors|Isolate\.spawnUri',
          ),
        ),
        isEmpty,
      );
    });

    test('nothing starts a program or opens a file with one, but for the '
        'checked installer of an update, in one place', () {
      const launcherFile = 'lib/features/update/installer_launcher.dart';
      final starts = _hits(
        lib,
        RegExp(
          r'\bProcess\.(run|runSync|start|killPid)\b|ShellExecute|'
          r'CreateProcess|WinExec|OpenFile\.open|package:process',
        ),
      );
      expect(
        [for (final hit in starts) '${hit.file}: ${hit.match[0]}'],
        ['$launcherFile: Process.start'],
      );
      final launcher = File(launcherFile).readAsStringSync();
      // Run as it is, by its path: no shell, and no option given to it,
      // so the installer shows its own pages.
      expect(
        launcher,
        contains(
          'Process.start(path, const [], mode: ProcessStartMode.detached)',
        ),
      );
      expect(launcher, isNot(contains('runInShell')));
      // Only a file the fetcher checked can be handed to it...
      expect(
        launcher,
        contains('Future<bool> start(CheckedInstaller installer)'),
      );
      expect(launcher, contains('await _start(installer.file.path);'));
      // ...and only the controller hands one over, after its fetch.
      expect(
        _hits(lib, RegExp(r'\blauncher\.start\(')).map((hit) => hit.file),
        ['lib/features/update/update_controller.dart'],
      );
      // A production build's updater is the one launcher there is.
      expect(
        _hits(
          lib,
          RegExp(r'\bInstallerLauncher\('),
        ).map((hit) => hit.file).toSet(),
        {launcherFile, 'lib/main.dart'},
      );
      // And installing is asked for in one place: the button of the
      // dialog. Nothing does it by itself.
      expect(_hits(lib, RegExp(r'\.install\(\)')).map((hit) => hit.file), [
        'lib/features/update/ui/update_dialog.dart',
      ]);
      expect(
        _hits(lib, RegExp(r'\bfetchInstaller\(\)')).map((hit) => hit.file),
        everyElement('lib/features/update/update_controller.dart'),
      );
    });

    test(
      'server pages are parsed by package:html only where they are read',
      () {
        expect(
          _hits(
            lib,
            RegExp(r'''['"]package:html/'''),
          ).map((h) => h.file).toSet(),
          {
            'lib/features/sources/adapters/directory_listing_adapter.dart',
            'lib/features/sources/adapters/flixhub_adapter.dart',
            'lib/features/sources/adapters/h5ai_adapter.dart',
            'lib/features/sources/adapters/khulnaplex_adapter.dart',
            'lib/features/sources/adapters/listing_parser.dart',
            'lib/features/sources/adapters/page_parser.dart',
            'lib/features/sources/portal_links.dart',
          },
        );
        // And parsed in one place, which gives the parser so long and no
        // longer: a page can be made that keeps it busy for minutes.
        expect(
          _hits(
            lib,
            RegExp(r'''['"]package:html/parser\.dart|\bhtml\.parse'''),
          ).map((h) => h.file).toSet(),
          {'lib/features/sources/adapters/page_parser.dart'},
        );
        final parser = File(
          'lib/features/sources/adapters/page_parser.dart',
        ).readAsStringSync();
        expect(parser, contains('await answers.first.timeout(limit)'));
        expect(parser, contains('parser?.kill(priority: Isolate.immediate);'));
      },
    );
  });

  group('database', () {
    // What may be spliced into the text of a statement: parts written in
    // the code itself. Everything that comes from a server, a file name or
    // the user goes in as a `?` parameter.
    final allowed = [
      RegExp(r'^_placeholders\(\w+(\.\w+)?( \+ 1)?\)$'),
      RegExp(r"^List\.filled\(\w+\.length, '\?'\)\.join\(', '\)$"),
      RegExp(
        r'^(_columns|_shown|HomeStore\.cardColumns|HomeStore\.shownOnly|'
        r'onSources|rated|from|order|pageCacheKb)$',
      ),
      RegExp(r"^where\.join\(' AND '\)$"),
      // The whole address of a video, put together from its row and its
      // folder's (lib/core/db/library_db.dart).
      RegExp(r"^(fileUrlAloneSql|fileUrlSql\('\w+', '\w+'\))$"),
      RegExp(
        r'^(only == null|withOverview|whateverItsState|countOnly|'
        r'minHeight == null) \? ',
      ),
    ];
    final statement = RegExp(
      r'''['"].*\b(SELECT|INSERT|UPDATE|DELETE|WHERE|FROM|ORDER BY|'''
      r'''GROUP BY|VALUES|MATCH|LIMIT|AND|OR|IN|JOIN|SET|PRAGMA|CREATE|'''
      r'''DROP|ALTER)\b''',
    );
    final spliced = RegExp(r'\$\{([^}]*)\}|\$([A-Za-z_][\w.]*)');

    test('no statement is put together from anything but code', () {
      final stores = lib.where(
        (file) => file.lines.any(
          (line) => RegExp(r'\b(select|execute|prepare)\(').hasMatch(line),
        ),
      );
      expect(stores.length, greaterThan(8));
      final strangers = <String>[];
      for (final file in stores) {
        for (final (index, line) in file.lines.indexed) {
          if (!statement.hasMatch(line)) continue;
          // What stands inside `${...}` is judged as a whole.
          final outside = line.replaceAll(RegExp(r'\$\{[^}]*\}'), '');
          final parts = [
            for (final match in RegExp(r'\$\{([^}]*)\}').allMatches(line))
              match[1]!,
            for (final match in spliced.allMatches(outside))
              if (match[2] != null) match[2]!,
          ];
          for (final part in parts) {
            if (!allowed.any((pattern) => pattern.hasMatch(part))) {
              strangers.add('${file.path}:${index + 1}: $part');
            }
          }
        }
      }
      expect(
        strangers,
        isEmpty,
        reason:
            'Give the value to the statement as a parameter (?). If it is '
            'text written in the code, add it to the list above.',
      );
    });
  });

  group('player', () {
    test('a player is only made where it is hardened', () {
      expect(_hits(lib, RegExp(r'\bPlayer\(')).map((hit) => hit.file).toSet(), {
        'lib/features/player/secure_player.dart',
      });
    });

    test('a file of this PC reaches the player as a saved video only after '
        'its check, and the protocol whitelist is set in one place', () {
      const checkFile = 'lib/features/downloads/saved_video.dart';
      // Only the check makes a saved video...
      expect(
        _hits(lib, RegExp(r'\bSavedVideo\._\(')).map((hit) => hit.file).toSet(),
        {checkFile},
      );
      expect(_hits(lib, RegExp(r'SavedVideo\.forTest\(')), hasLength(1));
      // ...and it looks at where the file lies, at what it is, at its
      // name and at how it starts.
      final check = File(checkFile).readAsStringSync();
      for (final step in const [
        'if (!liesInside(folder, path)) {',
        'if (mediaKindOf(name) != MediaKind.video) {',
        'await FileSystemEntity.type(path, followLinks: false)',
        'if (!liesInside(realFolder, realPath)) {',
        'final container = videoContainerOf(head);',
        'return SavedVideo._(path, container);',
      ]) {
        expect(check, contains(step));
      }
      // The reader the player is told to use for it is named in one
      // place, and is a reader of video files. (The other file names the
      // readers of subtitle files, for a subtitle file of this PC.)
      expect(
        _hits(
          lib,
          RegExp(r"'demuxer(-lavf-format)?'"),
        ).map((hit) => hit.file).toSet(),
        {
          'lib/features/downloads/video_signature.dart',
          'lib/features/player/subtitle_file.dart',
        },
      );
      // And it is set by the one thing that lets a change of it end
      // before the next begins, not by the screen itself.
      expect(
        File('lib/features/player/player_screen.dart').readAsStringSync(),
        isNot(contains('setProperty(')),
      );
      // The whitelist is not touched for it: it is set where it always
      // was, from the one list (which `secure_player_test.dart` knows
      // by heart).
      expect(
        _hits(lib, RegExp('protocol_whitelist')).map((hit) => hit.file).toSet(),
        {'lib/features/player/secure_player.dart'},
      );
      expect(
        _hits(
          lib,
          RegExp(r'\ballowedPlayerProtocols\b'),
        ).map((hit) => hit.file).toSet(),
        {'lib/features/player/secure_player.dart'},
      );
    });

    test('the player is given a video in two places only: an address a '
        'server was asked for, and the path of a saved video that was '
        'checked', () {
      const screenFile = 'lib/features/player/player_screen.dart';
      final opened = _hits(lib, RegExp(r'\bMedia\((.*)$'));
      expect(opened.map((hit) => hit.file).toSet(), {screenFile});
      expect(
        [for (final hit in opened) hit.match.group(1)],
        unorderedEquals(['', 'saved.video.path);']),
        reason:
            'One Media( is followed by the address of the chosen copy on '
            'the next line; the other takes the path of a SavedVideo.',
      );
      final screen = File(screenFile).readAsStringSync();
      // (Told by a pattern: a checkout may end its lines either way.)
      expect(
        screen,
        contains(RegExp(r'final media = Media\(\s+choice\.address\.')),
      );
      // The saved copy comes from the one look-up, which runs the check,
      // and is opened only once the player was set to its reader.
      expect(
        _hits(
          lib,
          RegExp(r'\bcheckSavedVideo\('),
        ).map((hit) => hit.file).toSet(),
        {
          'lib/features/downloads/saved_video.dart',
          'lib/features/downloads/saved_copy.dart',
        },
      );
      expect(
        _hits(lib, RegExp(r'\bSavedCopy\(')).map((hit) => hit.file).toSet(),
        {'lib/features/downloads/saved_copy.dart'},
      );
      expect(
        screen,
        contains(
          RegExp(
            r'if \(saved != null &&\s+await _reader\.readVideosAs\('
            r'saved\.video\.container\.mpvOptions\)\) \{',
          ),
        ),
      );
      // A video on a server is opened the same way. What it is comes from
      // its first bytes, which the app read itself; a copy without that
      // cannot be chosen; and the player is told before it is given the
      // address. It is never left to find out by itself what it is given:
      // a list a server sends in a video's place would be followed.
      final probe = File(
        'lib/features/playback/copy_probe.dart',
      ).readAsStringSync();
      expect(
        probe,
        allOf(
          contains('head: videoSignatureBytes,'),
          contains('final container = videoContainerOf(answer.bodyBytes);'),
          contains(RegExp(r'address != null &&\s+container != null;')),
        ),
      );
      expect(
        File('lib/features/playback/smart_start.dart').readAsStringSync(),
        allOf(
          contains('final VideoContainer container;'),
          contains('container: answer.container!,'),
        ),
      );
      expect(
        _hits(lib, RegExp(r'\bCopyChoice\(')).map((hit) => hit.file).toSet(),
        {'lib/features/playback/smart_start.dart'},
      );
      expect(
        screen.indexOf(
          'final told = await _reader.readVideosAs('
          'choice.container.mpvOptions);',
        ),
        inInclusiveRange(0, screen.indexOf('final media = Media(')),
      );
      expect(screen, contains(RegExp(r'if \(!told\) \{\s+setState\(')));
      expect(
        _hits(
          lib,
          RegExp(r'\banyContainerMpvOptions\b'),
        ).map((hit) => hit.file).toSet(),
        {
          'lib/features/downloads/video_signature.dart',
          'lib/features/player/player_reader.dart',
        },
      );
      // No path is ever made an address.
      expect(
        _hits(lib, RegExp('Uri\\.file\\(|toFilePath\\(|[\'"]file:')),
        isEmpty,
      );
    });

    test('a subtitle file of this PC reaches the player only after a '
        'check', () {
      // One saved with a video: its own check, then by its path.
      const checkFile = 'lib/features/downloads/saved_video.dart';
      expect(
        _hits(
          lib,
          RegExp(r'\bSavedSubtitle\._\('),
        ).map((hit) => hit.file).toSet(),
        {checkFile},
      );
      final check = File(checkFile).readAsStringSync();
      for (final step in const [
        'if (mediaKindOf(name) != MediaKind.subtitle) {',
        'if (size == 0 || size > maxSubtitleFileBytes) {',
        // What it holds: a list under a subtitle's name is no subtitle.
        'subtitleKindOf(await fileHead(File(path), subtitleHeadBytes));',
        'return SavedSubtitle._(path, name, kind);',
      ]) {
        expect(check, contains(step));
      }
      // The player is given one in one place, which first tells it to
      // read the file as the kind the check found.
      const readerFile = 'lib/features/player/player_reader.dart';
      expect(_hits(lib, RegExp("'sub-add'")).map((hit) => hit.file), [
        readerFile,
      ]);
      expect(_hits(lib, RegExp(r'SubtitleTrack\.uri\(')), isEmpty);
      final reader = File(readerFile).readAsStringSync();
      expect(
        reader.indexOf('if (!await _set(native, kind.mpvOptions)) '
            'return false;'),
        inInclusiveRange(0, reader.indexOf("'sub-add'")),
      );
      expect(
        File('lib/features/player/subtitle_file.dart').readAsStringSync(),
        allOf(
          contains("'sub-demuxer': 'lavf',"),
          contains("'demuxer-lavf-format': lavfFormat,"),
          contains('if (kind == null) {'),
        ),
      );
      // Who gives it one: the screen, a saved file its check passed; the
      // controls, a file the user picked and `checkSubtitleFile` passed.
      final given = RegExp(r'\.addSubtitleFile\(\s*([\w.]+),\s*([\w.]+),');
      expect(
        {
          for (final source in lib)
            for (final match in given.allMatches(
              File(source.path).readAsStringSync(),
            ))
              '${source.path}: ${match[1]}, ${match[2]}',
        },
        {
          'lib/features/player/player_screen.dart: '
              'subtitle.path, subtitle.kind',
          'lib/features/player/widgets/player_controls.dart: '
              'file.path, file.kind',
        },
      );
      // A subtitle file a download fetched is kept only if it starts as
      // one does.
      expect(
        File('lib/features/downloads/download_fetch.dart').readAsStringSync(),
        contains(
          'subtitleKindOf(await fileHead(part, subtitleHeadBytes)) != null',
        ),
      );
    });

    test('libmpv is loaded from the folder of the program, by its path', () {
      // Without a path media_kit takes one from an environment variable.
      final calls = _hits(lib, RegExp(r'MediaKit\.ensureInitialized\((.*)$'));
      expect(calls.map((hit) => hit.file), ['lib/main.dart']);
      expect(calls.single.match.group(1), startsWith('libmpv: '));
      expect(_hits(lib, RegExp('LIBMPV_LIBRARY_PATH')), isEmpty);
      final main = File('lib/main.dart').readAsStringSync();
      expect(main, contains('File(Platform.resolvedExecutable).parent.path'));
    });

    test('no mpv command that runs or loads something is used', () {
      expect(
        _hits(
          lib,
          RegExp(
            r'''['"](run|subprocess|load-script|loadlist|script-message|'''
            r'''script-message-to|script-binding|load-config-file|'''
            r'''screenshot-to-file|dump-cache|write-watch-later-config|'''
            r'''ab-loop-dump-cache)['"]''',
          ),
        ),
        isEmpty,
      );
    });
  });

  group('files', () {
    test('only these files reach the file system', () {
      expect(
        _hits(lib, RegExp(r'''['"]dart:io['"]''')).map((h) => h.file).toSet(),
        {
          // Reads the first bytes of a file, for who wants to know what
          // kind of file it is.
          'lib/core/file_head.dart',
          // For zlib alone, to pack the answers of the metadata providers.
          'lib/core/db/library_db.dart',
          'lib/core/db/library_isolate.dart',
          'lib/core/images/image_store.dart',
          'lib/core/images/remote_image.dart',
          'lib/core/net/safe_http_client.dart',
          // Saves a download in the downloads folder, under a name the
          // app made, and removes the files of one that is taken out.
          'lib/features/downloads/download_fetch.dart',
          // Reads the first bytes of a saved video, to see that it is
          // one, before the player is given its path.
          'lib/features/downloads/saved_video.dart',
          'lib/features/metadata/anilist_client.dart',
          'lib/features/metadata/tmdb_client.dart',
          'lib/features/player/subtitle_file.dart',
          // Reads a snapshot file, as data, and writes the library to one
          // where the user says.
          'lib/features/snapshot/first_start_controller.dart',
          'lib/features/snapshot/snapshot_fetcher.dart',
          'lib/features/snapshot/snapshot_reader.dart',
          'lib/features/snapshot/snapshot_writer.dart',
          'lib/features/sources/source_store.dart',
          'lib/features/sources/source_test_controller.dart',
          'lib/features/sources/ui/server_discovery_screen.dart',
          'lib/features/sources/ui/source_list_files.dart',
          // Reads the files copies of the app wrote into the sync folder
          // the user named, and writes this copy's own there.
          'lib/features/sync/sync_controller.dart',
          // For gzip alone: a sync file is packed.
          'lib/features/sync/sync_file.dart',
          // Saves the installer of a newer version in the app's own
          // folder, under a name made from the version's numbers, and
          // reads it back to check it.
          'lib/features/update/installer_fetcher.dart',
          // Starts that installer once it was checked.
          'lib/features/update/installer_launcher.dart',
          'lib/main.dart',
        },
        reason:
            'A new file that imports dart:io can read and write files: look '
            'at what it does with names that come from a server, then add '
            'it here.',
      );
    });

    test('a download is saved and removed only at a path made of names the '
        'app gave, inside the downloads folder', () {
      const fetchFile = 'lib/features/downloads/download_fetch.dart';
      final downloads = lib
          .where((file) => file.path.startsWith('lib/features/downloads/'))
          .toList();
      // Of the downloads code, the fetch and the check of a saved video
      // touch the disk, and nothing else does.
      expect(
        _hits(
          downloads,
          RegExp(r'\b(File|Directory|Link|RandomAccessFile)\('),
        ).map((hit) => hit.file).toSet(),
        {fetchFile, 'lib/features/downloads/saved_video.dart'},
      );
      // In the fetch every file is one of three: the path of a download,
      // that with ".part" behind it, or the first of the paths to remove.
      expect(
        _hits(
          [lib.singleWhere((file) => file.path == fetchFile)],
          RegExp(r'\b(?:File|Directory|Link)\((.*?)\)'),
        ).map((hit) => hit.match[1]).toSet(),
        {'path', r"'$path$partSuffix'", 'paths.first'},
      );
      // And a path comes from the download alone, which makes it anew
      // each time through the one function that checks it.
      expect(
        _hits(
          downloads,
          RegExp(r'\b(?:path|video) = (\S+)'),
        ).where((hit) => hit.file == fetchFile).map((hit) => hit.match[1]),
        allOf(
          hasLength(4),
          everyElement(
            anyOf(
              startsWith('download.path('),
              startsWith('download.subtitlePath('),
            ),
          ),
        ),
      );
      final store = File(
        'lib/features/downloads/download_store.dart',
      ).readAsStringSync();
      expect('downloadPath('.allMatches(store), hasLength(2));
      expect(
        _hits(downloads, RegExp(r'\bdownloadPath\(')).map((hit) => hit.file),
        unorderedEquals([
          'lib/features/downloads/download_names.dart',
          'lib/features/downloads/download_store.dart',
          'lib/features/downloads/download_store.dart',
        ]),
      );
      // The fetch goes through the client every request goes through,
      // told which hosts it may talk to.
      final fetch = File(fetchFile).readAsStringSync();
      expect(
        fetch,
        contains('SafeHttpClient(isAllowedHost: request.hosts.contains)'),
      );
      expect('SafeHttpClient('.allMatches(fetch), hasLength(1));
    });

    test('a download is asked for in one place only: the button the user '
        'clicks', () {
      const button = 'lib/features/downloads/ui/download_button.dart';
      // A request is made in the button alone (the store only says what
      // one is), and handed to the queue there, in the handler of a
      // click.
      expect(
        _hits(
          lib,
          RegExp(r'\bDownloadRequest\((?!\{)'),
        ).map((hit) => hit.file),
        [button],
      );
      expect(
        _hits(
          lib,
          RegExp(r'\bdownloads\??\.add\('),
        ).map((hit) => hit.file),
        [button],
      );
      final source = File(button).readAsStringSync();
      expect(
        source,
        contains('? () => unawaited(_add(context, downloads))'),
      );
      expect('_add('.allMatches(source), hasLength(2));
    });

    test('syncing writes one file, of this copy\'s own name, into the '
        'folder the user named, and reads only files of such a name', () {
      const controllerFile = 'lib/features/sync/sync_controller.dart';
      // Files are touched in one place of the sync code.
      expect(
        {
          for (final hit in _hits([
            for (final file in lib)
              if (file.path.startsWith('lib/features/sync/')) file,
          ], RegExp(r'\b(File|Directory)\(')))
            hit.file,
        },
        {controllerFile},
      );
      final controller = File(controllerFile).readAsStringSync();
      // What is written: this copy's file, under a part name first.
      expect(
        RegExp(r'\bFile\(').allMatches(controller),
        hasLength(1),
        reason: 'the one file that is written',
      );
      expect(controller, contains(r"File('$path$separator$ownName.tmp')"));
      expect(controller, contains(r"part.rename('$path$separator$ownName')"));
      expect(controller, contains('final ownName = syncFileName(device);'));
      // What is read: regular files a copy could have written, and no
      // link is followed out of the folder.
      expect(controller, contains('directory.list(followLinks: false)'));
      expect(controller, contains('if (entry is! File) continue;'));
      expect(controller, contains('if (copy == null) continue;'));
      // Only plain files, and of each no more than a sync file may be.
      expect(
        controller,
        contains(
          'if ((await entry.stat()).type != FileSystemEntityType.file) '
          'continue;',
        ),
      );
      expect(controller, contains('await _upTo(entry, maxSyncFileBytes);'));
      expect(controller, contains('file.openRead(0, max + 1)'));
      // Nothing is removed there but a link that lies where the part is
      // about to be written, and nothing is made but that file.
      expect(
        [
          for (final hit in _hits([
            for (final file in lib)
              if (file.path.startsWith('lib/features/sync/')) file,
          ], RegExp(r'.*\.(delete|deleteSync|create|createSync)\(.*')))
            '${hit.file}: ${hit.match[0]!.trim()}',
        ],
        ['$controllerFile: await Link(part.path).delete();'],
      );
      expect(
        controller,
        contains(
          'if (await FileSystemEntity.isLink(part.path)) {\n'
          '              await Link(part.path).delete();',
        ),
      );
      // One thing syncs, and it is the app's.
      expect(
        _hits(
          lib,
          RegExp(r'\bSyncController\('),
        ).map((hit) => hit.file).toSet(),
        {controllerFile, 'lib/main.dart'},
      );
    });

    test('native code is called for the TMDB key and for checking an '
        'update, nowhere else', () {
      expect(
        _hits(
          lib,
          RegExp(r'''['"](dart:ffi|package:ffi/|package:win32/)'''),
        ).map((hit) => hit.file).toSet(),
        {
          'lib/core/secrets/windows_credential_store.dart',
          // SHA-256 and the signature check, done by Windows (bcrypt.dll).
          'lib/features/update/update_signature.dart',
        },
      );
      // The one library opened by name is part of Windows.
      expect(
        _hits(
          lib,
          RegExp(r'DynamicLibrary\.\w+\(([^)]*)\)'),
        ).map((hit) => '${hit.file}: ${hit.match[1]}').toSet(),
        {"lib/features/update/update_signature.dart: 'bcrypt.dll'"},
      );
    });
  });

  group('secrets', () {
    test('what a build is given is read in two places, the key in one', () {
      final given = {
        for (final hit in _hits(
          lib,
          RegExp(r'''fromEnvironment\(\s*['"]?(\w*)'''),
        ))
          hit.file,
      };
      expect(given, {'lib/main.dart', 'lib/theme/logo_style.dart'});
      expect(
        _hits(lib, RegExp('DHARA_TMDB_KEY')).map((hit) => hit.file).toSet(),
        {'lib/main.dart'},
      );
      // Only a production build uses it, and only as its key.
      final main = File('lib/main.dart').readAsStringSync();
      expect(
        RegExp(r'\b_builtInTmdbKey\b').allMatches(main),
        hasLength(3),
        reason: 'its definition, the check of its shape, and the store',
      );
      expect(main, contains('!_devTools && tmdbKeyKindOf(_builtInTmdbKey)'));
    });

    test('only a production build asks for updates, at the one address and '
        'with the one key it was given', () {
      for (final given in const ['DHARA_UPDATE_URL', 'DHARA_UPDATE_KEY']) {
        expect(_hits(lib, RegExp(given)).map((hit) => hit.file).toSet(), {
          'lib/main.dart',
        });
      }
      final main = File('lib/main.dart').readAsStringSync();
      for (final value in const ['_updateUrl', '_updateKey']) {
        expect(
          RegExp('\\b$value\\b').allMatches(main),
          hasLength(2),
          reason: 'its definition, and the one place that reads it',
        );
      }
      // A development build has nothing that asks.
      expect(
        main,
        contains('final updates = _devTools ? null : _updateController('),
      );
      // What asks is made in one place, and what it asks is that address.
      expect(
        _hits(lib, RegExp(r'\bUpdateChecker\(')).map((hit) => hit.file).toSet(),
        {'lib/main.dart', 'lib/features/update/update_checker.dart'},
      );
      expect(main, contains('UpdateChecker(url, signed: key.signed)'));
      // An installer comes from the host that is asked, and only a
      // checked one leaves the place that fetches it.
      expect(main, contains('host: url.host,'));
      expect(
        _hits(lib, RegExp(r'\bCheckedInstaller\._\(')).map((h) => h.file),
        everyElement('lib/features/update/installer_fetcher.dart'),
      );
      expect(_hits(lib, RegExp(r'CheckedInstaller\.forTest\(')), hasLength(1));
      expect(
        _hits(
          lib,
          RegExp(r'\bUpdateController\('),
        ).map((hit) => hit.file).toSet(),
        {'lib/features/update/update_controller.dart', 'lib/main.dart'},
      );
      // The app holds the public half only: nothing in it can sign.
      expect(
        _hits(
          lib,
          RegExp(
            r'BCryptSignHash|BCryptGenerateKeyPair|BCryptExportKey|'
            r'ECCPRIVATEBLOB|PRIVATE KEY',
          ),
        ),
        isEmpty,
      );
    });

    test('the sign-in to Google is kept in the secure storage, under one '
        'name, and nowhere else', () {
      const signInFile = 'lib/features/google/google_sign_in.dart';
      final signIn = File(signInFile).readAsStringSync();

      // One name, used by the one thing that keeps the sign-in.
      expect(signIn, contains("static const tokenName = 'google';"));
      expect(
        _hits(lib, RegExp(r'\btokenName\b')).map((hit) => hit.file).toSet(),
        {signInFile},
      );
      // Kept, read and removed through the secure storage only.
      expect(signIn, contains('final SecretStore _secrets;'));
      expect(
        [
          for (final hit in _hits(lib, RegExp(r'_secrets\.\w+\([^)]*\)')))
            if (hit.file == signInFile) hit.match[0],
        ],
        [
          '_secrets.read(tokenName)',
          '_secrets.write(tokenName, refresh)',
          '_secrets.delete(tokenName)',
        ],
      );
      // The client the app signs in as (the user's own, typed in
      // Settings) is kept there too, under two names of its own, by the
      // one thing that asks for it.
      const accountFile = 'lib/features/google/google_account.dart';
      final account = File(accountFile).readAsStringSync();
      expect(account, contains("static const appIdName = 'google-client-id';"));
      expect(
        account,
        contains("static const appSecretName = 'google-client-secret';"),
      );
      expect(
        {
          for (final hit in _hits(lib, RegExp(r'\bapp(Id|Secret)Name\b')))
            hit.file,
        },
        {accountFile},
      );
      expect(account, contains('final SecretStore _secrets;'));
      expect(
        [
          for (final hit in _hits(lib, RegExp(r'_secrets\.\w+\([^)]*\)')))
            if (hit.file == accountFile) hit.match[0],
        ],
        [
          '_secrets.read(appIdName)',
          '_secrets.read(appSecretName)',
          '_secrets.write(appIdName, id)',
          '_secrets.write(appSecretName, secret)',
          '_secrets.delete(appIdName)',
          '_secrets.delete(appSecretName)',
        ],
      );
      // It is made in one place. A development build signs in as the
      // client typed in Settings; a production build only as the client
      // it was made with, which is read in one place and handed to
      // nothing else, and one made without a client has no sign-in at
      // all. Both keep what they keep in the secure storage.
      expect(
        {
          for (final hit in _hits(lib, RegExp(r'\bGoogleAccountController\(')))
            hit.file,
        },
        {accountFile, 'lib/main.dart'},
      );
      final main = File('lib/main.dart').readAsStringSync();
      expect(
        main,
        contains(
          'final builtInGoogle = _devTools\n'
          '      ? null\n'
          '      : GoogleAccountController.appOf('
          '_builtInGoogleId, _builtInGoogleSecret);\n'
          '  final google = _devTools || builtInGoogle != null\n'
          '      ? GoogleAccountController(\n'
          '          secrets: _secretStore(),\n'
          '          sync: sync,\n'
          '          builtIn: builtInGoogle,\n'
          '        )\n'
          '      : null;',
        ),
      );
      expect(
        _hits(
          lib,
          RegExp('DHARA_GOOGLE_CLIENT'),
        ).map((hit) => hit.file).toSet(),
        {'lib/main.dart'},
      );
      for (final name in const ['_builtInGoogleId', '_builtInGoogleSecret']) {
        expect(
          RegExp('\\b$name\\b').allMatches(main),
          hasLength(2),
          reason: 'its definition, and the client made of it',
        );
      }
      // The client a build was given is never written to the storage:
      // the six calls above are the only ones, and a build that has one
      // reads none of them and refuses the other four.
      expect(account, contains('var app = _builtIn;\n      if (app == null) {'));
      expect(
        'if (_signedIn || appIsBuiltIn) return GoogleAppProblem.storage;'
            .allMatches(account),
        hasLength(2),
      );
      // What is copied for the user to paste into their browser is the
      // address of Google's page and the code, and nothing else.
      const dialogFile = 'lib/features/sync/ui/drive_sign_in.dart';
      expect(
        [
          for (final hit in _hits(lib, RegExp(r'\b_copy\(([^,]*),')))
            if (hit.file == dialogFile) hit.match[1],
        ],
        ['String text', r"'${code.address}'", 'code.userCode'],
      );

      // What a request carries stays in memory, and what an error says
      // is its kind alone.
      expect(
        File('lib/features/google/google_auth.dart').readAsStringSync(),
        contains(r"String toString() => 'GoogleException(${failure.name})';"),
      );
      expect(
        _hits([
          for (final file in lib)
            if (file.path.startsWith('lib/features/google/google_')) file,
        ], RegExp(r'\bprint\(|debugPrint|\blog\(|stderr|stdout')),
        isEmpty,
      );
    });

    test('no key or token is written into a file of the repository', () {
      final texts = [
        for (final folder in const ['lib', 'tool', 'installer', 'docs'])
          for (final file in Directory(folder).listSync(recursive: true))
            if (file is File) file,
        for (final name in const [
          'README.md',
          'README.bn.md',
          'BRIEF.md',
          'CLAUDE.md',
          'pubspec.yaml',
        ])
          File(name),
      ];
      final token = RegExp(
        r'eyJ[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{16,}',
      );
      final keyGiven = RegExp(
        r'''(api_key|DHARA_TMDB_KEY)\s*[=:]\s*['"]?[0-9a-fA-F]{32}\b''',
      );
      // A Google client: its secret as Google makes them, or an id of
      // the length Google gives.
      final googleClient = RegExp(
        r'GOCSPX-[A-Za-z0-9_-]{20,}|'
        r'\b[0-9]{9,}-[0-9a-z]{24,}\.apps\.googleusercontent\.com',
      );
      expect(texts.length, greaterThan(100));
      for (final file in texts) {
        final String text;
        try {
          text = file.readAsStringSync();
        } on FileSystemException {
          continue; // not text
        }
        expect(token.hasMatch(text), isFalse, reason: file.path);
        expect(keyGiven.hasMatch(text), isFalse, reason: file.path);
        expect(googleClient.hasMatch(text), isFalse, reason: file.path);
      }
    });

    test('what a build leaves of its key is never committed', () {
      final ignored = File('.gitignore').readAsLinesSync();
      // The folders a build writes the values it was given into, and the
      // one the installer is staged in.
      for (final folder in const [
        'build/',
        '.dart_tool/',
        'windows/flutter/ephemeral/',
        'dist/',
      ]) {
        expect(ignored, contains(folder));
      }
      // And the script takes them away again after a build with a key.
      final script = File('tool/package.ps1').readAsStringSync();
      for (final left in const [
        r'build\windows',
        r'.dart_tool\flutter_build',
        r'windows\flutter\ephemeral\generated_config.cmake',
      ]) {
        expect(script, contains(left));
      }
      expect(script, contains('must lie outside this repository'));
      // It says what kind of key it has, never the key.
      expect(script, isNot(contains(r'Write-Host $tmdbKey')));
      expect(RegExp(r'Write-Host[^\n]*\$tmdbKey\b').hasMatch(script), isFalse);
      // The same for the Google client a build is given.
      expect(
        script,
        contains(
          'the file with the Google client must lie outside this repository.',
        ),
      );
      expect(
        RegExp(r'Write-Host[^\n]*\$googleClient\b').hasMatch(script),
        isFalse,
      );
      expect(
        script,
        contains(r'if ($tmdbKey -or $googleClient) { $script:keyWasBuilt = $true }'),
      );
    });
  });

  group('privacy', () {
    test('nothing is logged, printed or reported', () {
      expect(
        _hits(
          lib,
          RegExp(
            r'\bprint\(|\bdebugPrint\(|debugPrintStack|dart:developer|'
            r'\bstdout\b|\bstderr\b|'
            r'package:[a-z_]*(logging|logger|sentry|firebase|crashlytics|'
            r'analytics|telemetry)',
          ),
        ),
        isEmpty,
      );
    });
  });

  group('the data folder', () {
    test('keeps its name: it is the company and product name of the '
        'program', () {
      // path_provider reads the two from the program's version resource,
      // so "%APPDATA%\com.dhara\dhara" follows them. A new name would
      // leave the library, the settings and the sources of an installed
      // app behind.
      final resource = runner
          .singleWhere((file) => file.path.endsWith('Runner.rc'))
          .lines
          .join('\n');
      expect(resource, contains('VALUE "CompanyName", "com.dhara"'));
      expect(resource, contains('VALUE "ProductName", "dhara"'));
    });
  });

  group('least privilege (Windows runner)', () {
    test('the app runs as the user who started it', () {
      final manifest = runner.singleWhere(
        (file) => file.path.endsWith('runner.exe.manifest'),
      );
      // The manifest asks for nothing, so the linker writes its default
      // into the program: asInvoker, no uiAccess.
      expect(
        manifest.lines.join('\n'),
        isNot(
          anyOf(
            contains('requireAdministrator'),
            contains('highestAvailable'),
            contains('uiAccess="true"'),
          ),
        ),
      );

      // Where a build exists, read what the program really carries.
      for (final build in const ['Release', 'Profile', 'Debug']) {
        final exe = File('build/windows/x64/runner/$build/dhara.exe');
        if (!exe.existsSync()) continue;
        final levels = RegExp(r'requestedExecutionLevel\s+level="([^"]*)"')
            .allMatches(String.fromCharCodes(exe.readAsBytesSync()))
            .map((match) => match[1])
            .toSet();
        expect(levels, {'asInvoker'}, reason: '$build build');
      }
    });

    test('the runner writes no registry key, starts nothing and installs no '
        'service', () {
      expect(
        _hits(
          runner,
          RegExp(
            r'RegSetValue|RegCreateKey|RegSetKeyValue|CreateService|'
            r'OpenSCManager|ShellExecute|WinExec|CreateProcess|'
            r'URLDownloadToFile|WinHttp|InternetOpen|schtasks|'
            r'CurrentVersion\\\\Run',
          ),
        ),
        isEmpty,
      );
    });
  });

  group('least privilege (installer)', () {
    final script = [
      for (final line in File('installer/dhara.iss').readAsLinesSync())
        if (!line.trimLeft().startsWith(';')) line,
    ].join('\n');

    test('installs for the user who runs it, and cannot ask for more', () {
      expect(script, contains('PrivilegesRequired=lowest'));
      expect(script, isNot(contains('PrivilegesRequiredOverridesAllowed')));
      expect(script, contains(r'DefaultDirName={autopf}\'));
      // Places only an administrator can write to.
      expect(
        RegExp(
          r'\{(commonpf|commonpf32|commonpf64|commoncf|win|sys|sysnative|'
          r'commonappdata|commonprograms|commonstartmenu|commondesktop|'
          r'commonstartup)\}',
          caseSensitive: false,
        ).allMatches(script),
        isEmpty,
      );
    });

    test('adds no service, start-up entry, task, registry key or download', () {
      expect(
        RegExp(
          r'^\[(Registry|INI|Code|UninstallRun)\]|'
          r'\{(userstartup|commonstartup|autostartup)\}|'
          r'CurrentVersion\\Run|schtasks|sc\.exe|\bsc create\b|'
          r'https?://|DownloadTemporaryFile|runascurrentuser|runasoriginaluser',
          caseSensitive: false,
          multiLine: true,
        ).allMatches(script).map((match) => match[0]),
        isEmpty,
      );
    });

    test('runs nothing but the app itself, and only when asked', () {
      final run = script.split('[Run]').last;
      final entries = [
        for (final line in run.split('\n'))
          if (line.startsWith('Filename:')) line,
      ];
      expect(entries, hasLength(1));
      expect(entries.single, contains(r'Filename: "{app}\dhara.exe"'));
      expect(entries.single, contains('postinstall'));
      expect(entries.single, contains('skipifsilent'));
    });
  });

  group('supply chain', () {
    final pubspec = File('pubspec.yaml').readAsLinesSync();

    Map<String, String> section(String name) {
      final entries = <String, String>{};
      var inside = false;
      for (final line in pubspec) {
        if (RegExp(r'^\S').hasMatch(line)) inside = line.startsWith('$name:');
        final entry = RegExp(r'^  ([a-z0-9_]+):\s*(.*)$').firstMatch(line);
        if (inside && entry != null) entries[entry[1]!] = entry[2]!.trim();
      }
      return entries;
    }

    test('the packages are the ones that were looked at', () {
      expect(section('dependencies').keys.toSet(), {
        'ffi',
        'file_selector',
        'flutter',
        'html',
        'media_kit',
        'media_kit_libs_windows_video',
        'media_kit_video',
        'path_provider_platform_interface',
        'shared_preferences',
        'sqlite3',
        'win32',
      });
      expect(section('dev_dependencies').keys.toSet(), {
        'flutter_test',
        'flutter_lints',
      });
    });

    test('every package is pinned to one version', () {
      final all = {...section('dependencies'), ...section('dev_dependencies')};
      for (final MapEntry(key: name, value: version) in all.entries) {
        if (name == 'flutter' || name == 'flutter_test') continue;
        expect(
          version,
          matches(RegExp(r'^\d+\.\d+\.\d+(\+\d+)?$')),
          reason: '$name must name one exact version',
        );
      }
      expect(
        pubspec.where((line) => RegExp(r'^\s+(git|path|url):').hasMatch(line)),
        isEmpty,
        reason: 'packages come from pub.dev only',
      );
    });

    test('the lock file names a checksum for every package from pub.dev', () {
      final lock = File('pubspec.lock').readAsStringSync();
      final hosted = RegExp(r'source: hosted').allMatches(lock).length;
      final hashed = RegExp(
        r'sha256: "?[0-9a-f]{64}"?',
      ).allMatches(lock).length;
      expect(hosted, greaterThan(20));
      expect(hashed, hosted);
      expect(lock, isNot(contains('source: git')));
    });

    test('libmpv is one fixed build, fetched over https and checked', () {
      final pin = File('windows/libmpv.cmake').readAsStringSync();
      String value(String name) =>
          RegExp('set\\($name\\s+"([^"]+)"\\)').firstMatch(pin)![1]!;

      final archive = value('DHARA_LIBMPV_ARCHIVE');
      expect(archive, matches(r'^mpv-dev-x86_64-\d{8}-git-[0-9a-f]+\.7z$'));
      expect(
        value('DHARA_LIBMPV_URL'),
        matches(
          r'^https://github\.com/shinchiro/mpv-winbuild-cmake/releases/'
          r'download/\d{8}/\$\{DHARA_LIBMPV_ARCHIVE\}$',
        ),
      );
      expect(value('DHARA_LIBMPV_SHA256'), matches(r'^[0-9a-f]{64}$'));
      // Nothing is used that does not match that hash: neither what is
      // downloaded nor an archive kept from an earlier build.
      expect(pin, contains(r'EXPECTED_HASH SHA256=${DHARA_LIBMPV_SHA256}'));
      expect(pin, contains('TLS_VERIFY ON'));
      expect(pin, contains(r'file(SHA256 "${DHARA_LIBMPV_CACHE}"'));

      // That file is what gets installed, not the libmpv of 2023 that
      // media_kit's plugin brings along.
      final build = File('windows/CMakeLists.txt').readAsStringSync();
      expect(build, contains('include(libmpv.cmake)'));
      expect(
        build,
        contains(
          r'list(FILTER PLUGIN_BUNDLED_LIBRARIES EXCLUDE REGEX '
          r'"/libmpv-2\\.dll$")',
        ),
      );
      expect(build, contains(r'install(FILES "${DHARA_LIBMPV_DLL}"'));

      // And the installer is only made from the library that was looked at.
      final listed = File('tool/bundled-libraries.sha256').readAsLinesSync();
      expect(
        listed.where((line) => line.endsWith('*libmpv-2.dll')),
        hasLength(1),
      );
    });
  });
}

/// One source file, without its comment lines.
class _Source {
  _Source(this.path, List<String> raw)
    : lines = [
        for (final line in raw)
          RegExp(r'^\s*(//|\*|/\*|<!--)').hasMatch(line) ? '' : line,
      ];

  final String path;
  final List<String> lines;
}

class _Hit {
  const _Hit(this.file, this.line, this.match);

  final String file;
  final int line;
  final RegExpMatch match;

  @override
  String toString() => '$file:$line: ${match.input.trim()}';
}

String _slashes(String path) => path.replaceAll(r'\', '/');

List<_Source> _dartFiles(String folder) => [
  for (final file in Directory(folder).listSync(recursive: true))
    if (file is File && file.path.endsWith('.dart'))
      _Source(_slashes(file.path), file.readAsLinesSync()),
];

List<_Hit> _hits(List<_Source> files, RegExp pattern) => [
  for (final file in files)
    for (final (index, line) in file.lines.indexed)
      for (final match in pattern.allMatches(line))
        _Hit(file.path, index + 1, match),
];
