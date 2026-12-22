import 'dart:io';

import 'package:dhara/core/file_head.dart';
import 'package:dhara/features/downloads/download_names.dart';
import 'package:dhara/features/downloads/video_signature.dart';
import 'package:dhara/features/indexer/media_files.dart';
import 'package:dhara/features/player/subtitle_file.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

/// A file of the downloads folder that [checkSavedVideo] found to be a
/// video.
///
/// Only that check makes one, so whatever takes a [SavedVideo] cannot be
/// handed a path that was not looked at (BRIEF section 7, Player).
class SavedVideo {
  const SavedVideo._(this.path, this.container);

  /// For tests of what takes a saved video.
  @visibleForTesting
  const SavedVideo.forTest(this.path, this.container);

  /// Its whole path, as the player is given it: a path, never an address.
  final String path;

  /// What its first bytes say it is. The player reads it as that and as
  /// nothing else (see [VideoContainer.mpvOptions]).
  final VideoContainer container;
}

/// Why a file is not played from the disk.
enum SavedVideoProblem {
  /// It is not there any more (moved, deleted, the drive unplugged).
  gone('The saved file is not there any more.'),

  /// It does not lie in the downloads folder it was saved to, or what
  /// lies there is a link to somewhere else.
  outside('The saved file is not where Dhara saved it.'),

  /// It is not a file, or its name is not a video's.
  notAVideoFile('The saved file is not a video file.'),

  /// It does not start as a video does: a list, a text, an archive.
  notAVideo('What was saved is not a video.'),
  unreadable('The saved file could not be read.');

  const SavedVideoProblem(this.message);

  /// Plain English, safe to show.
  final String message;
}

/// Thrown by [checkSavedVideo].
class SavedVideoError implements Exception {
  const SavedVideoError(this.problem);

  final SavedVideoProblem problem;

  @override
  String toString() => 'SavedVideoError(${problem.name})';
}

/// Looks at the file at [path] before the player is given it, and returns
/// it as a [SavedVideo]; throws a [SavedVideoError] otherwise.
///
/// It must lie inside [folder] (the downloads folder it was saved to),
/// also once every link on the way is followed; be a file and no link;
/// have a name with an extension of the video whitelist; and start as a
/// video file does ([videoContainerOf]).
///
/// The file is only read here. It is never started, and never opened with
/// another program.
Future<SavedVideo> checkSavedVideo(
  String path, {
  required String folder,
}) async {
  if (!liesInside(folder, path)) {
    throw const SavedVideoError(SavedVideoProblem.outside);
  }
  final name = path.split(RegExp(r'[\\/]')).last;
  if (mediaKindOf(name) != MediaKind.video) {
    throw const SavedVideoError(SavedVideoProblem.notAVideoFile);
  }

  final List<int> head;
  try {
    switch (await FileSystemEntity.type(path, followLinks: false)) {
      case FileSystemEntityType.notFound:
        throw const SavedVideoError(SavedVideoProblem.gone);
      case FileSystemEntityType.file:
        break;
      case FileSystemEntityType.link:
        throw const SavedVideoError(SavedVideoProblem.outside);
      default:
        throw const SavedVideoError(SavedVideoProblem.notAVideoFile);
    }
    // A folder on the way may be a link that leads elsewhere.
    final realFolder = await Directory(folder).resolveSymbolicLinks();
    final realPath = await File(path).resolveSymbolicLinks();
    if (!liesInside(realFolder, realPath)) {
      throw const SavedVideoError(SavedVideoProblem.outside);
    }
    head = await fileHead(File(path), videoSignatureBytes);
  } on FileSystemException {
    throw const SavedVideoError(SavedVideoProblem.unreadable);
  }

  final container = videoContainerOf(head);
  if (container == null) {
    throw const SavedVideoError(SavedVideoProblem.notAVideo);
  }
  return SavedVideo._(path, container);
}

/// A subtitle file of the downloads folder that [checkSavedSubtitle]
/// passed. Only that check makes one.
class SavedSubtitle {
  const SavedSubtitle._(this.path, this.name, this.kind);

  /// For tests of what takes a saved subtitle file.
  @visibleForTesting
  const SavedSubtitle.forTest(
    this.path,
    this.name, [
    this.kind = SubtitleKind.srt,
  ]);

  /// What it holds, which is what the player is told to read it as.
  final SubtitleKind kind;

  /// Its whole path, as the player is given it.
  final String path;

  /// Its name alone, to show.
  final String name;
}

/// Looks at the subtitle file at [path] that was saved beside a video,
/// before the player is given it; throws a [SavedVideoError] otherwise.
///
/// Like a video it must lie inside [folder], also once every link is
/// followed, and be a file and no link. Its name must have a subtitle's
/// extension, and it must be neither empty nor larger than
/// [maxSubtitleFileBytes] (the limit a download of one has, too). And it
/// must start as a subtitle file does ([subtitleKindOf]): a server can
/// send anything under a subtitle's name, and the player would follow a
/// list. It is told to read the file as the kind found here.
Future<SavedSubtitle> checkSavedSubtitle(
  String path, {
  required String folder,
}) async {
  if (!liesInside(folder, path)) {
    throw const SavedVideoError(SavedVideoProblem.outside);
  }
  final name = path.split(RegExp(r'[\\/]')).last;
  if (mediaKindOf(name) != MediaKind.subtitle) {
    throw const SavedVideoError(SavedVideoProblem.notAVideoFile);
  }
  try {
    switch (await FileSystemEntity.type(path, followLinks: false)) {
      case FileSystemEntityType.notFound:
        throw const SavedVideoError(SavedVideoProblem.gone);
      case FileSystemEntityType.file:
        break;
      case FileSystemEntityType.link:
        throw const SavedVideoError(SavedVideoProblem.outside);
      default:
        throw const SavedVideoError(SavedVideoProblem.notAVideoFile);
    }
    final realFolder = await Directory(folder).resolveSymbolicLinks();
    final realPath = await File(path).resolveSymbolicLinks();
    if (!liesInside(realFolder, realPath)) {
      throw const SavedVideoError(SavedVideoProblem.outside);
    }
    final size = await File(path).length();
    if (size == 0 || size > maxSubtitleFileBytes) {
      throw const SavedVideoError(SavedVideoProblem.unreadable);
    }
    final kind = subtitleKindOf(await fileHead(File(path), subtitleHeadBytes));
    if (kind == null) {
      throw const SavedVideoError(SavedVideoProblem.unreadable);
    }
    return SavedSubtitle._(path, name, kind);
  } on FileSystemException {
    throw const SavedVideoError(SavedVideoProblem.unreadable);
  }
}
