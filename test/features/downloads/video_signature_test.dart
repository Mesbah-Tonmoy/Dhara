import 'package:dhara/features/downloads/video_signature.dart';
import 'package:flutter_test/flutter_test.dart';

/// [start], filled up with [fill] to the length the check reads.
List<int> _head(List<int> start, {int fill = 0x55}) => [
  ...start,
  for (var index = start.length; index < videoSignatureBytes; index++) fill,
];

/// A transport stream: a sync byte every [length] bytes, from [first] on.
List<int> _packets(int first, int length) => [
  for (var index = 0; index < videoSignatureBytes; index++)
    index >= first && (index - first) % length == 0 ? 0x47 : 0xff,
];

void main() {
  group('videoContainerOf', () {
    test('knows each container by its first bytes', () {
      expect(
        videoContainerOf(_head(const [0x1a, 0x45, 0xdf, 0xa3, 0x9f])),
        VideoContainer.matroska,
      );
      for (final box in const [
        'ftyp',
        'moov',
        'mdat',
        'free',
        'skip',
        'wide',
      ]) {
        expect(
          videoContainerOf(_head([0, 0, 0, 0x18, ...box.codeUnits])),
          VideoContainer.mp4,
          reason: box,
        );
      }
      expect(
        videoContainerOf(
          _head([...'RIFF'.codeUnits, 1, 2, 3, 4, ...'AVI LIST'.codeUnits]),
        ),
        VideoContainer.avi,
      );
      expect(
        videoContainerOf(
          _head(const [
            0x30, 0x26, 0xb2, 0x75, 0x8e, 0x66, 0xcf, 0x11, //
            0xa6, 0xd9, 0x00, 0xaa, 0x00, 0x62, 0xce, 0x6c,
          ]),
        ),
        VideoContainer.asf,
      );
      expect(
        videoContainerOf(_head([...'FLV'.codeUnits, 1, 5])),
        VideoContainer.flv,
      );
      expect(
        videoContainerOf(_head(const [0, 0, 1, 0xba, 0x44])),
        VideoContainer.mpegPs,
      );
      expect(
        videoContainerOf(_head(const [0, 0, 1, 0xb3, 0x50])),
        VideoContainer.mpegVideo,
      );
      expect(videoContainerOf(_packets(0, 188)), VideoContainer.mpegTs);
      expect(videoContainerOf(_packets(0, 204)), VideoContainer.mpegTs);
      expect(videoContainerOf(_packets(4, 192)), VideoContainer.mpegTs);
    });

    test('a list, a text or an archive is no video', () {
      for (final text in const [
        '#EXTM3U\nC:\\Users\\someone\\private.mkv\n',
        '# mpv EDL v0\nC:\\Users\\someone\\private.mkv\n',
        'REM free\nFILE "C:\\x.mkv" WAVE\nTRACK 01 AUDIO\n',
        'FILE "C:\\x.mkv" WAVE\n',
        '[playlist]\nFile1=http://elsewhere/x.mkv\n',
        'ffconcat version 1.0\nfile x.mkv\n',
        '<?xml version="1.0"?><MPD></MPD>',
        '<html><body>Sign in</body></html>',
        'http://elsewhere/x.mkv\n',
        'C:\\Users\\someone\\private.mkv\n',
        '',
        'G',
      ]) {
        expect(
          videoContainerOf(_head(text.codeUnits, fill: 0x0a)),
          isNull,
          reason: text,
        );
        expect(videoContainerOf(text.codeUnits), isNull, reason: text);
      }
      for (final start in const [
        [0x50, 0x4b, 0x03, 0x04], // zip
        [0x52, 0x61, 0x72, 0x21, 0x1a, 0x07], // rar
        [0x37, 0x7a, 0xbc, 0xaf, 0x27, 0x1c], // 7z
        [0x1f, 0x8b, 0x08], // gzip
        [0x4d, 0x5a, 0x90, 0x00], // a Windows program
        [0xef, 0xbb, 0xbf, 0x23, 0x45, 0x58, 0x54], // a byte order mark, "#EXT"
        [0xff, 0xd8, 0xff, 0xe0], // a JPEG
      ]) {
        expect(videoContainerOf(_head(start)), isNull, reason: '$start');
      }
    });

    test('a box is told by a length that no text starts with', () {
      // How a cue sheet can begin: its bytes 4 to 7 read "free".
      expect(videoContainerOf(_head('REM free'.codeUnits)), isNull);
      expect(videoContainerOf(_head('abcdftypisom'.codeUnits)), isNull);
      expect(videoContainerOf(_head('    moov'.codeUnits)), isNull);
    });

    test('a signature counts at its own place only', () {
      // After something else, which could be the start of a list.
      expect(
        videoContainerOf(_head(const [0x0a, 0x1a, 0x45, 0xdf, 0xa3])),
        isNull,
      );
      expect(
        videoContainerOf(_head([0x23, ...'RIFFxxxxAVI '.codeUnits])),
        isNull,
      );
      expect(videoContainerOf(_head('RIFFxxxxWAVE'.codeUnits)), isNull);
      // Sync bytes that do not come at a packet's distance.
      expect(videoContainerOf(_packets(1, 188)), isNull);
      expect(videoContainerOf(_packets(0, 100)), isNull);
      expect(videoContainerOf(_head(const [0x47])), isNull);
    });

    test('too few bytes tell nothing, and do not trip it', () {
      expect(videoContainerOf(const []), isNull);
      expect(videoContainerOf(const [0x1a, 0x45, 0xdf]), isNull);
      expect(videoContainerOf(const [0, 0, 0, 0x18, 0x66, 0x74]), isNull);
      expect(videoContainerOf(_packets(0, 188).sublist(0, 376)), isNull);
      // The whole signature and not a byte more.
      expect(
        videoContainerOf(const [0x1a, 0x45, 0xdf, 0xa3]),
        VideoContainer.matroska,
      );
    });
  });

  group('what the player is told', () {
    test('every container names one reader, FFmpeg\'s with its format', () {
      for (final container in VideoContainer.values) {
        final options = container.mpvOptions;
        expect(options.keys, ['demuxer', 'demuxer-lavf-format']);
        expect(options['demuxer'], isIn(['mkv', 'lavf']), reason: '$container');
        // Left to choose, FFmpeg has readers of lists too.
        expect(
          options['demuxer-lavf-format'],
          options['demuxer'] == 'lavf' ? isNotEmpty : isEmpty,
          reason: '$container',
        );
        // None of mpv's own readers of lists, by any name.
        expect(
          options.values,
          everyElement(
            isNot(
              isIn([
                'playlist', 'edl', 'cue', 'libarchive', 'hls', 'concat', //
                'dash', 'mf', 'disc',
              ]),
            ),
          ),
        );
      }
    });

    test('anything else is left to the player again, option for option', () {
      expect(
        anyContainerMpvOptions.keys,
        VideoContainer.matroska.mpvOptions.keys,
      );
      expect(anyContainerMpvOptions.values, everyElement(isEmpty));
    });
  });
}
