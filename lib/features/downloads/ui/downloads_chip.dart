import 'package:dhara/features/downloads/download_controller.dart';
import 'package:dhara/features/downloads/download_words.dart';
import 'package:dhara/shell/shell_controller.dart';
import 'package:dhara/theme/tokens.dart';
import 'package:dhara/widgets/pressable.dart';
import 'package:flutter/material.dart';

/// A small pill in the title bar that says downloads are on their way and
/// how far they are together, and opens the Downloads page. It is not
/// there when none is waiting or being fetched.
class DownloadsChip extends StatelessWidget {
  const DownloadsChip({super.key});

  @override
  Widget build(BuildContext context) {
    final downloads = DownloadsScope.maybeOf(context);
    if (downloads == null) return const SizedBox.shrink();
    final summary = downloadsSummary(downloads.downloads, downloads.activityOf);
    if (summary == null) return const SizedBox.shrink();

    final radius = BorderRadius.circular(DharaRadii.pill);
    return Padding(
      padding: const EdgeInsets.only(left: DharaSpace.s2),
      child: Pressable(
        key: const Key('shell-downloads'),
        onPressed: () =>
            ShellScope.read(context).open(ShellDestination.downloads),
        tooltip: 'Videos are being saved to this PC. Open Downloads.',
        builder: (context, state) => FocusRing(
          visible: state.focused,
          radius: radius,
          child: AnimatedContainer(
            duration: motion(context, DharaMotion.fast),
            constraints: const BoxConstraints(maxWidth: 13 * rem),
            padding: const EdgeInsets.symmetric(
              horizontal: .65 * rem,
              vertical: .25 * rem,
            ),
            decoration: BoxDecoration(
              borderRadius: radius,
              color: state.hovered ? DharaColors.surface2 : DharaColors.surface,
              border: Border.all(color: DharaColors.stroke),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // A ring that fills, never one that spins.
                SizedBox.square(
                  dimension: .72 * rem,
                  child: CircularProgressIndicator(
                    value: summary.progress ?? 0,
                    strokeWidth: 2,
                    color: DharaColors.accent2,
                    backgroundColor: DharaColors.strokeStrong,
                  ),
                ),
                const SizedBox(width: .5 * rem),
                Flexible(
                  child: Text(
                    summary.label,
                    key: const Key('shell-downloads-label'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: DharaFonts.ui,
                      fontSize: DharaType.xs,
                      height: 1.3,
                      fontFeatures: [FontFeature.tabularFigures()],
                      color: DharaColors.text2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
