// Checks the hardening against the real bundled libmpv.
//
// Needs `libmpv-2.dll` from a Windows build, so it is skipped until
// `flutter build windows` has run at least once on this machine.
import 'dart:io';

import 'package:dhara/features/downloads/download_names.dart';
import 'package:dhara/features/downloads/saved_video.dart';
import 'package:dhara/features/downloads/video_signature.dart';
import 'package:dhara/features/playback/copy_probe.dart';
import 'package:dhara/features/player/player_reader.dart';
import 'package:dhara/features/player/secure_player.dart';
import 'package:dhara/features/player/subtitle_file.dart';
import 'package:dhara/features/player/track_options.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

import '../../support/local_server.dart';
import 'libmpv_tuning_checks.dart' as tuning;

File? _findLibmpv() {
  for (final mode in ['Release', 'Debug', 'Profile']) {
    final file = File('build/windows/x64/runner/$mode/libmpv-2.dll');
    if (file.existsSync()) return file;
  }
  return null;
}

final _sampleVideo = File(
  r'C:\Windows\ImmersiveControlPanel\SystemSettings\Assets'
  r'\SDRSampleAccessibility.mkv',
);

/// An MP4 that ships with Windows, for what FFmpeg reads.
final _sampleMp4 = File(
  r'C:\Windows\SystemApps'
  r'\Microsoft.Windows.CloudExperienceHost_cw5n1h2txyewy\media'
  r'\oobe-intro.mp4',
);

