import 'package:dhara/features/indexer/media_files.dart';
import 'package:dhara/features/player/subtitle_file.dart';

/// What a file of a download is called on the disk (BRIEF section 7,
/// Files). A name on a server, and the name of a title, are text somebody
/// else wrote: nothing of them reaches a path but through here.
///
/// Everything in this file works on text alone; it opens nothing.

/// How long the name of a title's folder, and a file's name without its
/// extension, may be (in UTF-16 units). With both at their longest a path
/// stays under what Windows takes without further ado, in a downloads
/// folder of ordinary depth.
const maxFolderNameLength = 80;
const maxFileStemLength = 120;

/// What a download is called while it is being fetched: its name with this
/// at the end, so that nothing takes half a file for a video.
const partSuffix = '.part';

/// Names Windows keeps for devices, whatever follows their first dot.
final _deviceName = RegExp(
  r'^(con|prn|aux|nul|com[0-9]|lpt[0-9]|conin\$|conout\$)$',
  caseSensitive: false,
);

/// Characters a file name may not hold on Windows, and the two that part a
/// path on any system.
const _forbidden = r'<>:"/\|?*';

/// Whether the UTF-16 unit [unit] is one that cannot be seen: a control
/// character, or one of the marks that change the direction text is shown
/// in (with which "exe.mkv" can be made to read another way).
bool _isHidden(int unit) =>
    unit < 0x20 ||
    (unit >= 0x7f && unit <= 0x9f) ||
    unit == 0xad ||
    unit == 0x61c ||
    (unit >= 0x200b && unit <= 0x200f) ||
    (unit >= 0x2028 && unit <= 0x202e) ||
    (unit >= 0x2060 && unit <= 0x206f) ||
    unit == 0xfeff ||
    (unit >= 0xfff9 && unit <= 0xfffb);

bool _isHighSurrogate(int unit) => unit >= 0xd800 && unit <= 0xdbff;
bool _isLowSurrogate(int unit) => unit >= 0xdc00 && unit <= 0xdfff;

/// [raw] as one safe part of a path, at most [maxLength] UTF-16 units
/// long, or `null` if nothing of it is left.
///
/// Taken out: what parts a path or is forbidden in a name, what cannot be
/// seen, halves of a character, and spaces and dots at either end (a name
/// of dots alone means another folder; Windows drops them at the end). A
/// name Windows keeps for a device gets a `_` in front.
String? safeNamePart(String raw, {required int maxLength}) {
  final units = <int>[];
  final source = raw.codeUnits;
  for (var index = 0; index < source.length; index++) {
    final unit = source[index];
    if (_isHighSurrogate(unit)) {
      // Kept only together with its other half.
      if (index + 1 < source.length && _isLowSurrogate(source[index + 1])) {
        units
          ..add(unit)
          ..add(source[index + 1]);
        index++;
      }
      continue;
    }
    if (_isLowSurrogate(unit) || _isHidden(unit)) continue;
    units.add(_forbidden.codeUnits.contains(unit) ? 0x20 : unit);
  }

  var name = _trimmed(
    String.fromCharCodes(units).replaceAll(RegExp(r'\s+'), ' '),
  );
  if (name.length > maxLength) {
    var end = maxLength;
    // Not through the middle of a character.
    if (_isHighSurrogate(name.codeUnitAt(end - 1))) end--;
    name = _trimmed(name.substring(0, end));
  }
  if (name.isEmpty) return null;
  final dot = name.indexOf('.');
  if (_deviceName.hasMatch(dot < 0 ? name : name.substring(0, dot).trim())) {
    name = '_$name';
  }
  return name;
}

/// Without the spaces and dots at its ends.
String _trimmed(String name) {
  var start = 0;
  var end = name.length;
  bool drops(int unit) => unit == 0x20 || unit == 0x2e;
  while (start < end && drops(name.codeUnitAt(start))) {
    start++;
  }
  while (end > start && drops(name.codeUnitAt(end - 1))) {
    end--;
  }
  return name.substring(start, end);
}

