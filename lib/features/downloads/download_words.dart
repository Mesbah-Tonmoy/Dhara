import 'package:dhara/features/downloads/download_controller.dart';
import 'package:dhara/features/downloads/download_store.dart';
import 'package:dhara/features/sources/source.dart';

/// What the app says about a download, in the few words a line has room
/// for. Text only: nothing here looks at the disk or the queue.

/// The name of the source the video at [url] is on: the one whose address
/// the video's begins with (the longest such address, if several do), or
/// else the one source at that host and port. `null` if no source of the
/// list fits, or more than one does equally.
String? serverNameOf(String url, Iterable<Source> sources) {
  final address = Uri.tryParse(url);
  if (address == null) return null;
  String? within;
  var longest = 0;
  final atHost = <String>{};
  for (final source in sources) {
    for (final base in source.baseUrls) {
      if (base.host != address.host || base.port != address.port) continue;
      atHost.add(source.name);
      final text = '$base';
      if (url.startsWith(text) && text.length > longest) {
        within = source.name;
        longest = text.length;
      }
    }
  }
  return within ?? (atHost.length == 1 ? atHost.single : null);
}

/// "850 KB", "320 MB", "1.4 GB".
String bytesLabel(int bytes) {
  const kb = 1024;
  const mb = kb * 1024;
  const gb = mb * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  if (bytes >= mb) return '${(bytes / mb).round()} MB';
  if (bytes >= kb) return '${(bytes / kb).round()} KB';
  return '$bytes B';
}

/// "12.3 MB/s", "640 KB/s".
String speedLabel(double bytesPerSecond) {
  const mb = 1024 * 1024;
  if (bytesPerSecond >= mb) {
    return '${(bytesPerSecond / mb).toStringAsFixed(1)} MB/s';
  }
  return '${(bytesPerSecond / 1024).round()} KB/s';
}

/// "under a minute left", "12 min left", "1 h 5 min left".
String timeLeftWords(Duration left) {
  if (left.inSeconds < 60) return 'under a minute left';
  if (left.inMinutes < 60) return '${left.inMinutes} min left';
  final minutes = left.inMinutes.remainder(60);
  return minutes == 0
      ? '${left.inHours} h left'
      : '${left.inHours} h $minutes min left';
}

/// "320 MB of 1.4 GB", or "320 MB" while the whole is not known.
String _soFar(int received, int? total) => total == null || total <= 0
    ? bytesLabel(received)
    : '${bytesLabel(received)} of ${bytesLabel(total)}';

/// The line under a download's name: where it stands and how far it is.
/// [activity] is how its fetch is getting on, if it is being fetched right
/// now.
String downloadStatus(Download download, {DownloadActivity? activity}) {
  switch (download.state) {
    case DownloadState.done:
      return [
        'Saved',
        if (download.size case final size?) bytesLabel(size),
        if (download.height case final height?) '${height}p',
      ].join(' · ');
    case DownloadState.failed:
      return 'Failed: ${download.error ?? 'it could not be fetched.'}';
    case DownloadState.paused:
      return 'Paused · ${_soFar(download.received, download.size)}';
    case DownloadState.queued:
      if (activity == null) {
        return download.received > 0
            ? 'Waiting · ${_soFar(download.received, download.size)}'
            : 'Waiting';
      }
      return [
        _soFar(activity.received, activity.total),
        if (activity.bytesPerSecond case final speed? when speed >= 1)
          speedLabel(speed),
        if (activity.timeLeft case final left?) timeLeftWords(left),
      ].join(' · ');
  }
}

/// What the button that saves a video says: "Download" while it was
/// not asked for ([download] is `null`), then where it stands.
String downloadButtonLabel(Download? download, {DownloadActivity? activity}) {
  if (download == null) return 'Download';
  switch (download.state) {
    case DownloadState.done:
      return 'Downloaded';
    case DownloadState.failed:
      return 'Download failed';
    case DownloadState.paused:
      return 'Download paused';
    case DownloadState.queued:
      if (activity == null) return 'Waiting to download';
      final fraction = downloadFraction(download, activity: activity);
      return fraction == null
          ? 'Downloading'
          : 'Downloading ${(fraction * 100).floor()}%';
  }
}

/// How much of a download is there, from 0 to 1, going by its fetch if it
/// is being fetched; `null` while that cannot be said.
double? downloadFraction(Download download, {DownloadActivity? activity}) {
  if (activity == null) return download.fraction;
  final total = activity.total;
  if (total == null || total <= 0) return null;
  return (activity.received / total).clamp(0, 1).toDouble();
}

/// What the title bar says while downloads are on their way, and how far
/// they are together (`null` if that cannot be said); `null` when none
/// is waiting or being fetched.
({String label, double? progress})? downloadsSummary(
  List<Download> downloads,
  DownloadActivity? Function(int id) activityOf,
) {
  var count = 0;
  var received = 0;
  var total = 0;
  var known = true;
  for (final download in downloads) {
    if (download.state != DownloadState.queued) continue;
    count++;
    final activity = activityOf(download.id);
    final size = activity?.total ?? download.size;
    if (size == null || size <= 0) {
      known = false;
      continue;
    }
    total += size;
    received += (activity?.received ?? download.received).clamp(0, size);
  }
  if (count == 0) return null;
  final progress = known && total > 0 ? received / total : null;
  final percent = progress == null ? '' : ' · ${(progress * 100).floor()}%';
  return (
    label: count == 1 ? 'Downloading$percent' : 'Downloading $count$percent',
    progress: progress,
  );
}
