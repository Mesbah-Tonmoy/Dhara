import 'dart:io';

import 'package:dhara/features/player/subtitle_file.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('dhara_subs_'));
  tearDown(() => dir.deleteSync(recursive: true));

  String write(
    String name, {
    String content = '1\n00:00:00,000 --> 00:00:02,000\nhi\n',
  }) {
    final file = File('${dir.path}${Platform.pathSeparator}$name')
      ..writeAsStringSync(content);
    return file.path;
  }

  Matcher refuses(String message) {
    return throwsA(
      isA<SubtitleFileError>().having((e) => e.message, 'message', message),
    );
  }

  test('accepts the whitelisted subtitle types', () async {
    for (final name in ['a.srt', 'b.ass', 'c.ssa', 'd.vtt', 'UPPER.SRT']) {
      final file = await checkSubtitleFile(write(name));
      expect(file.name, name);
      expect(File(file.path).existsSync(), isTrue);
      expect(File(file.path).isAbsolute, isTrue);
    }
  });

  test('keeps spaces and brackets in the file name', () async {
    final file = await checkSubtitleFile(write('My Film (2021) [1080p].srt'));

    expect(file.name, 'My Film (2021) [1080p].srt');
  });

  test('refuses other file types, including look-alikes', () async {
    for (final name in [
      'movie.mkv',
      'run.exe',
      'script.srt.bat',
      'notes.txt',
      'noextension',
      '.srt.lnk',
    ]) {
      await expectLater(
        checkSubtitleFile(write(name)),
        refuses('Unsupported subtitle type'),
        reason: name,
      );
    }
  });

  test('refuses a missing file', () async {
    await expectLater(
      checkSubtitleFile('${dir.path}${Platform.pathSeparator}missing.srt'),
      refuses('Subtitle file not found'),
    );
  });

  test('refuses a folder named like a subtitle', () async {
    final folder = Directory('${dir.path}${Platform.pathSeparator}folder.srt')
      ..createSync();

    await expectLater(
      checkSubtitleFile(folder.path),
      refuses('Subtitle file not found'),
    );
  });

  test('refuses an empty file', () async {
    await expectLater(
      checkSubtitleFile(write('empty.srt', content: '')),
      refuses('Subtitle file is empty'),
    );
  });

  test('says what a file holds, which is what the player is told to read '
      'it as', () async {
    expect((await checkSubtitleFile(write('a.srt'))).kind, SubtitleKind.srt);
    expect(
      (await checkSubtitleFile(
        write('b.srt', content: 'WEBVTT\n\n00:01.000 --> 00:02.000\nhi\n'),
      )).kind,
      SubtitleKind.webVtt,
    );
  });

  test('refuses a file that does not start as a subtitle file does', () async {
    for (final content in [
      '# mpv EDL v0\nC:\\Users\\me\\film.mkv\n',
      '#EXTM3U\nhttp://192.168.0.1/x\n',
      'just some text\n',
    ]) {
      await expectLater(
        checkSubtitleFile(write('list.srt', content: content)),
        refuses('This is not a subtitle file'),
      );
    }
  });

  group('subtitleKindOf', () {
    SubtitleKind? of(String text) => subtitleKindOf(text.codeUnits);

    test('knows SubRip by its first line of times', () {
      expect(of('1\n00:00:01,000 --> 00:00:02,000\nHi\n'), SubtitleKind.srt);
      expect(
        of('\r\n\r\n 12 \r\n00:00:01,000 --> 00:00:02,000\r\nHi\r\n'),
        SubtitleKind.srt,
      );
      // Without the number, and with a point for the comma.
      expect(of('00:00:01.000 --> 00:00:02.000\nHi\n'), SubtitleKind.srt);
      expect(of('1\n0:0:1,0-->0:0:2,0\nHi\n'), SubtitleKind.srt);
    });

    test('knows it in the encodings subtitle files come in', () {
      const text = '1\r\n00:00:01,000 --> 00:00:02,000\r\nHi\r\n';
      expect(
        subtitleKindOf([0xEF, 0xBB, 0xBF, ...text.codeUnits]),
        SubtitleKind.srt,
      );
      expect(
        subtitleKindOf([
          0xFF,
          0xFE,
          for (final unit in text.codeUnits) ...[unit, 0],
        ]),
        SubtitleKind.srt,
      );
      expect(
        subtitleKindOf([
          0xFE,
          0xFF,
          for (final unit in text.codeUnits) ...[0, unit],
        ]),
        SubtitleKind.srt,
      );
      // Letters of another alphabet behind the times change nothing.
      expect(
        subtitleKindOf([
          ...'1\n00:00:01,000 --> 00:00:02,000\n'.codeUnits,
          0xE0,
          0xA6,
          0xAC,
          0xFF,
        ]),
        SubtitleKind.srt,
      );
    });

    test('knows WebVTT and SubStation Alpha by their first line', () {
      expect(
        of('WEBVTT\n\n00:01.000 --> 00:02.000\nHi\n'),
        SubtitleKind.webVtt,
      );
      expect(of('WEBVTT - a film\n'), SubtitleKind.webVtt);
      expect(of('[Script Info]\nTitle: x\n'), SubtitleKind.ass);
      expect(
        of('; made by a tool\n!: and so on\n[script info]\n'),
        SubtitleKind.ass,
      );
      expect(of('[V4+ Styles]\nFormat: Name\n'), SubtitleKind.ass);
    });

    test('takes nothing else for a subtitle file', () {
      for (final text in [
        '',
        '\n\n\n',
        '# mpv EDL v0\nfilm.mkv\n',
        '#EXTM3U\nfilm.mkv\n',
        'REM a cue sheet\nFILE "film.wav" WAVE\n',
        'FILE "film.wav" WAVE\n',
        '[playlist]\nFile1=film.mkv\n',
        '[InternetShortcut]\nURL=http://192.168.0.1/\n',
        '[Reference]\nRef1=http://192.168.0.1/\n',
        'WEBVTTX\n',
        'PK\u0003\u0004',
        'Rar!\u001a\u0007',
        '1\n',
        '1\nfilm.mkv\n',
        '12345678901\n00:00:01,000 --> 00:00:02,000\n',
        'film.mkv\n00:00:01,000 --> 00:00:02,000\n',
        '<html><body>404</body></html>',
      ]) {
        expect(of(text), isNull, reason: text);
      }
    });
  });

  test('refuses a file over the size limit', () async {
    final path = write('huge.srt');
    final handle = File(path).openSync(mode: FileMode.write);
    handle.truncateSync(maxSubtitleFileBytes + 1);
    handle.closeSync();

    await expectLater(
      checkSubtitleFile(path),
      refuses('Subtitle file is too large'),
    );
  });
}
