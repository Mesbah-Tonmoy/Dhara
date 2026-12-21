import 'dart:async';

import 'package:dhara/features/google/google_account.dart';
import 'package:dhara/features/sync/sync_words.dart';
import 'package:dhara/theme/tokens.dart';
import 'package:dhara/widgets/buttons.dart';
import 'package:dhara/widgets/icons.dart';
import 'package:dhara/widgets/page_parts.dart';
import 'package:dhara/widgets/toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Where the user signs in to Google, for the sync through Drive.
///
/// The app shows the address of Google's page and a code. The user opens
/// that page in a browser of their own and types the code there: the app
/// opens no page, and no password is typed here. Until a client is saved
/// it asks for that first: the id and the secret of the OAuth client of
/// the user's own Google Cloud project, which go straight to the secure
/// storage and are not shown again. A build that was given its client
/// asks for none and has none to remove.
class DriveSignInCard extends StatefulWidget {
  const DriveSignInCard({super.key, required this.controller});

  final GoogleAccountController controller;

  @override
  State<DriveSignInCard> createState() => _DriveSignInCardState();
}

class _DriveSignInCardState extends State<DriveSignInCard> {
  final _id = TextEditingController();
  final _secret = TextEditingController();
  String? _idError;
  String? _secretError;
  var _saving = false;

