import 'dart:io';

import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/features/downloads/download_store.dart';
import 'package:dhara/features/downloads/saved_copy.dart';
import 'package:dhara/features/downloads/saved_video.dart';
import 'package:dhara/features/downloads/video_signature.dart';
import 'package:dhara/features/player/subtitle_file.dart';
import 'package:flutter_test/flutter_test.dart';

/// How a Matroska file starts, with something after it.
const _matroska = <int>[0x1a, 0x45, 0xdf, 0xa3, 0x9f, 0x42, 0x86, 0x81, 0x01];

const _onA = 'http://10.0.0.1/films/Vivarium.2019.720p.mkv';
const _onB = 'http://10.0.0.2/films/Vivarium.2019.1080p.mkv';

void main() {
  late Directory temp;
  late Directory downloads;
  late LibraryDb library;
  late DownloadStore store;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('dhara_saved_copy_');
    downloads = Directory('${temp.path}${Platform.pathSeparator}Dhara')
      ..createSync();
    library = LibraryDb.inMemory();
    store = DownloadStore(library);
  });

  tearDown(() {
    library.close();
    temp.deleteSync(recursive: true);
  });

  /// Puts the film at [url] in the queue, with [subtitles] beside it.
  Download queue(String url, {List<String> subtitles = const []}) {
    final name = Uri.parse(url).pathSegments.last;
    final stem = url.substring(0, url.length - name.length);
    return store.add(
      DownloadRequest(
        url: url,
        serverName: name,
        title: 'Vivarium',
        year: 2019,
        label: 'Vivarium (2019)',
        size: _matroska.length,
        subtitles: [
          for (final subtitle in subtitles)
            DownloadSubtitleRequest(
              url: '$stem$subtitle',
              serverName: subtitle,
            ),
        ],
      ),
      root: downloads.path,
    )!;
  }

  File write(String path, List<int> bytes) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    return file..writeAsBytesSync(bytes);
  }

  /// Fetches [download] whole: its file holds [bytes], and each of its
  /// subtitle files a line of text.
  Download fetch(Download download, {List<int> bytes = _matroska}) {
    write(download.localPath, bytes);
    store.finish(download.id, size: bytes.length);
    for (final subtitle in download.subtitles) {
      write(
        download.subtitlePath(subtitle, separator: Platform.pathSeparator),
        '1\n00:00:01,000 --> 00:00:02,000\nHello\n'.codeUnits,
      );
      store.subtitleIs(subtitle.id, DownloadSubtitleState.saved);
    }
    return store.byId(download.id)!;
  }

  Future<SavedCopyResult> find(List<String> urls) =>
      savedCopyOf([for (final url in urls) Uri.parse(url)], store.byUrl);

  test('a video that was fetched whole is found, with its subtitle '
      'files', () async {
    final download = fetch(
      queue(
        _onA,
        subtitles: ['Vivarium.2019.720p.en.srt', 'Vivarium.2019.720p.bn.srt'],
      ),
    );

    final found = await find([_onB, _onA]);
    expect(found.problem, isNull);
    final copy = found.copy!;
    // The address it has in the library, not a place on the disk.
    expect(copy.url, Uri.parse(_onA));
    expect(copy.video.path, download.localPath);
    expect(copy.video.container, VideoContainer.matroska);
    expect(
      [for (final subtitle in copy.subtitles) subtitle.name],
      ['Vivarium.2019.720p.en.srt', 'Vivarium.2019.720p.bn.srt'],
    );
    for (final subtitle in copy.subtitles) {
      expect(File(subtitle.path).existsSync(), isTrue);
      expect(subtitle.path, startsWith(downloads.path));
    }
  });

  test('a video that is not saved, or not whole yet, is not found', () async {
    expect(await find([_onA, _onB]), (copy: null, problem: null));

    final download = queue(_onA);
    write(download.localPath, _matroska);
    // In the queue, paused or failed: the file there is not played.
    expect(await find([_onA]), (copy: null, problem: null));
    store.pause(download.id);
    expect(await find([_onA]), (copy: null, problem: null));
    store.fail(download.id, 'The server broke off.');
    expect(await find([_onA]), (copy: null, problem: null));
  });

  test('of several saved copies the first that can be played is '
      'taken', () async {
    final a = fetch(queue(_onA));
    fetch(queue(_onB));
    expect((await find([_onB, _onA])).copy!.url, Uri.parse(_onB));
    expect((await find([_onA, _onB])).copy!.url, Uri.parse(_onA));

    // The file of the first is gone: the other one is played.
    File(a.localPath).deleteSync();
    final found = await find([_onA, _onB]);
    expect(found.copy!.url, Uri.parse(_onB));
    expect(found.problem, isNull);
  });

  test('a saved file that is gone, or is not a video, is not played, and '
      'why is said', () async {
    final download = fetch(queue(_onA));
    File(download.localPath).deleteSync();
    expect(await find([_onA]), (copy: null, problem: SavedVideoProblem.gone));

    // A list saved under the video's name.
    write(download.localPath, '#EXTM3U\nC:\\Windows\\win.ini\n'.codeUnits);
    expect(await find([_onA]), (
      copy: null,
      problem: SavedVideoProblem.notAVideo,
    ));
  });

  test('a subtitle file that is gone, empty or was never fetched is left '
      'out; the video is played all the same', () async {
    final download = fetch(
      queue(
        _onA,
        subtitles: [
          'Vivarium.2019.720p.en.srt',
          'Vivarium.2019.720p.bn.srt',
          'Vivarium.2019.720p.hi.srt',
          'Vivarium.2019.720p.fr.srt',
        ],
      ),
    );
    String path(int index) => download.subtitlePath(
      download.subtitles[index],
      separator: Platform.pathSeparator,
    );
    File(path(0)).deleteSync();
    File(path(1)).writeAsBytesSync(const []);
    // Given up on by the fetch, though a file lies there.
    store.subtitleIs(download.subtitles[2].id, DownloadSubtitleState.givenUp);

    final found = await find([_onA]);
    expect(found.copy!.video.path, download.localPath);
    expect(
      [for (final subtitle in found.copy!.subtitles) subtitle.name],
      ['Vivarium.2019.720p.fr.srt'],
    );
  });

  group('a saved subtitle file', () {
    Matcher refusedAs(SavedVideoProblem problem) => throwsA(
      isA<SavedVideoError>().having((e) => e.problem, 'problem', problem),
    );

    String inDownloads(String name) =>
        '${downloads.path}${Platform.pathSeparator}$name';

    test('is taken with its path, its name and what it holds', () async {
      final file = write(
        inDownloads('film.en.srt'),
        '1\n00:00:01,000 --> 00:00:02,000\nHello\n'.codeUnits,
      );
      final saved = await checkSavedSubtitle(file.path, folder: downloads.path);
      expect(saved.path, file.path);
      expect(saved.name, 'film.en.srt');
      expect(saved.kind, SubtitleKind.srt);

      // What it holds counts, not what its name says.
      final styled = write(
        inDownloads('film.bn.srt'),
        '[Script Info]\nTitle: x\n'.codeUnits,
      );
      expect(
        (await checkSavedSubtitle(styled.path, folder: downloads.path)).kind,
        SubtitleKind.ass,
      );
    });

    test('is refused if it does not start as a subtitle file does: a '
        'server can send a list under such a name, and the player would '
        'follow it', () async {
      for (final (name, text) in const [
        ('edl.srt', '# mpv EDL v0\n\\\\host\\share\\x.srt\n'),
        ('m3u.srt', '#EXTM3U\nhttp://192.168.0.1/x\n'),
        ('cue.srt', 'FILE "C:\\x.wav" WAVE\nTRACK 01 AUDIO\n'),
        ('pls.ass', '[playlist]\nFile1=http://192.168.0.1/x\n'),
        ('zip.vtt', 'PK\u0003\u0004 and so on'),
        ('text.srt', 'text'),
      ]) {
        final file = write(inDownloads(name), text.codeUnits);
        await expectLater(
          checkSavedSubtitle(file.path, folder: downloads.path),
          refusedAs(SavedVideoProblem.unreadable),
          reason: name,
        );
      }
    });

    test('is refused outside the downloads folder', () async {
      final outside = write(
        '${temp.path}${Platform.pathSeparator}film.srt',
        'text'.codeUnits,
      );
      await expectLater(
        checkSavedSubtitle(outside.path, folder: downloads.path),
        refusedAs(SavedVideoProblem.outside),
      );
      await expectLater(
        checkSavedSubtitle(
          inDownloads('..${Platform.pathSeparator}film.srt'),
          folder: downloads.path,
        ),
        refusedAs(SavedVideoProblem.outside),
      );
    });

    test('is refused under a name that is no subtitle file\'s', () async {
      for (final name in ['film.mkv', 'film.txt', 'film.lua', 'film']) {
        final file = write(inDownloads(name), 'text'.codeUnits);
        await expectLater(
          checkSavedSubtitle(file.path, folder: downloads.path),
          refusedAs(SavedVideoProblem.notAVideoFile),
          reason: name,
        );
      }
    });

    test('is refused if it is gone, a folder, empty or too large', () async {
      await expectLater(
        checkSavedSubtitle(inDownloads('gone.srt'), folder: downloads.path),
        refusedAs(SavedVideoProblem.gone),
      );
      Directory(inDownloads('folder.srt')).createSync();
      await expectLater(
        checkSavedSubtitle(inDownloads('folder.srt'), folder: downloads.path),
        refusedAs(SavedVideoProblem.notAVideoFile),
      );
      write(inDownloads('empty.srt'), const []);
      await expectLater(
        checkSavedSubtitle(inDownloads('empty.srt'), folder: downloads.path),
        refusedAs(SavedVideoProblem.unreadable),
      );
      final large =
          File(inDownloads('large.srt')).openSync(mode: FileMode.write)
            ..setPositionSync(maxSubtitleFileBytes)
            ..writeByteSync(0)
            ..closeSync();
      expect(large.path, isNotEmpty);
      await expectLater(
        checkSavedSubtitle(inDownloads('large.srt'), folder: downloads.path),
        refusedAs(SavedVideoProblem.unreadable),
      );
    });
  });

  test('the language of a subtitle file is read from its name', () {
    expect(subtitleLanguageOf('film.en.srt'), 'en');
    expect(subtitleLanguageOf('Film.2019.720p.BEN.ass'), 'ben');
    expect(subtitleLanguageOf('film.srt'), isNull);
    expect(subtitleLanguageOf('film.forced.srt'), isNull);
    expect(subtitleLanguageOf('film.2019.srt'), isNull);
    expect(subtitleLanguageOf('srt'), isNull);
  });

  test('which subtitle file a saved video starts with', () {
    const english = ['eng', 'en'];
    // Off: none.
    expect(subtitleToStartWith(['film.en.srt', 'film.srt'], const []), isNull);
    // The wanted language first, wherever it stands.
    expect(subtitleToStartWith(['film.bn.srt', 'film.en.srt'], english), 1);
    expect(subtitleToStartWith(['film.srt', 'film.eng.srt'], english), 1);
    // Else the one whose name says no language.
    expect(subtitleToStartWith(['film.bn.srt', 'film.srt'], english), 1);
    // Never one in another language.
    expect(
      subtitleToStartWith(['film.bn.srt', 'film.hi.srt'], english),
      isNull,
    );
    expect(subtitleToStartWith(const [], english), isNull);
  });
}
