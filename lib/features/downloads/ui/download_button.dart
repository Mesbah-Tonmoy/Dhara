import 'dart:async';

import 'package:dhara/features/downloads/download_controller.dart';
import 'package:dhara/features/downloads/download_names.dart';
import 'package:dhara/features/downloads/download_store.dart';
import 'package:dhara/features/downloads/download_words.dart';
import 'package:dhara/features/metadata/metadata_store.dart';
import 'package:dhara/features/playback/play.dart';
import 'package:dhara/shell/shell_controller.dart';
import 'package:dhara/widgets/buttons.dart';
import 'package:dhara/widgets/icons.dart';
import 'package:dhara/widgets/toast.dart';
import 'package:flutter/material.dart';

/// Whether [copy] can be saved to the disk: a film or an episode (not a
/// trailer or a sample) at an address the app may ask, whose name on its
/// server is a video's.
bool canDownloadCopy(TitleCopy copy) =>
    copy.extra == null &&
    (copy.url.isScheme('http') || copy.url.isScheme('https')) &&
    copy.url.host.isNotEmpty &&
    copy.url.userInfo.isEmpty &&
    savedVideoName(copy.name) != null;

/// What the queue is asked for [copy] of the title called [title]. Its
/// subtitle files are looked up in the library when it is added.
DownloadRequest downloadRequestFor(String title, TitleCopy copy, {int? year}) =>
    DownloadRequest(
      url: '${copy.url}',
      serverName: copy.name,
      title: title,
      year: year,
      label: playLabel(title, copy, year: year),
      season: copy.season,
      episode: copy.episode,
      height: copy.height,
      size: copy.size,
    );

/// The button that saves a video to the disk, and says where that stands
/// once it was asked for: "Download", then "Downloading 42%", "Paused",
/// "Download failed" or "Downloaded".
///
/// A click downloads [copy]. If [copy] or one of [sameVideo] (other copies
/// of the same film or episode) is in the downloads already, the button
/// speaks of that one and a click leads to the Downloads page instead:
/// the same video is not saved twice by accident. Where the page cannot be
/// opened from (a sheet above the shell), a message says where it stands.
///
/// [compact] is an icon only, for a line of a list. Nothing is drawn if
/// the app has no downloads, or [copy] cannot be saved.
class DownloadButton extends StatelessWidget {
  const DownloadButton({
    super.key,
    required this.title,
    required this.copy,
    this.year,
    this.sameVideo = const [],
    this.compact = false,
  });

  /// The name of the film or show.
  final String title;
  final int? year;
  final TitleCopy copy;
  final List<TitleCopy> sameVideo;
  final bool compact;

  Future<void> _add(BuildContext context, DownloadController downloads) async {
    final request = downloadRequestFor(title, copy, year: year);
    final (download, problem) = await downloads.add(
      request,
      fileId: copy.fileId,
    );
    if (!context.mounted) return;
    if (download == null) {
      ToastHost.show(
        context,
        problem?.message ?? DownloadProblem.noLibrary.message,
      );
    } else {
      ToastHost.show(context, 'is being downloaded.', lead: request.label);
    }
  }

  void _show(BuildContext context, Download download, String status) {
    final shell = ShellScope.maybeRead(context);
    if (shell != null) {
      shell.open(ShellDestination.downloads);
    } else {
      ToastHost.show(context, status, lead: download.label);
    }
  }

  @override
  Widget build(BuildContext context) {
    final downloads = DownloadsScope.maybeOf(context);
    if (downloads == null) return const SizedBox.shrink();

    Download? known;
    for (final each in [copy, ...sameVideo]) {
      known = downloads.byUrl('${each.url}');
      if (known != null) break;
    }
    if (known == null && !canDownloadCopy(copy)) {
      return const SizedBox.shrink();
    }

    final activity = known == null ? null : downloads.activityOf(known.id);
    final label = downloadButtonLabel(known, activity: activity);
    final icon = switch (known?.state) {
      DownloadState.done => DharaIcons.check,
      DownloadState.paused => DharaIcons.pause,
      DownloadState.failed => DharaIcons.info,
      _ => DharaIcons.download,
    };
    final found = known;
    final onPressed = found == null
        ? () => unawaited(_add(context, downloads))
        : () =>
              _show(context, found, downloadStatus(found, activity: activity));
    if (compact) {
      return DharaIconButton(icon: icon, label: label, onPressed: onPressed);
    }
    return DharaButton(
      label: label,
      icon: icon,
      on: found?.state == DownloadState.done,
      onPressed: onPressed,
    );
  }
}
