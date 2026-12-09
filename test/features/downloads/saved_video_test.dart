import 'dart:io';

import 'package:dhara/features/downloads/saved_video.dart';
import 'package:dhara/features/downloads/video_signature.dart';
import 'package:flutter_test/flutter_test.dart';

/// How a Matroska file starts, with something after it.
const _matroska = <int>[0x1a, 0x45, 0xdf, 0xa3, 0x9f, 0x42, 0x86, 0x81, 0x01];

void main() {
  late Directory temp;
  late Directory downloads;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('dhara_saved_');
    downloads = Directory(_join(temp.path, 'Dhara'))..createSync();
  });

  tearDown(() => temp.deleteSync(recursive: true));

  File save(String name, List<int> bytes, {Directory? folder}) {
    final file = File(_join((folder ?? downloads).path, name));
    file.parent.createSync(recursive: true);
    return file..writeAsBytesSync(bytes);
  }

  Future<SavedVideo> check(String path) =>
      checkSavedVideo(path, folder: downloads.path);

  Matcher refusedAs(SavedVideoProblem problem) => throwsA(
    isA<SavedVideoError>().having((e) => e.problem, 'problem', problem),
  );

  test('a video in the downloads folder is taken, with what it is', () async {
    final film = save(_join('The Bay', 'The.Bay.S01E02.mkv'), _matroska);
    final saved = await check(film.path);
    expect(saved.path, film.path);
    expect(saved.container, VideoContainer.matroska);

    final other = save('film.MP4', [0, 0, 0, 0x18, ...'ftypisom'.codeUnits]);
    expect((await check(other.path)).container, VideoContainer.mp4);
  });

  test('goes by what the file holds, not by its extension', () async {
    final film = save('film.avi', _matroska);
    expect((await check(film.path)).container, VideoContainer.matroska);
  });

  test('a list or a text saved under a video\'s name is refused', () async {
    for (final (name, text) in const [
      ('a.mkv', '#EXTM3U\nC:\\Windows\\win.ini\n'),
      ('b.mkv', '# mpv EDL v0\nC:\\Windows\\win.ini\n'),
      ('c.mp4', 'REM free\nFILE "C:\\Windows\\win.ini" WAVE\n'),
      ('d.mkv', '<html>Sign in</html>'),
      ('e.mkv', ''),
    ]) {
      final file = save(name, text.codeUnits);
      await expectLater(
        check(file.path),
        refusedAs(SavedVideoProblem.notAVideo),
        reason: name,
      );
    }
  });

  test('a file that is not there is said to be gone', () async {
    await expectLater(
      check(_join(downloads.path, 'gone.mkv')),
      refusedAs(SavedVideoProblem.gone),
    );
  });

  test('a file outside the downloads folder is refused unread', () async {
    final outside = save('film.mkv', _matroska, folder: temp);
    await expectLater(
      check(outside.path),
      refusedAs(SavedVideoProblem.outside),
    );
    // By a way that leads out of the folder again.
    await expectLater(
      check(_join(downloads.path, '..', 'film.mkv')),
      refusedAs(SavedVideoProblem.outside),
    );
    // The folder itself.
    await expectLater(
      check(downloads.path),
      refusedAs(SavedVideoProblem.outside),
    );
  });

  test(
    'a name that is no video\'s is refused, whatever the file holds',
    () async {
      for (final name in const [
        'film.exe',
        'film.mkv.part',
        'film',
        'film.srt',
      ]) {
        final file = save(name, _matroska);
        await expectLater(
          check(file.path),
          refusedAs(SavedVideoProblem.notAVideoFile),
          reason: name,
        );
      }
    },
  );

  test('a folder with a video\'s name is no video', () async {
    final folder = Directory(_join(downloads.path, 'folder.mkv'))..createSync();
    save('inside.mkv', _matroska, folder: folder);
    await expectLater(
      check(folder.path),
      refusedAs(SavedVideoProblem.notAVideoFile),
    );
  });

  test('a link is not followed out of the folder', () async {
    final outside = save('real.mkv', _matroska, folder: temp);
    final elsewhere = Directory(_join(temp.path, 'elsewhere'))..createSync();
    save('film.mkv', _matroska, folder: elsewhere);
    final Link fileLink;
    final Link folderLink;
    try {
      fileLink = Link(_join(downloads.path, 'link.mkv'))
        ..createSync(outside.path);
      folderLink = Link(_join(downloads.path, 'Series'))
        ..createSync(elsewhere.path);
    } on FileSystemException {
      markTestSkipped('this user may not make links');
      return;
    }
    // The file itself is a link.
    await expectLater(
      check(fileLink.path),
      refusedAs(SavedVideoProblem.outside),
    );
    // A folder on the way is one.
    await expectLater(
      check(_join(folderLink.path, 'film.mkv')),
      refusedAs(SavedVideoProblem.outside),
    );
  });
}

String _join(String first, String second, [String? third]) =>
    [first, second, ?third].join(Platform.pathSeparator);