void main() {
  final libmpv = _findLibmpv();

  group('real libmpv', () {
    late Player player;
    late NativePlayer native;

    setUpAll(() {
      MediaKit.ensureInitialized(libmpv: libmpv!.absolute.path);
      // No window or sound device is needed for these checks.
      NativePlayer.test = true;
    });

    setUp(() {
      player = createPlayer();
      native = player.platform! as NativePlayer;
    });

    tearDown(() => player.dispose());

    test('is the build the app pins, not the one media_kit brings', () async {
      // media_kit's plugin bundles mpv 0.36 of 2023; `windows/libmpv.cmake`
      // puts a current build in its place.
      final version = await native.getProperty('mpv-version');
      expect(version, startsWith('mpv v'));
      expect(version, isNot(contains('v0.36.')));
    });

    test('is not hardened until hardenPlayer runs', () async {
      final actual = <String, String>{};
      for (final name in requiredMpvValues.keys) {
        actual[name] = await native.getProperty(name);
      }
      // Guards against the check passing vacuously.
      expect(findHardeningViolations(actual), isNotEmpty);
    });

    test('hardenPlayer applies and verifies every option', () async {
      await hardenPlayer(player);

      for (final entry in requiredMpvValues.entries) {
        expect(
          entry.value,
          contains(await native.getProperty(entry.key)),
          reason: entry.key,
        );
      }
    });

    test('every script mpv starts by itself is switched off', () async {
      final switches = (await native.getProperty(
        'options',
      )).split(',').where(isScriptSwitch).toList();
      expect(switches, contains('load-scripts'));

      await hardenPlayer(player);

      for (final name in switches) {
        expect(await native.getProperty(name), 'no', reason: name);
      }
    });

    test('the yt-dlp hook is shut down, where the build has one', () async {
      // Its start is not seen from here; its end is, in mpv's own log.
      final logged = Player(
        configuration: const PlayerConfiguration(
          logLevel: MPVLogLevel.debug,
          protocolWhitelist: allowedPlayerProtocols,
        ),
      );
      addTearDown(logged.dispose);
      final lines = <String>[];
      final listening = logged.stream.log.listen((log) => lines.add(log.text));
      addTearDown(listening.cancel);
      final hasHook =
          await (logged.platform! as NativePlayer).getProperty('ytdl') == 'yes';

      await hardenPlayer(logged);
      await Future<void>.delayed(const Duration(milliseconds: 300));

      if (!hasHook) {
        markTestSkipped('this libmpv is built without Lua: no hook in it');
        return;
      }
      expect(lines, contains(contains('Unloading script @ytdl_hook.lua')));
    });

    test('libmpv does not read user config files', () async {
      expect(await native.getProperty('config'), 'no');
    });

    test(
      'subtitles are drawn by libmpv and can be resized and delayed',
      () async {
        await hardenPlayer(player);

        expect(await native.getProperty('sub-ass'), 'yes');
        expect(await native.getProperty('sub-visibility'), 'yes');

        await native.setProperty('sub-ass-override', 'scale');
        await native.setProperty('sub-scale', '1.50');
        await native.setProperty('sub-delay', '-0.3');
        expect(await native.getProperty('sub-ass-override'), 'scale');
        expect(double.parse(await native.getProperty('sub-scale')), 1.5);
        expect(double.parse(await native.getProperty('sub-delay')), -0.3);
      },
    );

    test(
      'resuming: load paused, seek, then play continues from there',
      () async {
        await hardenPlayer(player);
        final loaded = player.stream.duration.firstWhere(
          (d) => d > Duration.zero,
        );
        await player.open(Media(_sampleVideo.path), play: false);
        await loaded;
        await player.seek(const Duration(seconds: 5));
        await player.play();

        // Playback must actually move on from the resume point.
        final position = await player.stream.position.firstWhere(
          (p) => p >= const Duration(seconds: 6),
        );
        expect(position.inSeconds, inInclusiveRange(6, 8));
        expect(player.state.playing, isTrue);
      },
      skip: _sampleVideo.existsSync() ? false : 'no sample video on this PC',
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test(
      'a hardened player still loads an external subtitle file',
      () async {
        final dir = Directory.systemTemp.createTempSync('dhara_libmpv_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final srt = File('${dir.path}${Platform.pathSeparator}sample.srt')
          ..writeAsStringSync(
            '1\n00:00:00,000 --> 00:00:09,000\nExternal line\n',
          );

        await hardenPlayer(player);
        await player.open(Media(_sampleVideo.path), play: false);
        await player.stream.duration.firstWhere((d) => d > Duration.zero);
        final file = await checkSubtitleFile(srt.path);
        expect(
          await PlayerReader(
            player,
          ).addSubtitleFile(file.path, file.kind, title: file.name),
          isTrue,
        );
        bool listed(Tracks tracks) =>
            tracks.subtitle.any((t) => t.title == 'sample.srt');
        if (!listed(player.state.tracks)) {
          await player.stream.tracks.firstWhere(listed);
        }

        final options = subtitleOptions(player.state.tracks.subtitle);
        expect(options.map((o) => o.label), ['Off', 'sample.srt · SRT']);
        expect(await native.getProperty('sid'), options.last.id);
      },
      // A video that ships with Windows; skipped where it does not exist.
      skip: _sampleVideo.existsSync() ? false : 'no sample video on this PC',
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test(
      'a redirect the server sends the player itself is not followed',
      () async {
        final server = await LocalServer.start();
        addTearDown(server.close);
        server.serveFile('/film.mkv', _sampleVideo);
        server.redirect('/moved.mkv', '${server.url('/film.mkv')}');
        Future<Duration> opened(String path) async {
          await player.open(Media('${server.url(path)}'), play: false);
          final duration = await player.stream.duration
              .firstWhere((d) => d > Duration.zero)
              .timeout(
                const Duration(seconds: 4),
                onTimeout: () => Duration.zero,
              );
          await player.stop();
          return duration;
        }

        // Left as it comes, the player goes where the server sends it: what
        // is refused below is refused by the hardening.
        expect(await opened('/moved.mkv'), greaterThan(Duration.zero));

        await hardenPlayer(player);
        server.requests.clear();
        expect(await opened('/moved.mkv'), Duration.zero);
        expect(
          server.requests.map((request) => request.uri.path),
          isNot(contains('/film.mkv')),
        );
        // The address itself still plays.
        expect(await opened('/film.mkv'), greaterThan(Duration.zero));
      },
      skip: _sampleVideo.existsSync() ? false : 'no sample video on this PC',
      timeout: const Timeout(Duration(seconds: 30)),
    );

    // The app only ever hands the player an http(s) address, but what a
    // server sends there need not be a video. mpv also reads playlists and
    // its own edit lists (EDL), and both can name other things to open.
    for (final (kind, list) in const [
      ('a playlist', '#EXTM3U\n@\n'),
      ('an edit list', '# mpv EDL v0\n@\n'),
    ]) {
      test(
        '$kind sent in place of a video cannot open a file of this PC',
        () async {
          final server = await LocalServer.start();
          addTearDown(server.close);
          server.serveFile('/film.mkv', _sampleVideo);
          server.serve(
            '/local.mkv',
            list.replaceFirst('@', _sampleVideo.path),
            contentType: 'video/x-matroska',
          );
          // The same list naming the server's own video plays: the one
          // above is refused, not merely not understood.
          server.serve(
            '/web.mkv',
            list.replaceFirst('@', '${server.url('/film.mkv')}'),
            contentType: 'video/x-matroska',
          );

          await hardenPlayer(player);
          Future<Duration> opened(String path) async {
            await player.open(Media('${server.url(path)}'), play: false);
            return player.stream.duration
                .firstWhere((d) => d > Duration.zero)
                .timeout(
                  const Duration(seconds: 4),
                  onTimeout: () => Duration.zero,
                );
          }

          expect(await opened('/local.mkv'), Duration.zero);
          expect(await native.getProperty('path'), isNot(_sampleVideo.path));
          expect(await opened('/web.mkv'), greaterThan(Duration.zero));
        },
        skip: _sampleVideo.existsSync() ? false : 'no sample video on this PC',
        timeout: const Timeout(Duration(seconds: 30)),
      );
    }

    // A list that names an address on the web is another matter: the
    // player follows it, to any host, and no setting of it says "videos
    // only". What keeps it out is that the app reads the start of a video
    // itself and tells the player the one container to read it as.
    test(
      'a video on a server is read as the container its first bytes are, '
      'and a list sent in its place is followed nowhere',
      () async {
        final server = await LocalServer.start();
        addTearDown(server.close);
        server
          ..serveFile('/film.mkv', _sampleVideo)
          ..serveFile('/film.mp4', _sampleMp4);
        final elsewhere = '${server.url('/film.mkv')}';
        const lists = {
          '/playlist.mkv': '#EXTM3U\n@\n',
          '/edit-list.mkv': '# mpv EDL v0\n@\n',
        };
        for (final MapEntry(key: path, value: list) in lists.entries) {
          server.serve(
            path,
            list.replaceFirst('@', elsewhere),
            contentType: 'video/x-matroska',
          );
        }
        // A server that looks at who asks: the start of a real video for
        // the app's small request, a list for the player.
        final start = _sampleVideo.readAsBytesSync().sublist(
          0,
          videoSignatureBytes,
        );
        server.routes['/two-faced.mkv'] = (request) async {
          final small =
              request.headers.value(HttpHeaders.rangeHeader) ==
              'bytes=0-${videoSignatureBytes - 1}';
          request.response
            ..statusCode = small ? HttpStatus.partialContent : HttpStatus.ok
            ..headers.set(HttpHeaders.contentTypeHeader, 'video/x-matroska');
          if (small) {
            request.response.add(start);
          } else {
            request.response.write('# mpv EDL v0\n$elsewhere\n');
          }
          await request.response.close();
        };

        await hardenPlayer(player);
        final reader = PlayerReader(player);
        final prober = CopyProber(isAllowedHost: (host) => host == '127.0.0.1');
        addTearDown(prober.close);

        /// Opens the address and says how long what it opened is (nothing
        /// if it opened nothing), and whether the player went on to the
        /// address the lists name.
        Future<(Duration, bool)> opened(String path) async {
          server.requests.clear();
          final refused = player.stream.error.first.then((_) => Duration.zero);
          final loaded = player.stream.duration.firstWhere(
            (d) => d > Duration.zero,
          );
          await player.open(Media('${server.url(path)}'), play: false);
          final duration = await Future.any([loaded, refused]).timeout(
            const Duration(seconds: 4),
            onTimeout: () => Duration.zero,
          );
          await player.stop();
          final followed = server.requests.any(
            (request) => request.uri.path == '/film.mkv',
          );
          return (duration, followed);
        }

        // The app takes a list for no video ...
        for (final path in lists.keys) {
          final probe = await prober.probeOne(server.url(path));
          expect(probe.ok, isFalse, reason: path);
          expect(probe.container, isNull, reason: path);
        }
        // ... and for a reason: a player left to itself follows it.
        expect(await reader.readVideosAs(anyContainerMpvOptions), isTrue);
        for (final path in lists.keys) {
          final (duration, followed) = await opened(path);
          expect(duration, greaterThan(Duration.zero), reason: path);
          expect(followed, isTrue, reason: path);
        }

        // Told what to read, it follows none: whichever container that
        // is, and also when the app was shown the start of a real video.
        final seen = await prober.probeOne(server.url('/two-faced.mkv'));
        expect(seen.ok, isTrue);
        expect(seen.container, VideoContainer.matroska);
        for (final container in [VideoContainer.matroska, VideoContainer.mp4]) {
          expect(await reader.readVideosAs(container.mpvOptions), isTrue);
          for (final path in [...lists.keys, '/two-faced.mkv']) {
            final (duration, followed) = await opened(path);
            expect(duration, Duration.zero, reason: '$path as $container');
            expect(followed, isFalse, reason: '$path as $container');
          }
        }

        // A video plays, read as what the app found it to be.
        for (final (path, container) in const [
          ('/film.mkv', VideoContainer.matroska),
          ('/film.mp4', VideoContainer.mp4),
        ]) {
          final probe = await prober.probeOne(server.url(path));
          expect(probe.container, container, reason: path);
          expect(await reader.readVideosAs(container.mpvOptions), isTrue);
          final (duration, _) = await opened(path);
          expect(duration, greaterThan(Duration.zero), reason: path);
        }
      },
      skip: _sampleVideo.existsSync() && _sampleMp4.existsSync()
          ? false
          : 'no sample videos on this PC',
      timeout: const Timeout(Duration(seconds: 90)),
    );

    // A video the user downloaded is played from the disk. What was saved
    // came from a server, and need not be a video.
    group('a saved file', () {
      late Directory downloads;

      setUp(() {
        downloads = Directory.systemTemp.createTempSync('dhara_libmpv_saved_');
      });

      tearDown(() => downloads.deleteSync(recursive: true));

      File save(String name, List<int> bytes) =>
          File('${downloads.path}${Platform.pathSeparator}$name')
            ..writeAsBytesSync(bytes);

      /// Opens [path] with the player set to [options] first, and says
      /// how long what it opened is: nothing if it opened nothing.
      Future<Duration> opened(String path, Map<String, String> options) async {
        for (final option in options.entries) {
          await native.setProperty(option.key, option.value);
        }
        // Whichever comes first: it is open, or the player says it cannot
        // open it (so that a refusal need not be waited out).
        final refused = player.stream.error.first.then((_) => Duration.zero);
        final loaded = player.stream.duration.firstWhere(
          (d) => d > Duration.zero,
        );
        await player.open(Media(path), play: false);
        final duration = await Future.any([
          loaded,
          refused,
        ]).timeout(const Duration(seconds: 4), onTimeout: () => Duration.zero);
        await player.stop();
        return duration;
      }

      test(
        'plays by its path, read as the container it is, with the '
        'protocol whitelist as it stands',
        () async {
          await hardenPlayer(player);
          for (final (sample, container) in [
            (_sampleVideo, VideoContainer.matroska),
            if (_sampleMp4.existsSync()) (_sampleMp4, VideoContainer.mp4),
          ]) {
            final name = savedVideoName(
              sample.path.split(Platform.pathSeparator).last,
            )!;
            final file = save(name, sample.readAsBytesSync());
            final saved = await checkSavedVideo(
              file.path,
              folder: downloads.path,
            );
            expect(saved.container, container);
            expect(
              await opened(saved.path, saved.container.mpvOptions),
              greaterThan(Duration.zero),
              reason: name,
            );
            // Read as another container it is not read at all.
            final other = container == VideoContainer.matroska
                ? VideoContainer.mp4
                : VideoContainer.matroska;
            expect(await opened(saved.path, other.mpvOptions), Duration.zero);
          }
          // The whitelist was not widened for it.
          expect(
            await native.getProperty('stream-lavf-o'),
            contains('protocol_whitelist=http,https,tcp,tls,crypto'),
          );
        },
        skip: _sampleVideo.existsSync() ? false : 'no sample video on this PC',
        timeout: const Timeout(Duration(seconds: 60)),
      );

      for (final (kind, text) in const [
        ('a playlist', '#EXTM3U\n@\n'),
        ('an edit list', '# mpv EDL v0\n@\n'),
        (
          'a cue sheet',
          'REM free\nFILE "@" WAVE\nTRACK 01 AUDIO\nINDEX 01 00:00:00\n',
        ),
      ]) {
        test(
          '$kind saved under a video\'s name is refused by the check, and '
          'not followed by a player told what to read',
          () async {
            await hardenPlayer(player);
            final list = save(
              'film.mkv',
              text.replaceFirst('@', _sampleVideo.path).codeUnits,
            );

            // Left to itself the player follows it, to another file of
            // this PC: what stops it below is the app, not mpv.
            expect(
              await opened(list.path, anyContainerMpvOptions),
              greaterThan(Duration.zero),
            );

            await expectLater(
              checkSavedVideo(list.path, folder: downloads.path),
              throwsA(
                isA<SavedVideoError>().having(
                  (error) => error.problem,
                  'problem',
                  SavedVideoProblem.notAVideo,
                ),
              ),
            );
            // And were it handed over all the same, as any container:
            for (final container in VideoContainer.values) {
              expect(
                await opened(list.path, container.mpvOptions),
                Duration.zero,
                reason: '$container',
              );
            }
            // After a saved file, an address is left to the player again.
            expect(
              await opened(_sampleVideo.path, anyContainerMpvOptions),
              greaterThan(Duration.zero),
            );
          },
          skip: _sampleVideo.existsSync()
              ? false
              : 'no sample video on this PC',
          timeout: const Timeout(Duration(seconds: 120)),
        );
      }

      test(
        'a folder with a video\'s name is refused by the check, which is '
        'all that keeps the player from what lies in it',
        () async {
          await hardenPlayer(player);
          final folder = Directory(
            '${downloads.path}${Platform.pathSeparator}season.mkv',
          )..createSync();
          File(
            '${folder.path}${Platform.pathSeparator}film.mkv',
          ).writeAsBytesSync(_sampleVideo.readAsBytesSync());

          // Given a folder, the player plays the files in it, and being
          // told a reader does not change that.
          expect(
            await opened(folder.path, anyContainerMpvOptions),
            greaterThan(Duration.zero),
          );
          expect(
            await opened(folder.path, VideoContainer.matroska.mpvOptions),
            greaterThan(Duration.zero),
          );

          await expectLater(
            checkSavedVideo(folder.path, folder: downloads.path),
            throwsA(
              isA<SavedVideoError>().having(
                (error) => error.problem,
                'problem',
                SavedVideoProblem.notAVideoFile,
              ),
            ),
          );
        },
        skip: _sampleVideo.existsSync() ? false : 'no sample video on this PC',
        timeout: const Timeout(Duration(seconds: 30)),
      );

      test('the reader the player is set to is read back as it was set: '
          'the screen opens a saved file only then', () async {
        await hardenPlayer(player);
        for (final options in [
          for (final container in VideoContainer.values) container.mpvOptions,
          anyContainerMpvOptions,
        ]) {
          for (final option in options.entries) {
            await native.setProperty(option.key, option.value);
          }
          for (final option in options.entries) {
            expect(
              await native.getProperty(option.key),
              option.value,
              reason: '${option.key} of $options',
            );
          }
        }
      });

      test(
        'its subtitle files are added by their path once they were '
        'checked, and one is shown only if it is asked for',
        () async {
          await hardenPlayer(player);
          final video = await checkSavedVideo(
            save('film.mkv', _sampleVideo.readAsBytesSync()).path,
            folder: downloads.path,
          );
          const text = '1\n00:00:00,000 --> 00:00:05,000\nHello\n';
          final english = await checkSavedSubtitle(
            save('film.en.srt', text.codeUnits).path,
            folder: downloads.path,
          );
          final bangla = await checkSavedSubtitle(
            save('film.bn.srt', text.codeUnits).path,
            folder: downloads.path,
          );

          final reader = PlayerReader(player);
          expect(await reader.readVideosAs(video.container.mpvOptions), isTrue);
          final loaded = player.stream.duration.firstWhere(
            (d) => d > Duration.zero,
          );
          await player.open(Media(video.path), play: false);
          await loaded.timeout(const Duration(seconds: 10));
          final before = int.parse(
            await native.getProperty('track-list/count'),
          );
          final shown = await native.getProperty('sid');

          // Offered: it is there, and what is shown stays as it was.
          expect(
            await reader.addSubtitleFile(
              english.path,
              english.kind,
              title: english.name,
              language: 'en',
              select: false,
            ),
            isTrue,
          );
          expect(
            int.parse(await native.getProperty('track-list/count')),
            before + 1,
          );
          expect(await native.getProperty('sid'), shown);

          // Asked for: it is the one shown.
          expect(
            await reader.addSubtitleFile(
              bangla.path,
              bangla.kind,
              title: bangla.name,
              language: 'bn',
            ),
            isTrue,
          );
          // Not while another video is on its way.
          expect(
            await reader.addSubtitleFile(
              bangla.path,
              bangla.kind,
              title: bangla.name,
              stillWanted: () => false,
            ),
            isFalse,
          );
          expect(
            int.parse(await native.getProperty('track-list/count')),
            before + 2,
          );
          final sid = int.parse(await native.getProperty('sid'));
          expect(
            await native.getProperty('track-list/${before + 1}/title'),
            'film.bn.srt',
          );
          expect(
            await native.getProperty('track-list/${before + 1}/lang'),
            'bn',
          );
          expect(
            await native.getProperty('track-list/${before + 1}/id'),
            '$sid',
          );
          expect(
            await native.getProperty('track-list/${before + 1}/external'),
            'yes',
          );
          await player.stop();
        },
        skip: _sampleVideo.existsSync() ? false : 'no sample video on this PC',
        timeout: const Timeout(Duration(seconds: 60)),
      );

      test(
        'a list saved under a subtitle\'s name is refused by the check, '
        'and not followed by a player told what to read; a real subtitle '
        'file is read beside a video of either reader',
        () async {
          await hardenPlayer(player);
          final server = await LocalServer.start();
          addTearDown(server.close);
          server.serve('/far.srt', '1\n00:00:00,000 --> 00:00:05,000\nFar\n');
          final list = '# mpv EDL v0\n${server.url('/far.srt')}\n';
          const text = '1\n00:00:00,000 --> 00:00:05,000\nHello\n';

          for (final (sample, name) in [
            (_sampleVideo, 'film.mkv'),
            if (_sampleMp4.existsSync()) (_sampleMp4, 'clip.mp4'),
          ]) {
            final video = await checkSavedVideo(
              save(name, sample.readAsBytesSync()).path,
              folder: downloads.path,
            );
            final reader = PlayerReader(player);
            expect(
              await reader.readVideosAs(video.container.mpvOptions),
              isTrue,
            );
            final loaded = player.stream.duration.firstWhere(
              (d) => d > Duration.zero,
            );
            await player.open(Media(video.path), play: false);
            await loaded.timeout(const Duration(seconds: 10));
            Future<int> tracks() async =>
                int.parse(await native.getProperty('track-list/count'));
            final before = await tracks();

            // A real one is read, whatever the video is read as.
            final real = await checkSavedSubtitle(
              save('$name.en.srt', text.codeUnits).path,
              folder: downloads.path,
            );
            expect(
              await reader.addSubtitleFile(
                real.path,
                real.kind,
                title: real.name,
              ),
              isTrue,
              reason: name,
            );
            expect(await tracks(), before + 1, reason: name);
            // And the player reads the video as before.
            for (final option in video.container.mpvOptions.entries) {
              expect(
                await native.getProperty(option.key),
                option.value,
                reason: '${option.key} after a subtitle file, $name',
              );
            }
            expect(await native.getProperty('sub-demuxer'), '');

            // The list: the check refuses it.
            final fake = save('$name.bn.srt', list.codeUnits);
            await expectLater(
              checkSavedSubtitle(fake.path, folder: downloads.path),
              throwsA(isA<SavedVideoError>()),
            );
            // And were it handed over all the same, as any kind:
            for (final kind in SubtitleKind.values) {
              await reader.addSubtitleFile(
                fake.path,
                kind,
                title: 'fake',
                select: false,
              );
            }
            await Future<void>.delayed(const Duration(milliseconds: 500));
            expect(server.requests, isEmpty, reason: name);
            await player.stop();
          }

          // Left to itself the player follows it, to an address of the
          // list's choosing: what stops it above is the app, not mpv.
          await native.setProperty('demuxer', '');
          await native.setProperty('demuxer-lavf-format', '');
          final loaded = player.stream.duration.firstWhere(
            (d) => d > Duration.zero,
          );
          await player.open(Media(_sampleVideo.path), play: false);
          await loaded.timeout(const Duration(seconds: 10));
          await native.command([
            'sub-add',
            save('left.srt', list.codeUnits).path,
            'auto',
          ]);
          await Future<void>.delayed(const Duration(milliseconds: 500));
          expect(server.requests, isNotEmpty);
          await player.stop();
        },
        skip: _sampleVideo.existsSync() ? false : 'no sample video on this PC',
        timeout: const Timeout(Duration(seconds: 120)),
      );
    });
  }, skip: libmpv == null ? 'libmpv-2.dll not built yet' : false);

  // In this process, after the checks above (see the note in that file).
  tuning.main();
}
