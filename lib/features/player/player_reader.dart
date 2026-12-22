import 'dart:async';

import 'package:dhara/features/downloads/video_signature.dart';
import 'package:dhara/features/player/subtitle_file.dart';
import 'package:media_kit/media_kit.dart';

/// What the player reads the files it is given as.
///
/// mpv has one setting for this, and it holds for every file it opens: the
/// video and a subtitle file alike. Left to itself it goes by what a file
/// holds and tries its readers one after the other, and some of them read
/// lists: a text that is one of mpv's edit lists is followed to whatever
/// it names, another file of this PC or an address on any host, also when
/// it is given as a subtitle file under a subtitle's name (seen with the
/// libmpv the app ships). So a file of this PC is looked at by the app
/// first, and the player is then told to read it as the one kind of file
/// it is.
///
/// Because the setting is one for all, every change of it waits here for
/// the one before: a subtitle file is never added while the reader of the
/// next video is being set, nor the other way round.
class PlayerReader {
  PlayerReader(this._player);

  final Player _player;
  Map<String, String> _video = anyContainerMpvOptions;
  Future<void> _turn = Future.value();

  /// Whether videos are read as whatever the player finds them to be (an
  /// address on a server), not as the container of a saved file.
  bool get readsAnyVideo => identical(_video, anyContainerMpvOptions);

  /// Sets what the next video is read as, and reads it back. Returns
  /// whether the player is set so now: a saved file is not opened
  /// otherwise.
  Future<bool> readVideosAs(Map<String, String> options) => _inTurn(() async {
    final native = _player.platform;
    if (native is! NativePlayer) return false;
    if (!await _set(native, options)) return false;
    _video = options;
    return true;
  });

  /// Gives the player the subtitle file at [path], which was looked at
  /// and found to be of [kind], to be read as that and as nothing else.
  ///
  /// Returns whether it was added. It is not when [stillWanted] says so
  /// once its turn has come (another video was opened meanwhile), or when
  /// the player could not be set to read it so.
  Future<bool> addSubtitleFile(
    String path,
    SubtitleKind kind, {
    required String title,
    String? language,
    bool select = true,
    bool Function()? stillWanted,
  }) => _inTurn(() async {
    final native = _player.platform;
    if (native is! NativePlayer) return false;
    if (stillWanted != null && !stillWanted()) return false;
    try {
      if (!await _set(native, kind.mpvOptions)) return false;
      await native.command([
        'sub-add',
        path,
        select ? 'select' : 'auto',
        title,
        ?language,
      ]);
      return true;
    } finally {
      // Back to what the video is read as: the player may open it anew.
      await _set(native, {..._video, 'sub-demuxer': ''});
    }
  });

  static Future<bool> _set(
    NativePlayer native,
    Map<String, String> options,
  ) async {
    for (final option in options.entries) {
      await native.setProperty(option.key, option.value);
    }
    for (final option in options.entries) {
      if (await native.getProperty(option.key) != option.value) return false;
    }
    return true;
  }

  Future<T> _inTurn<T>(Future<T> Function() work) {
    final done = Completer<void>();
    final before = _turn;
    _turn = done.future;
    return before.then((_) => work()).whenComplete(done.complete);
  }
}
