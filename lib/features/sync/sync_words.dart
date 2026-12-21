import 'package:dhara/features/google/google_auth.dart';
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
  return _lastSync(
    StringBuffer('$folder. '),
    syncedAt: syncedAt,
    now: now,
    otherCopies: otherCopies,
    waiting: waiting,
    refused: refused,
  );
}

/// What Settings says about syncing through Google Drive, in a few
/// sentences. [on] says that Drive is synced through, [signedIn] that
/// there is a sign-in to do it with; [unheard] that the user signed out
/// here and Google could not be told.
String driveStatus({
  required bool signedIn,
  required bool on,
  required bool syncing,
  required GoogleFailure? problem,
  required DateTime? syncedAt,
  required DateTime now,
  bool unheard = false,
  int otherCopies = 0,
  int waiting = 0,
  int refused = 0,
}) {
  if (!signedIn && on) {
    return 'The sign-in to Google is over: it was not used for a long '
        'time, or Dhara was taken off in your Google account. Nothing was '
        'lost. Sign in again and it goes on syncing through your Drive.';
  }
  if (!signedIn) {
    const off =
        'Off. Sign in to Google, and My List and the watch history are '
        'the same on all your PCs through your Google Drive, with no '
        'other program. What you watched then lies in a hidden folder of '
        'your Drive that only Dhara reads; Google keeps it.';
    return unheard
        ? 'Signed out on this PC. Google could not be told: Dhara is '
              'still listed in your Google account, under the apps that '
              'have access, where you can take it off. $off'
        : off;
  }
  if (!on) return 'Signed in to Google, but not syncing through Drive.';
  if (syncing) return 'Syncing with your Google Drive …';
  switch (problem) {
    case GoogleFailure.unreachable:
      return 'Google Drive could not be reached. Nothing was lost; Dhara '
          'tries again in a few minutes.';
    case GoogleFailure.appRefused:
      return 'Google refuses the client Dhara signs in as. Is the Google '
          'Drive API switched on in your Google Cloud project?';
    case GoogleFailure.clientUnknown:
    case GoogleFailure.secretRefused:
    case GoogleFailure.scopeRefused:
      return 'Google no longer accepts the client Dhara signs in as. Was '
          'it removed from your Google Cloud project, or given a new '
          'secret? Sign out, and sign in with the client as it is now.';
    case GoogleFailure.driveFull:
      return 'Your Google Drive is full, so Dhara could not write its '
          'file there. What your other PCs wrote was read all the same.';
    case GoogleFailure.tooLarge:
      return 'What Dhara has to write has grown too large for Drive. '
          'What your other PCs wrote was read all the same.';
    case GoogleFailure.notKept:
      return 'The secure storage of this PC could not be read, so Dhara '
          'could not sync through Drive. It tries again in a few minutes.';
    case GoogleFailure.signInEnded:
    case GoogleFailure.denied:
    case GoogleFailure.codeExpired:
    case GoogleFailure.unexpected:
      return 'Google Drive gave an answer Dhara does not understand. It '
          'tries again in a few minutes.';
    case null:
  }
  return _lastSync(
    StringBuffer('Signed in to Google. '),
    syncedAt: syncedAt,
    now: now,
    otherCopies: otherCopies,
    waiting: waiting,
    refused: refused,
  );
}

/// What a try to sign in to Google that did not go through is called.
String signInFailure(GoogleFailure failure) => switch (failure) {
  GoogleFailure.unreachable =>
    'Google could not be reached. Check the connection and try again.',
  GoogleFailure.clientUnknown =>
    'Google knows no client of this client ID that may sign in with a '
        'code. Either the ID is not the one your Google Cloud project '
        'shows (the secret has not been looked at yet), or the client is '
        'not of the type “TVs and Limited Input devices”. Remove the '
        'client and type it again.',
  GoogleFailure.secretRefused =>
    'Google knows the client ID, but the client secret is not the one '
        'that belongs to it. Remove the client and type it again.',
  GoogleFailure.scopeRefused =>
    'Google does not let this client ask for the app\'s own folder in '
        'your Drive. Is the client of the type “TVs and Limited Input '
        'devices”?',
  GoogleFailure.appRefused =>
    'Google does not let this client sign in with a code. Is it of the '
        'type “TVs and Limited Input devices”?',
  GoogleFailure.denied =>
    'You said no on Google\'s page, so nobody was signed in.',
  GoogleFailure.codeExpired =>
    'The code ran out before it was used. Get a new one.',
  GoogleFailure.notKept =>
    'The secure storage of this PC could not be read or written, so the '
        'sign-in was not kept.',
  GoogleFailure.signInEnded ||
  GoogleFailure.driveFull ||
  GoogleFailure.tooLarge ||
  GoogleFailure.unexpected =>
    'Google gave an answer Dhara does not understand. Try again.',
};

/// Adds to [said] when the last sync was, with how many other copies, and
/// what it left open.
String _lastSync(
  StringBuffer said, {
  required DateTime? syncedAt,
  required DateTime now,
  required int otherCopies,
  required int waiting,
  required int refused,
}) {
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
