import 'dart:async';

import 'package:dhara/core/net/media_url.dart';
import 'package:dhara/core/settings/settings_controller.dart';
import 'package:dhara/core/window/fullscreen.dart';
import 'package:dhara/features/downloads/download_controller.dart';
import 'package:dhara/features/downloads/download_store.dart';
import 'package:dhara/features/downloads/saved_copy.dart';
import 'package:dhara/features/playback/copy_probe.dart';
import 'package:dhara/features/playback/media_sessions.dart';
import 'package:dhara/features/playback/smart_start.dart';
import 'package:dhara/features/player/playback_progress.dart';
import 'package:dhara/features/player/player_reader.dart';
import 'package:dhara/features/player/player_tuning.dart';
import 'package:dhara/features/player/resume_store.dart';
import 'package:dhara/features/player/secure_player.dart';
import 'package:dhara/features/player/stall_watch.dart';
import 'package:dhara/features/player/track_options.dart';
import 'package:dhara/features/player/widgets/player_controls.dart';
import 'package:dhara/features/player/widgets/player_controls_view.dart';
import 'package:dhara/features/player/widgets/trouble_card.dart';
import 'package:dhara/features/sources/source_store.dart';
import 'package:dhara/features/sources/source_test_controller.dart';
import 'package:dhara/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Plays a queue of videos, one after the other, with the app's own
/// controls drawn over the video.
///
/// A video that has several copies is played from the one whose server
/// answers fastest right now, at the preferred quality (see `chooseCopy`).
/// Each video resumes where it was left, and when one ends the next starts
/// after a countdown the user can cancel. A video that does not play on
/// (see `StallWatch`) can be gone on with from another copy of it, at the
/// same position.
///
/// A video that was saved to the disk is played from there, without
/// asking a server (see [savedCopyOf]): the file is looked at first, and
/// the player is told to read it as the one kind of video file it is.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key, required this.entries, this.initialIndex = 0})
    : assert(entries.length > 0),
      assert(initialIndex >= 0 && initialIndex < entries.length);

  /// The videos at [urls], each at that one address. They must come from
  /// `parseMediaUrl`, never from raw input.
  PlayerScreen.urls(List<Uri> urls, {Key? key})
    : this(key: key, entries: [for (final url in urls) PlayEntry.url(url)]);

  final List<PlayEntry> entries;
  final int initialIndex;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  /// How often the position is written while playing.
  static const _saveInterval = Duration(seconds: 5);

  /// How long to wait for a file to open before giving up on resuming.
  static const _loadTimeout = Duration(seconds: 15);

  /// How long an error stays up once the video is playing.
  static const _errorDuration = Duration(seconds: 8);

  /// How long the "Resumed from ..." pill stays up.
  static const _resumeNoticeDuration = Duration(seconds: 7);

  /// What libmpv says of a video it cannot open.
  static final _cannotOpen = RegExp(
    'Failed to open|Failed to recognize file format',
  );

  /// How long a server has to answer when it is asked for a video.
  static const _askTimeout = Duration(seconds: 2);

  /// How long an answer that was got ahead of time counts (the countdown
  /// to the next video may be cancelled, and the next one started later).
  static const _readyFor = Duration(minutes: 5);

  /// How this player reads ahead and decodes: the settings as they were
  /// when it was opened.
  late final PlayerTuning _tuning = PlayerTuning.of(
    SettingsScope.read(context),
  );

  late final Player _player = createPlayer();
  late final VideoController _video = createVideoController(_player, _tuning);
  late final ResumeStore _resume = ResumeStoreScope.of(context);
  late final SourceStore _sources;

  /// Signs in to the media servers among the sources (Emby, Jellyfin),
  /// whose files are only given to a session; `null` in tests.
  MediaSessions? _sessions;

  /// The videos saved to the disk; `null` where the app has none.
  DownloadController? _downloads;

  /// The file on the disk the current video is played from, if it is.
  SavedCopy? _saved;

  // The saved file of the current video did not play: its servers are
  // asked for it, and the file is not tried again.
  bool _skipSaved = false;

  // What the player is set to read a video as: whatever it finds it to
  // be (an address), or the one container a saved file is.
  late final PlayerReader _reader = PlayerReader(_player);

  /// What is asking the servers for the current video, while it does.
  CopyProber? _asking;

  // Counts the openings: what an earlier one still waits for is dropped
  // when it comes.
  int _opening = 0;

  // The next video of the queue, got ready while this one draws to its
  // end: the copy its servers were asked for and that was chosen, and
  // when. Each video is asked for ahead of time once.
  ({int index, CopyChoice choice, Duration at})? _ready;
  int _askedAheadFor = -1;
  bool _askedAhead = false;

  // Notices a video that does not play on, told the player's state once
  // a second; what it found is shown until the video moves again.
  final _watch = StallWatch();
  final _clock = Stopwatch()..start();
  Timer? _watchTimer;
  Trouble? _trouble;
  Duration _troubleAt = Duration.zero;

  // The copies of the current video that were given up on, or switched
  // away from: the next switch takes another one.
  final _left = <Uri>{};

  // Said by the controls, for a moment ("Switched to ...").
  PlayerNotice? _notice;
  final _subscriptions = <StreamSubscription<Object?>>[];
  late final Future<void> _started;

  late int _index = widget.initialIndex;
  String? _error;
  Timer? _errorTimer;
  bool _fullscreen = false;

  // Resume and "up next" state of the current video.
  Duration? _resumedFrom;
  Timer? _resumeNoticeTimer;
  bool _autoNextCancelled = false;

  // Which copy of the current video is played (until that is decided,
  // the first of them), and how many are being asked for.
  late Uri _url = _entry.candidates.first.url;
  int _choosingFrom = 0;

  // A position that was taken over from another copy of the video: where
  // that copy was left is forgotten once this one has a position of its
  // own, so that the video is not kept as unfinished twice.
  Uri? _carriedFrom;

  // For the info panel: where the current video is fetched from, how
  // long that server took to answer, how many copies were asked for, and
  // how long the video took to start.
  Uri? _playingFrom;
  Duration? _serverAnswered;
  CopyChoice? _choice;
  Duration? _startedIn;
  final _sinceOpen = Stopwatch();
  Duration _startPosition = Duration.zero;
  List<String> _optionsNotTaken = const [];

  // Positions are only saved once the current video has reported its
  // duration; until then the player may still hold the previous one's.
  bool _progressReady = false;
  Duration _lastSavedPosition = Duration.zero;

  PlayEntry get _entry => widget.entries[_index];

  String _titleAt(int index) {
    final entry = widget.entries[index];
    return entry.title ?? mediaTitleFromUrl(entry.candidates.first.url);
  }

  /// A video may come from the hosts in this queue and from the
  /// configured sources (looked up each time: the list can change).
  bool _mayPlayFrom(String host) =>
      widget.entries.any(
        (entry) => entry.candidates.any((copy) => copy.url.host == host),
      ) ||
      _sources.sources.any(
        (source) => source.baseUrls.any((url) => url.host == host),
      );

  bool get _hasNext => _index + 1 < widget.entries.length;

  /// Where the video is: what the player says once it is open, and until
  /// then where it was to start.
  Duration get _position =>
      _progressReady ? _player.state.position : _startPosition;

  @override
  void initState() {
    super.initState();
    // Looked up now: the redirect check may still be running when this
    // screen is gone, and must not touch the widget tree then.
    _sources = SourcesScope.read(context).store;
    _sessions = MediaSessionsScope.read(context);
    _downloads = DownloadsScope.read(context);
    final stream = _player.stream;
    _subscriptions.addAll([
      stream.error.listen(_showError),
      stream.duration.listen((duration) {
        if (duration > Duration.zero) _progressReady = true;
      }),
      stream.position.listen(_onPosition),
      stream.playing.listen((playing) {
        if (!playing) _saveProgress();
      }),
      stream.completed.listen((completed) {
        if (completed) _onCompleted();
      }),
    ]);
    _watchTimer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    _started = _start();
  }

  void _tick() {
    final state = _player.state;
    final trouble = _watch.tick(
      now: _clock.elapsed,
      opened: _progressReady,
      playing: state.playing,
      completed: state.completed,
      position: state.position,
    );
    if (trouble != null) _onTrouble(trouble);
  }

  /// The video does not play on. Another copy of it that has not had its
  /// turn takes over by itself; without one, the player says what is
  /// wrong and what can be done about it.
  void _onTrouble(Trouble trouble) {
    if (!mounted) return;
    // The file on the disk does not play: its servers are asked for the
    // video instead, and it goes on from one that answers.
    if (_saved != null && !_skipSaved) {
      _skipSaved = true;
      unawaited(_open(switching: true, because: trouble));
      return;
    }
    final untried = _entry.candidates.any(
      (copy) => copy.url != _url && !_left.contains(copy.url),
    );
    if (untried) {
      _left.add(_url);
      unawaited(_open(switching: true, because: trouble));
      return;
    }
    setState(() {
      _trouble = trouble;
      _troubleAt = _position;
    });
  }

  /// Goes on with the video from another copy of it, at the position
  /// this one is at (the Switch server button).
  void _switchCopy() {
    if (!mounted) return;
    _left.add(_url);
    // Every copy had its turn: round again, from the others.
    if (_entry.candidates.every((copy) => _left.contains(copy.url))) {
      _left
        ..clear()
        ..add(_url);
    }
    unawaited(_open(switching: true));
  }

  /// Asks every copy of the video again and goes on from where it is.
  void _retry() {
    if (!mounted) return;
    _left.clear();
    unawaited(_open(switching: true));
  }

  /// Shows what libmpv reported. While the video plays on, the message
  /// goes away by itself; it stays if nothing is playing, since it is then
  /// the only explanation there is.
  void _showError(String message) {
    // A sound track without a decoder: the controls switch to another
    // track and say so themselves.
    if (!mounted || undecodableAudioCodec(message) != null) return;
    // The copy cannot be opened at all: no need to wait and see.
    if (!_progressReady &&
        _choosingFrom == 0 &&
        _cannotOpen.hasMatch(message)) {
      _watch.idle();
      _onTrouble(Trouble.notOpening);
      // Another copy took over: its predecessor's complaint is not shown.
      if (_trouble == null) return;
    }
    setState(() => _error = message);
    _errorTimer?.cancel();
    _errorTimer = Timer.periodic(_errorDuration, (timer) {
      if (!mounted || !_progressReady) return;
      timer.cancel();
      setState(() => _error = null);
    });
  }

  /// Hardens the player first; a URL is only opened once every security
  /// option has been verified. Never throws.
  Future<void> _start() async {
    try {
      await hardenPlayer(_player);
      // Smoothness, not safety: the video plays whatever this reports.
      _optionsNotTaken = await tunePlayer(_player, _tuning);
      if (!mounted) return;
      await _openCurrent();
    } on PlayerHardeningError {
      if (mounted) {
        setState(() {
          _error = 'Player security check failed, so playback was blocked.';
        });
      }
    }
  }

  /// Opens the video at [_index], from the copy of it that is fastest
  /// right now, resuming from the saved position if any.
  Future<void> _openCurrent() => _open(switching: false);

  /// Opens the current video.
  ///
  /// With [switching] it is already being watched and goes on where it
  /// is, from a copy that was not given up on ([_left]); [because] says
  /// what was wrong with the copy it leaves, if anything was. Until
  /// another copy has answered, the video stays as it is.
  Future<void> _open({required bool switching, Trouble? because}) async {
    final opening = ++_opening;
    final previous = _url;
    // Whether what it leaves is the file on the disk.
    final fromDisk = _saved != null;
    // A video the user paused stays paused when they switch its server.
    final staysPaused =
        switching &&
        because == null &&
        _trouble == null &&
        _progressReady &&
        !_player.state.playing;
    final remaining = [
      for (final copy in _entry.candidates)
        if (!_left.contains(copy.url)) copy,
    ];
    final candidates = remaining.isEmpty ? _entry.candidates : remaining;
    Uri? resumeUrl;
    Duration? resumeFrom;
    if (!switching) {
      // Where it was left, on whichever copy that was.
      for (final copy in candidates) {
        final position = _resume.positionFor(copy.url);
        if (position != null) {
          resumeUrl = copy.url;
          resumeFrom = position;
          break;
        }
      }
      _beginOpening(resumeUrl ?? candidates.first.url, resumeFrom);
    }
    // Saved to the disk? Then it is played from there, and no server is
    // asked: it plays without a connection too.
    String? notSaved;
    if (!switching && !_skipSaved && _isSaved(candidates)) {
      final found = await savedCopyOf([
        for (final copy in candidates) copy.url,
      ], _downloads!.byUrl);
      if (!mounted || opening != _opening) return;
      final saved = found.copy;
      // Opened only once the player is set to read it as what it is.
      if (saved != null &&
          await _reader.readVideosAs(saved.video.container.mpvOptions)) {
        if (!mounted || opening != _opening) return;
        await _openSaved(
          saved,
          opening: opening,
          resumeUrl: resumeUrl,
          resumeFrom: resumeFrom,
        );
        return;
      }
      if (!mounted || opening != _opening) return;
      notSaved =
          found.problem?.message ?? 'The saved file could not be played.';
    }
    // Was this video got ready while the one before it ended? Then its
    // servers have just been asked, and it starts without that wait.
    final ready = _ready;
    _ready = null;
    final ahead =
        !switching &&
            ready != null &&
            ready.index == _index &&
            _clock.elapsed - ready.at <= _readyFor
        ? ready.choice
        : null;
    setState(() {
      _choosingFrom = ahead == null ? candidates.length : 0;
      if (!switching) {
        _error = null;
        _trouble = null;
        _autoNextCancelled = false;
        _resumedFrom = resumeFrom;
        _playingFrom = null;
        _serverAnswered = null;
        _choice = null;
        _startedIn = null;
        _askedAhead = ahead != null;
      }
    });
    CopyChoice? choice = ahead;
    String? blocked;
    if (choice == null) {
      // The servers are asked for the copies: which answers fastest, and
      // where it sends the player (FFmpeg would follow a redirect to any
      // host; the app follows them first, under its own rules). A video
      // that is switched asks the other servers first (see [switchTurns]).
      //
      // A video that is opened gets a second turn if no server answered
      // with it in the first: the same copies, with the patience the
      // player itself has for a video. The player is not handed an
      // address the app has not read the start of.
      final preferred = SettingsScope.read(context).preferredQuality;
      final turns = switching
          ? [
              for (final turn in switchTurns(candidates, previous))
                (turn, _askTimeout),
            ]
          : [(candidates, _askTimeout), (candidates, _loadTimeout)];
      for (final (turn, patience) in turns) {
        _asking?.close();
        final asking = _asking = CopyProber(
          isAllowedHost: _mayPlayFrom,
          timeout: patience,
        );
        CopyChoice? found;
        var signedOut = const <Uri>[];
        try {
          found = await chooseCopy(
            asking,
            turn,
            preferred: preferred,
            resume: resumeUrl,
            headers: await _headersFor(turn),
          );
          signedOut = found.refused;
        } on PlaybackBlocked catch (refused) {
          blocked = refused.message;
          signedOut = refused.refused;
        } finally {
          asking.close();
        }
        // A session a media server no longer takes: signed in afresh the
        // next time.
        for (final url in signedOut) {
          _sessions?.forget(url);
        }
        // The user may have left or moved on while the servers were asked.
        if (!mounted || opening != _opening) return;
        if (found != null) {
          choice = found;
          break;
        }
      }
    }

    if (switching) {
      if (choice == null) {
        // No other copy answers: the video stays as it is, and none of
        // them is tried again by itself.
        _left.addAll([for (final copy in candidates) copy.url]);
        setState(() {
          _choosingFrom = 0;
          _notice = const PlayerNotice('No other copy answers.');
          if (because != null) {
            _trouble = because;
            _troubleAt = _position;
          }
        });
        return;
      }
      // Where the video is by now; the copy it leaves keeps that
      // position until the new one has one of its own.
      final at = _position;
      _saveProgress();
      resumeFrom = at > Duration.zero ? at : null;
      _beginOpening(choice.url, resumeFrom);
      // A paused video does not start: there is no "started in" to tell
      // (it would count how long the pause lasts).
      if (staysPaused) {
        _sinceOpen
          ..stop()
          ..reset();
      }
      if (previous != choice.url) _carriedFrom = previous;
    } else if (choice == null) {
      setState(() {
        _error = blocked;
        _choosingFrom = 0;
      });
      return;
    } else if (resumeUrl != null && resumeUrl != choice.url) {
      _carriedFrom = resumeUrl;
    }
    final label = _serverLabel(choice.address);
    setState(() {
      if (switching) {
        _error = null;
        _trouble = null;
        _startedIn = null;
        if (fromDisk) {
          // A server did nothing wrong here: the file on the disk did.
          _notice = PlayerNotice(
            because == null
                ? 'Playing it from $label.'
                : 'The saved file does not play. Playing it from $label.',
          );
        } else {
          final what = previous == choice!.url
              ? 'Trying $label again.'
              : 'Switched to $label.';
          _notice = PlayerNotice(
            because == null ? what : '${because.message} $what',
          );
        }
      } else if (notSaved != null) {
        _notice = PlayerNotice('$notSaved Playing it from $label.');
      }
      _url = choice!.url;
      _playingFrom = choice.address;
      _serverAnswered = choice.answeredIn;
      _choice = choice;
      _choosingFrom = 0;
    });
    // The player is told to read the video as the container its first
    // bytes are (the app read them itself, see CopyProber) and as nothing
    // else: a list its server sends in its place is followed nowhere.
    final told = await _reader.readVideosAs(choice.container.mpvOptions);
    if (!mounted || opening != _opening) return;
    if (!told) {
      setState(() {
        _error = 'Player security check failed, so playback was blocked.';
      });
      return;
    }
    // Only a plain web address is handed to the player: what the app's
    // own client would ask nobody for, the player is not given either.
    final address = parseMediaUrl('${choice.address}');
    if (address == null || address.userInfo.isNotEmpty) {
      setState(() {
        _error = 'This is not an address a video can be played from.';
      });
      return;
    }
    // Resume positions and titles stay tied to the copy that was chosen;
    // only the player is pointed at where it leads.
    final media = Media(
      choice.address.toString(),
      // A media server's session; for its own host only (see CopyChoice).
      httpHeaders: choice.headers.isEmpty ? null : choice.headers,
    );
    _watch.restart(_clock.elapsed);
    if (resumeFrom == null) {
      await _player.open(media, play: !staysPaused);
      return;
    }

    if (!switching) {
      _resumeNoticeTimer = Timer(_resumeNoticeDuration, () {
        if (mounted) setState(() => _resumedFrom = null);
      });
    }
    // Load paused, jump to the saved position once the file is open, then
    // play. (Seeking a loaded file is the path every manual seek takes.)
    final loaded = _player.stream.duration
        .firstWhere((duration) => duration > Duration.zero)
        .timeout(_loadTimeout, onTimeout: () => Duration.zero);
    await _player.open(media, play: false);
    await loaded;
    // The user may have left or moved on while the file was loading.
    if (!mounted || opening != _opening) return;
    await _player.seek(resumeFrom);
    if (!staysPaused) await _player.play();
  }

  /// Whether one of [candidates] was saved to the disk whole (what the
  /// queue of downloads says; the file itself is looked at before it is
  /// played).
  bool _isSaved(List<PlayCandidate> candidates) {
    final downloads = _downloads;
    return downloads != null &&
        candidates.any(
          (copy) => downloads.byUrl('${copy.url}')?.state == DownloadState.done,
        );
  }

  /// Plays the current video from its file on the disk: [saved], which
  /// was looked at and which the player is set to read as what it is.
  /// It starts at [resumeFrom], where the video was left on whichever
  /// copy ([resumeUrl]). The subtitle files saved with it are offered
  /// with the video's own.
  Future<void> _openSaved(
    SavedCopy saved, {
    required int opening,
    Uri? resumeUrl,
    Duration? resumeFrom,
  }) async {
    _url = saved.url;
    if (resumeUrl != null && resumeUrl != saved.url) _carriedFrom = resumeUrl;
    _ready = null;
    setState(() {
      _saved = saved;
      _choosingFrom = 0;
      _error = null;
      _trouble = null;
      _autoNextCancelled = false;
      _resumedFrom = resumeFrom;
      _playingFrom = null;
      _serverAnswered = null;
      _choice = null;
      _startedIn = null;
      _askedAhead = false;
    });
    // A path, never an address: the protocol whitelist stays as it is.
    final media = Media(saved.video.path);
    _watch.restart(_clock.elapsed);
    final loaded = _player.stream.duration
        .firstWhere((duration) => duration > Duration.zero)
        .timeout(_loadTimeout, onTimeout: () => Duration.zero);
    await _player.open(media, play: false);
    final duration = await loaded;
    if (!mounted || opening != _opening) return;
    final native = _player.platform;
    if (duration > Duration.zero &&
        native is NativePlayer &&
        saved.subtitles.isNotEmpty) {
      // Its subtitle files are offered with the video's own. One of them
      // is switched on only where the user wants subtitles and the video
      // started with none.
      final names = [for (final subtitle in saved.subtitles) subtitle.name];
      final hasOwn = int.tryParse(await native.getProperty('sid')) != null;
      if (!mounted || opening != _opening) return;
      final start = hasOwn
          ? null
          : subtitleToStartWith(
              names,
              SettingsScope.read(context).subtitleLanguage.codes,
            );
      for (final (index, subtitle) in saved.subtitles.indexed) {
        // A path the check passed, read as the kind of subtitle file the
        // check found it to be and as nothing else.
        await _reader.addSubtitleFile(
          subtitle.path,
          subtitle.kind,
          title: subtitle.name,
          language: subtitleLanguageOf(subtitle.name),
          select: index == start,
          stillWanted: () => mounted && opening == _opening,
        );
      }
      if (!mounted || opening != _opening) return;
    }
    if (resumeFrom != null) {
      _resumeNoticeTimer = Timer(_resumeNoticeDuration, () {
        if (mounted) setState(() => _resumedFrom = null);
      });
      await _player.seek(resumeFrom);
    }
    await _player.play();
  }

  /// The request headers of the copies that are files of a media server.
  Future<Map<Uri, Map<String, String>>> _headersFor(
    List<PlayCandidate> candidates,
  ) async =>
      await _sessions?.headersForAll([
        for (final copy in candidates) copy.url,
      ]) ??
      const {};

  /// Forgets the state of the video that was open: [url] is opened now,
  /// to start at [from] (the beginning if `null`).
  void _beginOpening(Uri url, Duration? from) {
    _url = url;
    _saved = null;
    _carriedFrom = null;
    _watch.idle();
    _progressReady = false;
    _lastSavedPosition = from ?? Duration.zero;
    _startPosition = from ?? Duration.zero;
    _resumeNoticeTimer?.cancel();
    _errorTimer?.cancel();
    _sinceOpen
      ..reset()
      ..start();
  }

  /// "DhakaFlix 7 (172.16.50.7)": the source a video is fetched from and
  /// its address, or the address alone. Plain text only.
  String _serverLabel(Uri url) {
    for (final source in _sources.sources) {
      if (source.baseUrls.any((base) => base.host == url.host)) {
        return '${source.name} (${url.host})';
      }
    }
    return url.host;
  }

  /// Asks the servers for the next video of the queue while this one
  /// draws to its end, and chooses its copy, so that it starts without
  /// that wait. Once per video; if nothing answers, it is asked again when
  /// it is opened.
  Future<void> _readyNext() async {
    final index = _index + 1;
    if (_askedAheadFor == index) return;
    _askedAheadFor = index;
    final candidates = widget.entries[index].candidates;
    // On the disk: no server need be asked for it.
    if (_isSaved(candidates)) return;
    Uri? resumeUrl;
    for (final copy in candidates) {
      if (_resume.positionFor(copy.url) != null) {
        resumeUrl = copy.url;
        break;
      }
    }
    final asking = CopyProber(
      isAllowedHost: _mayPlayFrom,
      timeout: _askTimeout,
    );
    final preferred = SettingsScope.read(context).preferredQuality;
    try {
      final choice = await chooseCopy(
        asking,
        candidates,
        preferred: preferred,
        resume: resumeUrl,
        headers: await _headersFor(candidates),
      );
      if (mounted && _index + 1 == index) {
        _ready = (index: index, choice: choice, at: _clock.elapsed);
      }
    } on PlaybackBlocked {
      // Nothing answers yet: asked again, and said, when it is opened.
    } finally {
      asking.close();
    }
  }

  void _onPosition(Duration position) {
    if (_hasNext &&
        _progressReady &&
        _askedAheadFor != _index + 1 &&
        nearEnd(position, _player.state.duration)) {
      unawaited(_readyNext());
    }
    // The picture moves: the video has started.
    if (_startedIn == null &&
        _progressReady &&
        _sinceOpen.isRunning &&
        _player.state.playing &&
        position > _startPosition) {
      _sinceOpen.stop();
      if (mounted) setState(() => _startedIn = _sinceOpen.elapsed);
    }
    // It plays on after all: what was said about it is taken back.
    if (_trouble != null &&
        _trouble != Trouble.endedEarly &&
        _progressReady &&
        position > _troubleAt + const Duration(seconds: 1)) {
      _watch.restart(_clock.elapsed);
      if (mounted) setState(() => _trouble = null);
    }
    if ((position - _lastSavedPosition).abs() >= _saveInterval) {
      _saveProgress();
    }
  }

  void _saveProgress() {
    if (!_progressReady) return;
    final state = _player.state;
    _lastSavedPosition = state.position;
    _resume.save(_url, position: state.position, duration: state.duration);
    _forgetCarried();
  }

  /// The video goes on from another copy now: where the earlier copy was
  /// left is forgotten once this one has a position of its own, or was
  /// watched to the end ([finished]). Until then the earlier one's is the
  /// only position there is.
  void _forgetCarried({bool finished = false}) {
    final from = _carriedFrom;
    if (from == null) return;
    if (!finished && _resume.positionFor(_url) == null) return;
    _resume.clear(from);
    _carriedFrom = null;
  }

  void _onCompleted() {
    if (!_progressReady) return;
    final state = _player.state;
    // The server broke off and the player ran out of video: that is not
    // the end of it.
    if (endedEarly(state.position, state.duration)) {
      _onTrouble(Trouble.endedEarly);
      return;
    }
    // Watched to the end: next time it starts from the beginning.
    _resume.finish(_url, duration: _player.state.duration);
    _forgetCarried(finished: true);
    if (_autoNext) _playNext();
  }

  /// The next video starts by itself: the setting allows it and this one's
  /// countdown was not cancelled.
  bool get _autoNext =>
      !_autoNextCancelled && SettingsScope.read(context).autoplayNext;

  void _playNext() {
    if (!_hasNext || !mounted) return;
    _saveProgress();
    _left.clear();
    _skipSaved = false;
    _index++;
    unawaited(_openCurrent());
  }

  void _startOver() {
    _resumeNoticeTimer?.cancel();
    setState(() => _resumedFrom = null);
    unawaited(_player.seek(Duration.zero));
  }

  void _toggleFullscreen() {
    setState(() => _fullscreen = !_fullscreen);
    unawaited(setWindowFullscreen(_fullscreen));
  }

  @override
  void dispose() {
    _saveProgress();
    _resumeNoticeTimer?.cancel();
    _errorTimer?.cancel();
    _watchTimer?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _asking?.close();
    // Fullscreen belongs to the player; the rest of the app is windowed.
    if (_fullscreen) unawaited(setWindowFullscreen(false));
    // Dispose only after start-up has settled, so libmpv is never torn down
    // while options are still being applied.
    unawaited(_started.whenComplete(_player.dispose));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    final choice = _choice;
    final trouble = _trouble;
    final copies = _entry.candidates.length;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // `controls: null` turns media_kit's stock controls off; ours sit
          // on top.
          Video(
            controller: _video,
            controls: null,
            // Subtitles are drawn by libmpv (see createPlayer); the Flutter
            // text overlay would show them a second time.
            subtitleViewConfiguration: const SubtitleViewConfiguration(
              visible: false,
            ),
          ),
          PlayerControls(
            player: _player,
            reader: _reader,
            settings: SettingsScope.read(context),
            mediaUrl: _url,
            title: _titleAt(_index),
            onBack: () => Navigator.of(context).maybePop(),
            fullscreen: _fullscreen,
            onToggleFullscreen: _toggleFullscreen,
            nextTitle: _hasNext ? _titleAt(_index + 1) : null,
            autoNext: _autoNext,
            onPlayNext: _playNext,
            onCancelAutoNext: () => setState(() => _autoNextCancelled = true),
            resumedFrom: _resumedFrom,
            onStartOver: _startOver,
            server: _saved != null
                ? 'This PC (saved video)'
                : switch (_playingFrom) {
                    null => null,
                    final url => _serverLabel(url),
                  },
            serverAnswered: _serverAnswered,
            askedAhead: _askedAhead,
            copiesAsked: choice?.asked ?? 0,
            copiesAnswered: choice?.answered ?? 0,
            startedIn: _startedIn,
            optionsNotTaken: _optionsNotTaken,
            // Only where the video has another copy to go to.
            onSwitchServer: copies > 1 ? _switchCopy : null,
            notice: _notice,
          ),
          // The video does not play on: what can be done about it. Above
          // the controls, so that its buttons take the clicks.
          if (trouble != null && _choosingFrom == 0)
            Positioned(
              left: 24,
              right: 24,
              bottom: 120,
              child: Center(
                child: TroubleCard(
                  trouble: trouble,
                  onOther: copies > 1 ? _switchCopy : null,
                  onRetry: _retry,
                ),
              ),
            ),
          // While the servers are asked which has the video fastest.
          if (_choosingFrom > 1 && error == null)
            Positioned(
              left: 24,
              right: 24,
              bottom: 120,
              child: IgnorePointer(
                child: Center(
                  child: Text(
                    'Asking $_choosingFrom servers for the fastest copy …',
                    key: const Key('choosing-copy'),
                    style: const TextStyle(
                      fontFamily: DharaFonts.ui,
                      fontSize: 14,
                      color: DharaColors.text2,
                    ),
                  ),
                ),
              ),
            ),
          if (error != null && trouble == null)
            Positioned(
              left: 24,
              right: 24,
              bottom: 120,
              child: IgnorePointer(
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xE6240A12),
                      borderRadius: BorderRadius.circular(DharaRadii.md),
                      border: Border.all(color: DharaColors.bad),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      // Plain Text widget: server-influenced strings are
                      // never interpreted as markup.
                      child: Text(
                        'Playback error: $error',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
