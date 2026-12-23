import 'dart:async';

import 'package:dhara/core/net/safe_http_client.dart';
import 'package:dhara/features/downloads/video_signature.dart';
import 'package:flutter/widgets.dart';

/// What asking a server for one video found, just now.
@immutable
class CopyProbe {
  const CopyProbe({
    required this.url,
    this.time,
    this.address,
    this.container,
    this.problem,
    this.blocked = false,
    this.refused = false,
  });

  /// The address that was asked for.
  final Uri url;

  /// How long the server took to answer (redirects included): the copy's
  /// live "ping". `null` if it did not answer in time, or not at all.
  final Duration? time;

  /// Where the video really is, after any redirects: what the player is
  /// given.
  final Uri? address;

  /// What the file is, going by its first bytes, which the app read
  /// itself: the one thing the player is told to read it as. `null` if
  /// the server did not send the start of a video file.
  final VideoContainer? container;

  /// Why the video cannot be played from there, in plain English; `null`
  /// when it can.
  final String? problem;

  /// The server sends the video somewhere the app may not go (see
  /// `SafeHttpClient`): it must not be opened, not even unchecked.
  final bool blocked;

  /// The server wants a sign-in for it (401 or 403): for a media server,
  /// the session it was asked with is no longer taken.
  final bool refused;

  /// The server answered, and what it sends starts as a video file does.
  bool get ok =>
      problem == null && time != null && address != null && container != null;
}

/// Gives the pages what they ask servers for copies with. Without it, or
/// with [make] left out (tests), nothing is asked and the pages show how
/// the servers answered their last test instead.
class CopyProbeScope extends InheritedWidget {
  const CopyProbeScope({super.key, required this.make, required super.child});

  /// Makes a prober that may ask the configured sources; whoever takes
  /// one closes it.
  final CopyProber Function()? make;

  static CopyProber? newProber(BuildContext context) =>
      context.getInheritedWidgetOfExactType<CopyProbeScope>()?.make?.call();

  @override
  bool updateShouldNotify(CopyProbeScope old) => false;
}

/// Asks the servers for videos, all at once: the live ping of smart
/// playback.
///
/// Each video costs one small request (the first [videoSignatureBytes]
/// bytes of the file are asked for, and the connection is dropped once
/// they are in), sent through `SafeHttpClient`, so only to hosts
/// [isAllowedHost] lets through, with redirects followed under the app's
/// rules.
///
/// Those bytes say what the file is ([CopyProbe.container]). A server can
/// send a list in place of a video (a playlist, one of mpv's edit lists, a
/// manifest), and a player left to find out by itself what it is given
/// follows a list to any host it names. So a copy is only playable if it
/// starts as a video file does, and the player is told to read it as that
/// container and as nothing else, whatever its server sends later.
class CopyProber {
  CopyProber({
    required bool Function(String host) isAllowedHost,
    this.timeout = const Duration(seconds: 2),
  }) : _client = SafeHttpClient(isAllowedHost: isAllowedHost, timeout: timeout);

  /// How long a server has to answer.
  final Duration timeout;
  final SafeHttpClient _client;

  /// Asks for every one of [urls] at the same time and reports each as
  /// soon as its server has answered, so the fastest comes first. Never
  /// fails: what went wrong is in the [CopyProbe].
  ///
  /// [headers] are the request headers of the addresses that need any (a
  /// media server's session, see `MediaSessions`); they go to the host of
  /// that address only, not to where it redirects.
  Stream<CopyProbe> probe(
    Iterable<Uri> urls, {
    Map<Uri, Map<String, String>> headers = const {},
  }) {
    final results = StreamController<CopyProbe>();
    final list = urls.toSet();
    var left = list.length;
    if (left == 0) {
      unawaited(results.close());
      return results.stream;
    }
    for (final url in list) {
      unawaited(
        probeOne(url, headers: headers[url] ?? const {}).then((result) {
          if (!results.isClosed) results.add(result);
          if (--left == 0) unawaited(results.close());
        }),
      );
    }
    return results.stream;
  }

  /// Asks for one video. Never throws.
  Future<CopyProbe> probeOne(
    Uri url, {
    Map<String, String> headers = const {},
  }) async {
    try {
      final answer = await _client.probe(
        url,
        headers: headers,
        head: videoSignatureBytes,
      );
      final container = videoContainerOf(answer.bodyBytes);
      final problem = switch (answer.statusCode) {
        200 || 206 =>
          container == null ? 'The server did not send a video file.' : null,
        404 || 410 => 'The video is not on the server any more.',
        401 || 403 => 'The server does not let this video be played.',
        final status => 'The server answered $status.',
      };
      return CopyProbe(
        url: url,
        time: answer.responseTime,
        address: answer.url,
        container: problem == null ? container : null,
        problem: problem,
        refused: answer.statusCode == 401 || answer.statusCode == 403,
      );
    } on SafeHttpException catch (error) {
      return switch (error.failure) {
        SafeHttpFailure.blockedRedirect => CopyProbe(
          url: url,
          blocked: true,
          problem:
              'The server redirects this video to an address that is not '
              'one of your sources.',
        ),
        SafeHttpFailure.tooManyRedirects => CopyProbe(
          url: url,
          blocked: true,
          problem: 'The server keeps redirecting this video.',
        ),
        SafeHttpFailure.timeout => CopyProbe(
          url: url,
          problem: 'The server did not answer in time.',
        ),
        // An address the app itself asks nobody for is not handed to the
        // player either.
        SafeHttpFailure.blockedUrl => CopyProbe(
          url: url,
          blocked: true,
          problem: 'This is not an address a video can be played from.',
        ),
        _ => CopyProbe(url: url, problem: 'The server could not be reached.'),
      };
    } on Object {
      return CopyProbe(url: url, problem: 'The server could not be reached.');
    }
  }

  /// Drops every request still running.
  void close() => _client.close();
}