  @override
  void dispose() {
    // Nothing of a client that was typed but not saved stays behind.
    _id.clear();
    _secret.clear();
    _id.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final problem = await widget.controller.saveApp(_id.text, _secret.text);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _idError = switch (problem) {
        GoogleAppProblem.notAnId =>
          'That is no client ID. Copy it whole from your Google Cloud '
              'project.',
        _ => null,
      };
      _secretError = switch (problem) {
        GoogleAppProblem.notASecret =>
          'That is no client secret. Copy it whole from your Google '
              'Cloud project.',
        GoogleAppProblem.storage => 'The client could not be saved.',
        _ => null,
      };
      if (problem == null) {
        _id.clear();
        _secret.clear();
      }
    });
  }

  Future<void> _remove() async {
    if (_saving) return;
    setState(() => _saving = true);
    final problem = await widget.controller.removeApp();
    if (!mounted) return;
    setState(() {
      _saving = false;
      _secretError = problem == null
          ? null
          : 'The client could not be removed.';
    });
  }

  Future<void> _copy(String text, String said) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) ToastHost.show(context, said);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final google = widget.controller;
        final code = google.code;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Sync through Google Drive',
              style: TextStyle(
                fontFamily: DharaFonts.display,
                fontSize: DharaType.lg,
                fontWeight: DharaType.bold,
                color: DharaColors.text,
              ),
            ),
            const SizedBox(height: .5 * rem),
            const Text(
              'Dhara shows you a code. You open Google\'s page in your own '
              'browser, type the code there and agree. Dhara never sees '
              'your password, and all it can then reach in your Drive is '
              'what it made itself, a folder called Dhara: none of your '
              'files.',
              style: _bodyStyle,
            ),
            const SizedBox(height: .8 * rem),
            if (!google.isLoaded)
              const Text('Looking for a saved sign-in …', style: _bodyStyle)
            else if (google.isSignedIn)
              Text(
                'Signed in. Dhara syncs through your Drive from now on.',
                key: const Key('drive-signed-in'),
                style: _bodyStyle.copyWith(color: DharaColors.good),
              )
            else if (!google.hasApp)
              ..._client(google)
            else if (code == null)
              ..._start(google)
            else ...[
              const Text('Open this page in your browser:', style: _bodyStyle),
              const SizedBox(height: .3 * rem),
              Text(
                '${code.address}',
                key: const Key('drive-address'),
                style: _shownStyle,
              ),
              const SizedBox(height: .8 * rem),
              const Text('and type this code there:', style: _bodyStyle),
              const SizedBox(height: .3 * rem),
              Text(
                code.userCode,
                key: const Key('drive-code'),
                style: _shownStyle.copyWith(
                  fontSize: DharaType.xl,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: .8 * rem),
              Text(
                'Waiting for you to agree on Google\'s page … The code is '
                'good for ${_minutes(code.validFor)}.',
                key: const Key('drive-waiting'),
                style: _bodyStyle.copyWith(color: DharaColors.text3),
              ),
              const SizedBox(height: .8 * rem),
              Wrap(
                spacing: .5 * rem,
                runSpacing: .5 * rem,
                children: [
                  DharaButton(
                    key: const Key('drive-copy-address'),
                    small: true,
                    icon: DharaIcons.copy,
                    label: 'Copy address',
                    onPressed: () =>
                        unawaited(_copy('${code.address}', 'Address copied.')),
                  ),
                  DharaButton(
                    key: const Key('drive-copy-code'),
                    small: true,
                    icon: DharaIcons.copy,
                    label: 'Copy code',
                    onPressed: () =>
                        unawaited(_copy(code.userCode, 'Code copied.')),
                  ),
                  DharaButton(
                    key: const Key('drive-cancel'),
                    small: true,
                    label: 'Cancel',
                    onPressed: google.cancel,
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }

  /// The fields for the client, while none is saved.
  List<Widget> _client(GoogleAccountController google) => [
    Text(
      google.unreadable
          ? 'The secure storage could not be read.'
          : 'First, the OAuth client of your own Google Cloud project, of '
                'the type “TVs and Limited Input devices”: its client ID '
                'and its client secret. ${_kept(google.keptAfterRestart)}',
      key: const Key('drive-client-hint'),
      style: _bodyStyle.copyWith(
        color: google.unreadable ? DharaColors.warn : null,
      ),
    ),
    const SizedBox(height: .8 * rem),
    DharaField(
      key: const Key('drive-client-id'),
      controller: _id,
      autofocus: true,
      label: 'Client ID',
      icon: DharaIcons.key,
      hint: 'Paste the client ID',
      error: _idError,
    ),
    const SizedBox(height: .6 * rem),
    DharaField(
      key: const Key('drive-client-secret'),
      controller: _secret,
      // Shown as dots, and kept from the system's keyboard.
      obscure: true,
      label: 'Client secret',
      icon: DharaIcons.locked,
      hint: 'Paste the client secret',
      error: _secretError,
      onSubmitted: (_) => unawaited(_save()),
    ),
    const SizedBox(height: .8 * rem),
    DharaButton(
      key: const Key('drive-client-save'),
      style: DharaButtonStyle.primary,
      small: true,
      icon: DharaIcons.locked,
      label: 'Save client',
      onPressed: _saving ? null : () => unawaited(_save()),
    ),
  ];

  /// What starts a sign-in, once a client is saved.
  List<Widget> _start(GoogleAccountController google) => [
    if (google.failure case final failure?) ...[
      Text(
        signInFailure(failure),
        key: const Key('drive-failure'),
        style: _bodyStyle.copyWith(color: DharaColors.bad),
      ),
      const SizedBox(height: .8 * rem),
    ],
    if (_secretError case final error?) ...[
      Text(error, style: _bodyStyle.copyWith(color: DharaColors.bad)),
      const SizedBox(height: .8 * rem),
    ],
    Wrap(
      spacing: .5 * rem,
      runSpacing: .5 * rem,
      children: [
        DharaButton(
          key: const Key('drive-get-code'),
          style: DharaButtonStyle.primary,
          small: true,
          autofocus: true,
          icon: DharaIcons.key,
          label: google.isBusy ? 'Asking Google …' : 'Get a code',
          onPressed: google.isBusy ? null : () => unawaited(google.signIn()),
        ),
        if (!google.appIsBuiltIn)
          DharaButton(
            key: const Key('drive-client-remove'),
            small: true,
            danger: true,
            icon: DharaIcons.remove,
            label: 'Remove client',
            onPressed: google.isBusy || _saving
                ? null
                : () => unawaited(_remove()),
          ),
      ],
    ),
  ];
}

const _bodyStyle = TextStyle(
  fontFamily: DharaFonts.ui,
  fontSize: DharaType.sm,
  height: 1.45,
  color: DharaColors.text2,
);

const _shownStyle = TextStyle(
  fontFamily: DharaFonts.ui,
  fontSize: DharaType.md,
  fontWeight: DharaType.semibold,
  color: DharaColors.text,
);

/// Where the client and the sign-in are kept.
String _kept(bool afterRestart) => afterRestart
    ? 'They are kept in Windows Credential Manager, never in the files of '
          'the app, and so is the sign-in.'
    : 'This system has no secure storage the app can use yet, so they, '
          'and the sign-in, are kept until the app closes.';

String _minutes(Duration time) =>
    time.inMinutes < 2 ? 'a minute' : '${time.inMinutes} minutes';

/// Shows the [DriveSignInCard] in a dialog. A try to sign in that is
/// still waiting when the dialog closes is given up.
Future<void> showDriveSignInDialog(
  BuildContext context,
  GoogleAccountController controller,
) async {
  await showDialog<void>(
    context: context,
    builder: (context) => DharaDialog(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(1.4 * rem),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DriveSignInCard(controller: controller),
            const SizedBox(height: rem),
            Align(
              alignment: Alignment.centerRight,
              child: DharaButton(
                key: const Key('drive-close'),
                label: 'Close',
                small: true,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  controller.cancel();
}
