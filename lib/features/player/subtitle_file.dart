import 'dart:io';

import 'package:dhara/core/file_head.dart';

/// Extensions accepted for an external subtitle file the user picks.
const subtitleFileExtensions = <String>['srt', 'ass', 'ssa', 'vtt'];

/// Subtitle files are small text files; anything bigger is refused before it
/// reaches the player.
const maxSubtitleFileBytes = 20 * 1024 * 1024;

/// The kinds of subtitle file the player is given, each with the one
/// reader of FFmpeg's that is to read it.
///
/// Left to itself the player goes by what a file holds, not by its name:
/// a text saved as "film.en.srt" that is one of mpv's edit lists makes it
/// open whatever the list names, another file of this PC or an address on
/// any host (seen with the libmpv the app ships). So a subtitle file is
/// looked at first ([subtitleKindOf]), and the player is then told to
/// read it as that kind and as nothing else ([mpvOptions]): a reader of
/// subtitles follows no list.
enum SubtitleKind {
  /// SubRip.
  srt('srt'),

  /// Advanced SubStation Alpha, and SubStation Alpha before it.
  ass('ass'),
  webVtt('webvtt');

  const SubtitleKind(this.lavfFormat);

  /// mpv's `demuxer-lavf-format`: which of FFmpeg's readers.
  final String lavfFormat;

  /// What the player is set to while it is given a file of this kind.
  /// `sub-demuxer` keeps mpv's own readers of lists from having a look
  /// first.
  Map<String, String> get mpvOptions => {
    'sub-demuxer': 'lavf',
    'demuxer-lavf-format': lavfFormat,
  };
}

/// How many bytes from the start of a file [subtitleKindOf] wants to see.
const subtitleHeadBytes = 4096;

/// The kind of subtitle file that starts with [head], or `null` if it does
/// not start as one does: a list, another text, an archive.
///
/// What a file must start with, after empty lines:
/// - WebVTT: the line `WEBVTT`.
/// - (Advanced) SubStation Alpha: a section heading such as
///   `[Script Info]`, after comment lines if there are any.
/// - SubRip: a line of times (`00:00:01,000 --> 00:00:02,000`), after the
///   number of the first subtitle if it has one.
SubtitleKind? subtitleKindOf(List<int> head) {
  final lines = [
    for (final line in _textOf(head).split(_lineBreak))
      if (line.trim().isNotEmpty) line.trim(),
  ];
  if (lines.isEmpty) return null;
  final first = lines.first;

  if (first == 'WEBVTT' ||
      first.startsWith('WEBVTT ') ||
      first.startsWith('WEBVTT\t')) {
    return SubtitleKind.webVtt;
  }
  final heading = lines.firstWhere(
    (line) => !line.startsWith(';') && !line.startsWith('!:'),
    orElse: () => '',
  );
  if (_assHeadings.contains(heading.toLowerCase())) return SubtitleKind.ass;
  if (_srtTimes.hasMatch(first)) return SubtitleKind.srt;
  if (_digits.hasMatch(first) &&
      lines.length > 1 &&
      _srtTimes.hasMatch(lines[1])) {
    return SubtitleKind.srt;
  }
  return null;
}

final _lineBreak = RegExp(r'\r\n|\r|\n');
final _digits = RegExp(r'^\d{1,9}$');
final _srtTimes = RegExp(
  r'^\d{1,3}:\d{1,2}:\d{1,2}[,.:]\d{1,3}\s*-->\s*\d{1,3}:\d{1,2}:\d{1,2}',
);
const _assHeadings = {
  '[script info]',
  '[v4 styles]',
  '[v4+ styles]',
  '[events]',
};

/// The text [head] holds, as far as its lines of plain letters, digits and
/// signs go: those are all that is looked at, and every encoding in use
/// for subtitles but UTF-16 writes them as one byte each.
String _textOf(List<int> head) {
  if (head.length >= 2) {
    final littleEndian = head[0] == 0xFF && head[1] == 0xFE;
    if (littleEndian || (head[0] == 0xFE && head[1] == 0xFF)) {
      return String.fromCharCodes([
        for (var i = 2; i + 1 < head.length; i += 2)
          littleEndian
              ? head[i] | head[i + 1] << 8
              : head[i] << 8 | head[i + 1],
      ]);
    }
  }
  final hasUtf8Mark =
      head.length >= 3 && head[0] == 0xEF && head[1] == 0xBB && head[2] == 0xBF;
  return String.fromCharCodes(hasUtf8Mark ? head.sublist(3) : head);
}

/// A subtitle file that passed [checkSubtitleFile].
class SubtitleFile {
  const SubtitleFile({
    required this.path,
    required this.name,
    required this.kind,
  });

  /// Absolute path handed to the player.
  final String path;

  /// File name only, for display.
  final String name;

  /// What it holds, which is what the player is told to read it as.
  final SubtitleKind kind;
}

/// Thrown by [checkSubtitleFile]; [message] is safe to show to the user.
class SubtitleFileError implements Exception {
  const SubtitleFileError(this.message);

  final String message;

  @override
  String toString() => 'SubtitleFileError($message)';
}

/// Validates a user-picked subtitle file: whitelisted extension, an existing
/// regular file (not a folder, link target is resolved), a sane size, and
/// a start as a subtitle file has it ([subtitleKindOf]).
///
/// The file is only ever handed to the player as a subtitle; it is never
/// executed or opened by another program.
Future<SubtitleFile> checkSubtitleFile(String path) async {
  final name = path.split(RegExp(r'[\\/]')).last;
  final dot = name.lastIndexOf('.');
  final extension = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  if (!subtitleFileExtensions.contains(extension)) {
    throw const SubtitleFileError('Unsupported subtitle type');
  }

  final File file;
  final int size;
  final SubtitleKind? kind;
  try {
    final type = await FileSystemEntity.type(path);
    if (type != FileSystemEntityType.file) {
      throw const SubtitleFileError('Subtitle file not found');
    }
    file = File(path).absolute;
    size = await file.length();
    if (size == 0) throw const SubtitleFileError('Subtitle file is empty');
    if (size > maxSubtitleFileBytes) {
      throw const SubtitleFileError('Subtitle file is too large');
    }
    kind = subtitleKindOf(await fileHead(file, subtitleHeadBytes));
  } on FileSystemException {
    throw const SubtitleFileError('Subtitle file could not be read');
  }
  if (kind == null) {
    throw const SubtitleFileError('This is not a subtitle file');
  }
  return SubtitleFile(path: file.path, name: name, kind: kind);
}
