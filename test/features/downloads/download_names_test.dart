import 'package:dhara/features/downloads/download_names.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String? part(String raw, {int maxLength = 120}) =>
      safeNamePart(raw, maxLength: maxLength);

  group('safeNamePart', () {
    test('leaves an ordinary name as it is', () {
      expect(
        part('Vivarium.2019.1080p.BluRay.x264-[YTS.MX]'),
        'Vivarium.2019.1080p.BluRay.x264-[YTS.MX]',
      );
      expect(part('আয়নাবাজি (2016)'), 'আয়নাবাজি (2016)');
    });

    test('takes out what parts a path or is forbidden in a name', () {
      expect(part(r'a/b\c:d*e?f"g<h>i|j'), 'a b c d e f g h i j');
      expect(part(r'..\..\Windows\System32\evil'), 'Windows System32 evil');
      expect(part('../../etc/passwd'), 'etc passwd');
    });

    test('a name of dots or spaces alone is no name', () {
      expect(part('..'), isNull);
      expect(part('.'), isNull);
      expect(part(' . . '), isNull);
      expect(part(''), isNull);
      expect(part('///'), isNull);
    });

    test('drops spaces and dots at both ends, and runs of spaces', () {
      expect(part('  .hidden film.  . '), 'hidden film');
      expect(part('a   b \t c'), 'a b c');
    });

    test('takes out what cannot be seen', () {
      final hidden = [
        0x00,
        0x07,
        0x1b,
        0x7f,
        0x85,
        0xad,
        0x200b,
        0x200e,
      ].map(String.fromCharCode).join();
      expect(part('fi${hidden}lm'), 'film');
      // A mark that turns the direction of the text: "film<mark>vkm.exe"
      // would be shown as "filmexe.mkv".
      final turned = 'film${String.fromCharCode(0x202e)}vkm.exe';
      expect(part(turned), 'filmvkm.exe');
      expect(part('a${String.fromCharCode(0x2066)}b'), 'ab');
      expect(part('${String.fromCharCode(0xfeff)}name'), 'name');
      // A line break in a name.
      expect(part('one\r\ntwo'), 'onetwo');
    });

    test('keeps a whole character and drops half of one', () {
      const clap = '🎬';
      expect(clap.length, 2);
      expect(part('a${clap}b'), 'a${clap}b');
      expect(part('a${clap[0]}b'), 'ab');
      expect(part('a${clap[1]}b'), 'ab');
      // Cut to length, not through the middle of it.
      expect(part('abc$clap', maxLength: 4), 'abc');
      expect(part('abc$clap', maxLength: 5), 'abc$clap');
    });

    test('is cut to length, and tidied again after the cut', () {
      expect(part('a' * 300), 'a' * 120);
      expect(part('abc. def', maxLength: 5), 'abc');
    });

    test('a name Windows keeps for a device gets a mark in front', () {
      expect(part('CON'), '_CON');
      expect(part('nul'), '_nul');
      expect(part('Com1'), '_Com1');
      expect(part('LPT9.anything.at.all'), '_LPT9.anything.at.all');
      expect(part('aux .x'), '_aux .x');
      // Not one of them.
      expect(part('console'), 'console');
      expect(part('com10'), 'com10');
      expect(part('The Con'), 'The Con');
    });
  });

  group('savedVideoName', () {
    test('keeps the name and puts the extension in lower case', () {
      expect(
        savedVideoName('The.Bay.S01E02.720p.MKV'),
        'The.Bay.S01E02.720p.mkv',
      );
      expect(savedVideoName('film.mp4'), 'film.mp4');
    });

    test('is none unless the extension is a video\'s', () {
      for (final name in const [
        'setup.exe',
        'film.mkv.exe',
        'film.mkv.lnk',
        'run.bat',
        'film',
        'film.',
        'film.mkv ',
        'film.mkv.',
        'film.srt',
        'film.m3u8',
        'film.part',
      ]) {
        expect(savedVideoName(name), isNull, reason: name);
      }
    });

    test('takes only the last part of a name that comes with folders', () {
      expect(savedVideoName(r'..\..\Start Menu\Startup\x.mkv'), 'x.mkv');
      expect(savedVideoName('/a/b/../c.mp4'), 'c.mp4');
    });

    test('a name that is nothing but an extension still gets a name', () {
      expect(savedVideoName('.mkv'), 'video.mkv');
      expect(savedVideoName('???.mkv'), 'video.mkv');
      expect(savedVideoName('....mkv'), 'video.mkv');
    });

    test('a device\'s name is no file name', () {
      expect(savedVideoName('CON.mkv'), '_CON.mkv');
      expect(savedVideoName('nul.x.mp4'), '_nul.x.mp4');
    });

    test('is cut to length before the extension', () {
      final name = savedVideoName('${'x' * 400}.mkv')!;
      expect(name, '${'x' * maxFileStemLength}.mkv');
    });
  });

  group('savedSubtitleName', () {
    test('takes the subtitle types the player takes, and no other', () {
      expect(
        savedSubtitleName('The.Bay.S01E02.en.SRT'),
        'The.Bay.S01E02.en.srt',
      );
      expect(savedSubtitleName('a.ass'), 'a.ass');
      expect(savedSubtitleName('a.mkv'), isNull);
      expect(savedSubtitleName('a.srt.exe'), isNull);
      expect(savedSubtitleName('a.sub'), isNull);
    });
  });

  group('titleFolderName', () {
    test('is the title, with its year', () {
      expect(titleFolderName('Vivarium', year: 2019), 'Vivarium (2019)');
      expect(titleFolderName('The Bay'), 'The Bay');
    });

    test('is made safe like any name', () {
      expect(titleFolderName('Face/Off', year: 1997), 'Face Off (1997)');
      expect(titleFolderName('..'), 'Untitled');
      expect(titleFolderName('', year: 2001), 'Untitled (2001)');
      expect(titleFolderName('What If...?'), 'What If');
      expect(titleFolderName('NUL'), '_NUL');
    });

    test('keeps the year when the title is cut', () {
      final name = titleFolderName('t' * 200, year: 2020);
      expect(name.length, maxFolderNameLength);
      expect(name, endsWith('t (2020)'));
    });
  });

  test('numberedName puts the number before the extension', () {
    expect(numberedName('Film.2019.mkv', 2), 'Film.2019 (2).mkv');
    expect(numberedName('Folder', 3), 'Folder (3)');
  });

  group('liesInside', () {
    test('a file in the folder, or deeper, lies inside', () {
      expect(
        liesInside(r'D:\Downloads\Dhara', r'D:\Downloads\Dhara\a.mkv'),
        isTrue,
      );
      expect(
        liesInside(r'D:\Downloads\Dhara', r'D:\Downloads\Dhara\The Bay\a.mkv'),
        isTrue,
      );
      expect(
        liesInside(r'D:\Downloads\Dhara\', r'd:/downloads/dhara/a.mkv'),
        isTrue,
      );
      expect(liesInside('/home/u/Dhara', '/home/u/Dhara/a.mkv'), isTrue);
    });

    test('the folder itself, its neighbours and what leads out do not', () {
      const root = r'D:\Downloads\Dhara';
      for (final path in const [
        r'D:\Downloads\Dhara',
        r'D:\Downloads\Dhara\',
        r'D:\Downloads\Dhara2\a.mkv',
        r'D:\Downloads\a.mkv',
        r'D:\Downloads\Dhara\..\a.mkv',
        r'D:\Downloads\Dhara\x\..\..\a.mkv',
        r'D:\Downloads\Dhara\.\a.mkv',
        r'C:\Downloads\Dhara\a.mkv',
        r'\Downloads\Dhara\a.mkv',
        r'Downloads\Dhara\a.mkv',
        '',
      ]) {
        expect(liesInside(root, path), isFalse, reason: path);
      }
      expect(liesInside('', r'D:\a.mkv'), isFalse);
      expect(liesInside('/home/u/Dhara', 'home/u/Dhara/a.mkv'), isFalse);
    });
  });

  group('downloadPath', () {
    String path(String folder, String name) =>
        downloadPath(r'D:\Downloads\Dhara', folder, name, separator: r'\');

    test('joins the three', () {
      expect(path('The Bay', 'a.mkv'), r'D:\Downloads\Dhara\The Bay\a.mkv');
      expect(
        downloadPath('/home/u/Dhara/', 'The Bay', 'a.mkv', separator: '/'),
        '/home/u/Dhara/The Bay/a.mkv',
      );
      expect(
        path('The Bay', 'a.mkv$partSuffix'),
        r'D:\Downloads\Dhara\The Bay\a.mkv.part',
      );
    });

    test('refuses a part that was not made safe', () {
      for (final (folder, name) in const [
        ('..', 'a.mkv'),
        ('The Bay', r'..\a.mkv'),
        ('The Bay', 'x/a.mkv'),
        (r'a\b', 'a.mkv'),
        ('', 'a.mkv'),
        ('The Bay', ''),
        ('The Bay', 'a.mkv.'),
        ('The Bay', 'CON'),
        ('The Bay ', 'a.mkv'),
      ]) {
        expect(
          () => path(folder, name),
          throwsArgumentError,
          reason: '$folder | $name',
        );
      }
    });

    test('what the other functions make is always taken', () {
      for (final title in const ['Face/Off', '..', 'CON', r'a\..\b', ' x. ']) {
        for (final file in const [
          r'..\..\x.mkv',
          'CON.mkv',
          '.mkv',
          'a:b.MP4',
        ]) {
          final made = path(titleFolderName(title), savedVideoName(file)!);
          expect(liesInside(r'D:\Downloads\Dhara', made), isTrue);
        }
      }
    });
  });
}
