import 'package:dhara/core/settings/settings_controller.dart';
import 'package:dhara/features/home/ui/poster_card.dart';
import 'package:dhara/features/metadata/metadata_store.dart';
import 'package:dhara/features/playback/copy_choice.dart';
import 'package:dhara/features/sources/source_store.dart';
import 'package:dhara/theme/tokens.dart';
import 'package:dhara/widgets/buttons.dart';
import 'package:dhara/widgets/chips.dart';
import 'package:dhara/widgets/page_parts.dart';
import 'package:flutter/material.dart';

/// "8.8 GB", "800 MB".
String _size(int bytes) {
  const mb = 1024 * 1024;
  const gb = mb * 1024;
  return bytes >= gb
      ? '${(bytes / gb).toStringAsFixed(1)} GB'
      : '${(bytes / mb).round()} MB';
}

/// Asks which of [copies] of one video to save to the disk, and completes
/// with the one that was picked, or `null` if none was (Cancel, Esc, a
/// click beside the dialog).
///
/// They are listed as playback would take them: a server that answered its
/// last test first, then the quality set as [preferred], then the faster
/// server. The first is marked as the one Play would take. [label] says
/// which video it is: "Vivarium (2019)", "The Bay · S1 · E2".
///
/// Server and file names come from outside and are drawn as plain text.
Future<TitleCopy?> showDownloadChoice(
  BuildContext context, {
  required String label,
  required List<TitleCopy> copies,
  required SourceStore sources,
  PreferredQuality preferred = PreferredQuality.best,
}) {
  final ranked = rankCopies(copies, sources, preferred: preferred);
  return showDialog<TitleCopy>(
    context: context,
    builder: (context) => DharaDialog(
      maxWidth: 44 * rem,
      child: Padding(
        padding: const EdgeInsets.all(1.4 * rem),
        child: Column(
          key: const Key('download-choice'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Download which copy?',
              style: TextStyle(
                fontFamily: DharaFonts.display,
                fontSize: DharaType.lg,
                fontWeight: DharaType.bold,
                color: DharaColors.text,
              ),
            ),
            const SizedBox(height: .3 * rem),
            Text(
              '$label · ${ranked.length} copies, the one Play would take '
              'first',
              style: const TextStyle(
                fontFamily: DharaFonts.ui,
                fontSize: DharaType.sm,
                height: 1.45,
                color: DharaColors.text2,
              ),
            ),
            const SizedBox(height: rem),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (index, copy) in ranked.indexed)
                      _Choice(
                        key: Key('download-choice-${copy.fileId}'),
                        copy: copy,
                        server: sourceOf(copy, sources)?.name ?? copy.sourceId,
                        first: index == 0,
                        onPressed: () => Navigator.of(context).pop(copy),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: .5 * rem),
            Align(
              alignment: Alignment.centerRight,
              child: DharaButton(
                key: const Key('download-choice-cancel'),
                label: 'Cancel',
                small: true,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// One copy to pick: its server and file, its quality and its size.
class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.copy,
    required this.server,
    required this.first,
    required this.onPressed,
  });

  final TitleCopy copy;
  final String server;
  final bool first;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final quality = qualityLabel(copy.height);
    final size = switch (copy.size) {
      null => null,
      final bytes => _size(bytes),
    };
    return RowCard(
      onPressed: onPressed,
      semanticLabel: [server, ?quality, ?size, copy.name].join(', '),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        server,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: DharaFonts.ui,
                          fontSize: DharaType.md,
                          fontWeight: DharaType.semibold,
                          height: 1.3,
                          color: DharaColors.text,
                        ),
                      ),
                    ),
                    if (first) ...[
                      const SizedBox(width: .4 * rem),
                      const DharaBadge('BEST', style: DharaBadgeStyle.good),
                    ],
                  ],
                ),
                Text(
                  copy.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: DharaFonts.mono,
                    fontFamilyFallback: DharaFonts.monoFallback,
                    fontSize: DharaType.xs,
                    height: 1.4,
                    color: DharaColors.text2,
                  ),
                ),
              ],
            ),
          ),
          if (quality != null) ...[
            const SizedBox(width: rem),
            DharaBadge(
              quality,
              style: quality == '4K'
                  ? DharaBadgeStyle.accent
                  : DharaBadgeStyle.plain,
            ),
          ],
          if (copy.codec case final codec?) ...[
            const SizedBox(width: .3 * rem),
            DharaBadge(codec.label.toUpperCase()),
          ],
          const SizedBox(width: rem),
          SizedBox(
            width: 4.6 * rem,
            child: Text(
              size ?? '–',
              key: Key('download-choice-size-${copy.fileId}'),
              textAlign: TextAlign.right,
              maxLines: 1,
              style: const TextStyle(
                fontFamily: DharaFonts.ui,
                fontSize: DharaType.sm,
                fontFeatures: [FontFeature.tabularFigures()],
                color: DharaColors.text2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
