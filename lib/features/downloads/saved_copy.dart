import 'package:dhara/features/downloads/download_store.dart';
import 'package:dhara/features/downloads/saved_video.dart';

/// A video of the player's queue that lies on the disk, whole and looked
/// at: what the player opens in place of an address.
class SavedCopy {
  const SavedCopy({
    required this.url,
    required this.video,
    this.subtitles = const [],
  });

  /// The video's address in the library. Its position and its place in
  /// the history stay with this address, as when it is played from its
  /// server.
  final Uri url;

  /// The file, as [checkSavedVideo] found it.
  final SavedVideo video;

  /// The subtitle files that were saved with it and are still there.
  final List<SavedSubtitle> subtitles;
}

/// What looking for the saved copy of a video found: the copy, or, where
/// the video was saved but its file cannot be played, why not.
typedef SavedCopyResult = ({SavedCopy? copy, SavedVideoProblem? problem});

/// Looks for a saved copy of the video that can be played from [urls]
/// (the addresses of its copies, in the order to take them), asking
/// [byUrl] for the download of an address.
///
/// Only a download that is whole counts, and its file only once
/// [checkSavedVideo] has passed it: in the folder it was saved to, a
/// regular file with a video's name that starts as a video file does. Its
/// subtitle files are checked the same way ([checkSavedSubtitle]); one
/// that fails is left out. Never throws.
Future<SavedCopyResult> savedCopyOf(
  Iterable<Uri> urls,
  Download? Function(String url) byUrl,
) async {
  SavedVideoProblem? problem;
  for (final url in urls) {
    final download = byUrl('$url');
    if (download == null || download.state != DownloadState.done) continue;
    try {
      final video = await checkSavedVideo(
        download.localPath,
        folder: download.root,
      );
      return (
        copy: SavedCopy(
          url: url,
          video: video,
          subtitles: await _subtitlesOf(download),
        ),
        problem: null,
      );
    } on SavedVideoError catch (error) {
      problem ??= error.problem;
    } on ArgumentError {
      // Names in the database that make no path inside the folder.
      problem ??= SavedVideoProblem.outside;
    }
  }
  return (copy: null, problem: problem);
}

/// The language a subtitle file's name gives it: "en" of "film.en.srt",
/// "ben" of "Film.BEN.ass", `null` of "film.srt" and of "film.forced.srt".
String? subtitleLanguageOf(String name) {
  final parts = name.split('.');
  if (parts.length < 3) return null;
  final tag = parts[parts.length - 2].toLowerCase();
  return _languageTag.hasMatch(tag) ? tag : null;
}

final _languageTag = RegExp(r'^[a-z]{2,3}$');

/// Which of the subtitle files called [names] a saved video starts with,
/// where the user wants subtitles in one of the languages [wanted] (the
/// codes of the setting; none means off) and the video brings none of its
/// own: the first whose name gives it such a language, or else the first
/// whose name gives it none (a single "film.srt" beside a film is what
/// its server meant to be shown). `null`: none of them.
int? subtitleToStartWith(List<String> names, List<String> wanted) {
  if (wanted.isEmpty) return null;
  int? untagged;
  for (final (index, name) in names.indexed) {
    final language = subtitleLanguageOf(name);
    if (language == null) {
      untagged ??= index;
    } else if (wanted.contains(language)) {
      return index;
    }
  }
  return untagged;
}

Future<List<SavedSubtitle>> _subtitlesOf(Download download) async {
  final found = <SavedSubtitle>[];
  final separator = download.localSeparator;
  for (final subtitle in download.subtitles) {
    if (subtitle.state != DownloadSubtitleState.saved) continue;
    try {
      found.add(
        await checkSavedSubtitle(
          download.subtitlePath(subtitle, separator: separator),
          folder: download.root,
        ),
      );
    } on SavedVideoError {
      // Gone, or not what was saved: the video plays without it.
    } on ArgumentError {
      // No path is made of such a name.
    }
  }
  return found;
}
