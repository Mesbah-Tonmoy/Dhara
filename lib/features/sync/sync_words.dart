import 'package:dhara/features/sync/sync_controller.dart';

/// What Settings says about syncing, in a few sentences.
String syncStatus({
  required String? folder,
  required bool syncing,
  required SyncProblem? problem,
  required DateTime? syncedAt,
  required DateTime now,
  int otherCopies = 0,
  int waiting = 0,
  int refused = 0,
}) {
  if (folder == null) {
    return 'Off. Name a folder that OneDrive, Google Drive or a program '
        'like them keeps the same on your PCs, and My List and the watch '
        'history are the same on all of them. What you watched then lies '
        'in that folder.';
  }
  if (syncing) return 'Syncing with $folder …';
  switch (problem) {
    case SyncProblem.folderMissing:
      return 'The folder is not there: $folder. Is the program that keeps '
          'it running, and the drive connected? Nothing was lost; Dhara '
          'tries again in a few minutes.';
    case SyncProblem.notWritten:
      return 'Dhara could not read or write in $folder. Nothing was '
          'lost; it tries again in a few minutes.';
    case SyncProblem.libraryFailed:
      return 'The library could not be synced just now. Dhara tries '
          'again in a few minutes.';
    case null:
  }
  final said = StringBuffer('$folder. ');
  if (syncedAt == null) {
    said.write('Not synced yet.');
  } else {
    said.write('Synced ${_ago(now.difference(syncedAt))}, ');
    said.write(switch (otherCopies) {
      0 => 'no other copy of Dhara has written there yet.',
      1 => 'with one other copy of Dhara.',
      _ => 'with $otherCopies other copies of Dhara.',
    });
  }
  if (waiting > 0) {
    said.write(
      waiting == 1
          ? ' One title of another copy\'s list is not in this library '
                'yet; it is put on once it is.'
          : ' $waiting titles of another copy\'s list are not in this '
                'library yet; they are put on once they are.',
    );
  }
  if (refused > 0) {
    said.write(
      refused == 1
          ? ' One file there could not be read; it may still be on its '
                'way.'
          : ' $refused files there could not be read; they may still be '
                'on their way.',
    );
  }
  return said.toString();
}

/// How long ago something was, in words.
String _ago(Duration time) {
  if (time.inMinutes < 2) return 'just now';
  if (time.inHours < 1) return '${time.inMinutes} minutes ago';
  if (time.inHours < 2) return 'an hour ago';
  if (time.inDays < 1) return '${time.inHours} hours ago';
  if (time.inDays < 2) return 'yesterday';
  return '${time.inDays} days ago';
}
