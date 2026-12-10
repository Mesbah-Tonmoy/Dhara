import 'dart:async';

import 'package:dhara/core/net/media_url.dart';
import 'package:dhara/features/downloads/download_controller.dart';
import 'package:dhara/features/downloads/download_store.dart';
import 'package:dhara/features/downloads/download_words.dart';
import 'package:dhara/features/playback/play.dart';
import 'package:dhara/features/playback/smart_start.dart';
import 'package:dhara/features/sources/source_test_controller.dart';
import 'package:dhara/shell/page_bleed.dart';
import 'package:dhara/theme/tokens.dart';
import 'package:dhara/widgets/buttons.dart';
import 'package:dhara/widgets/icons.dart';
import 'package:dhara/widgets/page_parts.dart';
import 'package:dhara/widgets/surfaces.dart';
import 'package:dhara/widgets/toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Takes [download] out and removes its files, once the user said so.
/// Returns whether it was taken out.
Future<bool> removeDownloadAfterAsking(
  BuildContext context,
  Download download,
) async {
  final downloads = DownloadsScope.read(context);
  if (downloads == null) return false;
  final whole = download.state == DownloadState.done;
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(whole ? 'Remove this download?' : 'Cancel this download?'),
      content: Text(
        whole
            ? 'The saved video and its subtitle files are deleted from the '
                  'disk. It can still be watched from its server.'
            : 'What was fetched of it so far is deleted from the disk.',
      ),
      actions: [
        DharaButton(
          key: const Key('download-remove-cancel'),
          label: 'Keep it',
          small: true,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        DharaButton(
          key: const Key('download-remove-confirm'),
          label: whole ? 'Remove' : 'Cancel download',
          small: true,
          danger: true,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    ),
  );
  if (sure != true) return false;
  await downloads.remove(download.id);
  if (context.mounted) {
    ToastHost.show(
      context,
      whole ? 'Removed from the disk.' : 'Download cancelled.',
      lead: download.label,
    );
  }
  return true;
}

/// The Downloads page: the videos that are on their way to the disk, each
/// with how far it is and what can be done about it, and below them the
/// ones that are saved.
///
/// Names and messages come from servers and are drawn as plain text.
class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final downloads = DownloadsScope.maybeOf(context);
    final sources = SourcesScope.of(context).store.sources;
    const sides = EdgeInsets.only(
      left: PageInsets.contentLeft,
      right: DharaLayout.pageRight,
    );
    final all = downloads?.downloads ?? const <Download>[];
    final onTheWay = [
      for (final download in all)
        if (download.state != DownloadState.done) download,
    ];
    // The one saved last first.
    final saved = [
      for (final download in all)
        if (download.state == DownloadState.done) download,
    ]..sort((a, b) => (b.doneAt ?? b.addedAt).compareTo(a.doneAt ?? a.addedAt));
    final folder = downloads?.folder;

    final lines = <Object>[
      if (onTheWay.isNotEmpty) 'On the way',
      ...onTheWay,
      if (saved.isNotEmpty) 'Saved',
      ...saved,
    ];

    return ColoredBox(
      key: const Key('downloads'),
      color: DharaColors.bg,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: sides.copyWith(top: 1.8 * rem, bottom: 1.4 * rem),
            sliver: SliverToBoxAdapter(
              child: PageHead(
                title: 'Downloads',
                subtitle: [
                  if (all.isEmpty)
                    'Videos saved to this PC, to watch without a connection.'
                  else ...[
                    '${saved.length} saved',
                    if (onTheWay.isNotEmpty) '${onTheWay.length} on the way',
                  ],
                  if (folder != null) 'New ones go to $folder',
                ].join(' · '),
              ),
            ),
          ),
          if (downloads == null || all.isEmpty)
            SliverToBoxAdapter(
              child: EmptyState(
                key: const Key('downloads-empty'),
                icon: DharaIcons.download,
                title: 'Nothing downloaded yet',
                message: folder == null && downloads != null
                    ? 'Name a downloads folder in Settings, then use '
                          'Download on the page of a film or an episode.'
                    : 'Use Download on the page of a film or an episode to '
                          'save it to this PC.',
              ),
            )
          else
            SliverPadding(
              padding: sides.copyWith(bottom: DharaSpace.s7),
              sliver: SliverList.builder(
                itemCount: lines.length,
                itemBuilder: (context, index) => switch (lines[index]) {
                  final String label => Padding(
                    padding: EdgeInsets.only(
                      top: index == 0 ? 0 : 1.2 * rem,
                      bottom: .5 * rem,
                      left: .55 * rem,
                    ),
                    child: CapsLabel(label),
                  ),
                  final Download download => Padding(
                    padding: const EdgeInsets.only(bottom: .4 * rem),
                    child: _DownloadRow(
                      key: ValueKey('download-${download.id}'),
                      download: download,
                      activity: downloads.activityOf(download.id),
                      downloads: downloads,
                      server: serverNameOf(download.url, sources),
                    ),
                  ),
                  _ => const SizedBox.shrink(),
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// One download: its name, where it stands, a bar while it is not whole,
/// and its buttons.
class _DownloadRow extends StatelessWidget {
  const _DownloadRow({
    super.key,
    required this.download,
    required this.activity,
    required this.downloads,
    required this.server,
  });

  final Download download;
  final DownloadActivity? activity;
  final DownloadController downloads;

  /// The name of the server it is fetched from, if that is still known.
  final String? server;

  Future<void> _copyPath(BuildContext context) async {
    final String path;
    try {
      path = download.localPath;
    } on ArgumentError {
      return;
    }
    await Clipboard.setData(ClipboardData(text: path));
    if (context.mounted) ToastHost.show(context, 'Path copied.');
  }

  /// Plays the saved video in the app's own player, which looks at the
  /// file first and plays it from the disk (see `savedCopyOf`); if the
  /// file is gone it is played from its server.
  void _play(BuildContext context) {
    final url = parseMediaUrl(download.url);
    if (url == null) {
      ToastHost.show(context, 'This video cannot be played any more.');
      return;
    }
    unawaited(
      openPlayer(context, [
        PlayEntry(
          title: download.label,
          candidates: [PlayCandidate(url, height: download.height)],
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = download.id;
    final state = download.state;
    final whole = state == DownloadState.done;
    final failed = state == DownloadState.failed;
    final status = downloadStatus(download, activity: activity);
    final fraction = downloadFraction(download, activity: activity);

    return RowCard(
      semanticLabel: '${download.label}. $status',
      padding: const EdgeInsets.symmetric(horizontal: rem, vertical: .75 * rem),
      child: Row(
        children: [
          Icon(
            whole
                ? DharaIcons.check
                : failed
                ? DharaIcons.info
                : DharaIcons.download,
            size: 1.25 * rem,
            color: whole
                ? DharaColors.good
                : failed
                ? DharaColors.bad
                : DharaColors.text3,
          ),
          const SizedBox(width: .9 * rem),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  download.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: DharaFonts.ui,
                    fontSize: DharaType.md,
                    fontWeight: DharaType.medium,
                    color: DharaColors.text,
                  ),
                ),
                const SizedBox(height: .15 * rem),
                Text(
                  status,
                  key: Key('download-status-$id'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: DharaFonts.ui,
                    fontSize: DharaType.sm,
                    height: 1.4,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: failed ? DharaColors.bad : DharaColors.text2,
                  ),
                ),
                // Which copy it is: the file, and the server it is from.
                Text(
                  [
                    download.name,
                    if (server != null) 'from $server',
                  ].join(' · '),
                  key: Key('download-copy-of-$id'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: DharaFonts.ui,
                    fontSize: DharaType.xs,
                    height: 1.5,
                    color: DharaColors.text3,
                  ),
                ),
                if (!whole) ...[
                  const SizedBox(height: .5 * rem),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(DharaRadii.pill),
                    // A bar that fills, never one that runs: it asks for a
                    // frame only when the number moves.
                    child: LinearProgressIndicator(
                      key: Key('download-bar-$id'),
                      value: fraction ?? 0,
                      minHeight: .22 * rem,
                      color: failed
                          ? DharaColors.strokeStrong
                          : DharaColors.accent2,
                      backgroundColor: DharaColors.strokeStrong,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: rem),
          if (state == DownloadState.queued)
            DharaButton(
              key: Key('download-pause-$id'),
              label: 'Pause',
              icon: DharaIcons.pause,
              small: true,
              onPressed: () => unawaited(downloads.pause(id)),
            ),
          if (state == DownloadState.paused)
            DharaButton(
              key: Key('download-resume-$id'),
              label: 'Resume',
              icon: DharaIcons.download,
              small: true,
              onPressed: () => unawaited(downloads.resume(id)),
            ),
          if (failed)
            DharaButton(
              key: Key('download-retry-$id'),
              label: 'Try again',
              icon: DharaIcons.refresh,
              small: true,
              onPressed: () => unawaited(downloads.resume(id)),
            ),
          if (whole) ...[
            DharaButton(
              key: Key('download-play-$id'),
              label: 'Play',
              icon: DharaIcons.play,
              small: true,
              onPressed: () => _play(context),
            ),
            const SizedBox(width: DharaSpace.s2),
          ],
          if (whole)
            DharaButton(
              key: Key('download-path-$id'),
              label: 'Copy path',
              icon: DharaIcons.copy,
              small: true,
              onPressed: () => unawaited(_copyPath(context)),
            ),
          const SizedBox(width: DharaSpace.s2),
          DharaIconButton(
            key: Key('download-remove-$id'),
            icon: whole ? DharaIcons.remove : DharaIcons.close,
            label: whole ? 'Remove from the disk' : 'Cancel this download',
            onPressed: () =>
                unawaited(removeDownloadAfterAsking(context, download)),
          ),
        ],
      ),
    );
  }
}