/// The extension of [name] in lower case, without its dot; empty if it has
/// none.
String _extensionOf(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

/// What follows the last `/` or `\` of [name]: a server's name for a file
/// may come with the folders it lies in.
String _lastPart(String name) => name.split(RegExp(r'[\\/]')).last;

String? _savedName(String serverName, Iterable<String> extensions) {
  final name = _lastPart(serverName);
  final extension = _extensionOf(name);
  if (!extensions.contains(extension)) return null;
  final stem = safeNamePart(
    name.substring(0, name.length - extension.length - 1),
    maxLength: maxFileStemLength,
  );
  return '${stem ?? 'video'}.$extension';
}

/// The name a video is saved under, made from the name its server gives
/// it: that name made safe (see [safeNamePart]), with its extension in
/// lower case. `null` unless the extension is one of the video whitelist
/// ([videoFileExtensions]), so nothing but a video's name can come of it.
String? savedVideoName(String serverName) =>
    _savedName(serverName, videoFileExtensions);

/// The same for a subtitle file that belongs to a video
/// ([subtitleFileExtensions]).
String? savedSubtitleName(String serverName) =>
    _savedName(serverName, subtitleFileExtensions);

/// How long the part of a subtitle file's name may be that tells it from
/// the others of its video ("en", "eng.forced").
const maxSubtitleTagLength = 40;

/// The name a subtitle file is saved under beside its video, which is
/// saved as [videoName] (a name from [savedVideoName]): the video's name
/// with what the server's name for the subtitle file adds to its name for
/// the video. Beside "Film.mkv", "film.en.srt" on the server is
/// "Film.en.srt" on the disk. A subtitle file with a name of its own keeps
/// that as the addition. `null` unless the extension is a subtitle's
/// ([subtitleFileExtensions]).
String? subtitleNameBeside(
  String videoName, {
  required String serverVideo,
  required String serverSubtitle,
}) {
  final subtitle = _lastPart(serverSubtitle);
  final extension = _extensionOf(subtitle);
  if (!subtitleFileExtensions.contains(extension)) return null;
  String stemOf(String name) {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? name : name.substring(0, dot);
  }

  final own = stemOf(subtitle);
  final video = stemOf(_lastPart(serverVideo));
  final added = own.toLowerCase().startsWith(video.toLowerCase())
      ? own.substring(video.length)
      : own;
  final tag = safeNamePart(added, maxLength: maxSubtitleTagLength);
  final stem = stemOf(videoName);
  return tag == null ? '$stem.$extension' : '$stem.$tag.$extension';
}

/// The folder the videos of one title are saved in, inside the downloads
/// folder: "Vivarium (2019)", "The Bay". [title] is text of a file name or
/// of a metadata provider.
String titleFolderName(String title, {int? year}) {
  final suffix = year == null ? '' : ' ($year)';
  final name = safeNamePart(
    title,
    maxLength: maxFolderNameLength - suffix.length,
  );
  return '${name ?? 'Untitled'}$suffix';
}

/// [name] with a number before its extension, for the second file of that
/// name in a folder: "Film.mkv" becomes "Film (2).mkv".
String numberedName(String name, int number) {
  final dot = name.lastIndexOf('.');
  return dot <= 0
      ? '$name ($number)'
      : '${name.substring(0, dot)} ($number)${name.substring(dot)}';
}

/// The parts of [path], with `/` and `\` both taken as what parts them.
List<String> _parts(String path) => [
  for (final part in path.split(RegExp(r'[\\/]+')))
    if (part.isNotEmpty) part,
];

/// Whether [path] lies inside the folder [root], going by the two as text:
/// it starts with every part of [root], goes at least one part further,
/// and no part of it leads out again (`..`) or stands still (`.`).
///
/// The parts are compared without regard to case, as Windows does. This
/// does not look at the disk; a link inside [root] is the business of
/// whoever opens the file.
bool liesInside(String root, String path) {
  final rootParts = _parts(root);
  final parts = _parts(path);
  if (rootParts.isEmpty || parts.length <= rootParts.length) return false;
  // "C:\a" and "\a" are not the same place.
  if (_startsAtRoot(root) != _startsAtRoot(path)) return false;
  for (final (index, part) in parts.indexed) {
    if (part == '.' || part == '..') return false;
    if (index < rootParts.length &&
        part.toLowerCase() != rootParts[index].toLowerCase()) {
      return false;
    }
  }
  return true;
}

bool _startsAtRoot(String path) => path.startsWith(RegExp(r'[\\/]'));

/// The path of the file called [name] in the folder called [folder] of the
/// downloads folder [root], with the system's [separator] between them.
///
/// [folder] and [name] must be names this file made ([titleFolderName],
/// [savedVideoName], [subtitleNameBeside], [numberedName]); the result is
/// checked all the same, and an [ArgumentError] says that it would not
/// lie inside [root].
String downloadPath(
  String root,
  String folder,
  String name, {
  required String separator,
}) {
  final base = root.endsWith('/') || root.endsWith(r'\')
      ? root.substring(0, root.length - 1)
      : root;
  final path = '$base$separator$folder$separator$name';
  final safe =
      safeNamePart(folder, maxLength: folder.length) == folder &&
      safeNamePart(name, maxLength: name.length) == name &&
      liesInside(root, path) &&
      _parts(path).length == _parts(root).length + 2;
  if (!safe) {
    throw ArgumentError('not a path inside the downloads folder');
  }
  return path;
}
