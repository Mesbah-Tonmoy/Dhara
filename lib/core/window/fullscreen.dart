import 'package:media_kit_video/media_kit_video.dart';

/// Switches the app window in or out of fullscreen.
///
/// Uses the native window helper that already ships with media_kit_video, so
/// no window plugin is needed for it.
Future<void> setWindowFullscreen(bool fullscreen) {
  return fullscreen
      ? defaultEnterNativeFullscreen()
      : defaultExitNativeFullscreen();
}
