import 'package:dhara/features/downloads/download_controller.dart';
import 'package:dhara/features/downloads/download_store.dart';
import 'package:dhara/features/downloads/download_words.dart';
import 'package:dhara/features/sources/source.dart';
import 'package:flutter_test/flutter_test.dart';

Download _download({
  int id = 1,
  DownloadState state = DownloadState.queued,
  int received = 0,
  int? size,
  int? height,
  String? error,
}) => Download(
  id: id,
  url: 'http://a.test/$id.mkv',
  label: 'Tenet',
  title: 'Tenet',
  root: r'D:\Films',
  folder: 'Tenet',
  name: '$id.mkv',
  received: received,
  size: size,
  height: height,
  state: state,
  error: error,
  addedAt: DateTime(2026, 12, 10),
);

const _gb = 1024 * 1024 * 1024;
const _mb = 1024 * 1024;

void main() {
  test('sizes, speeds and times read as people say them', () {
    expect(bytesLabel(0), '0 B');
    expect(bytesLabel(900), '900 B');
    expect(bytesLabel(850 * 1024), '850 KB');
    expect(bytesLabel(320 * _mb), '320 MB');
    expect(bytesLabel((1.4 * _gb).round()), '1.4 GB');

    expect(speedLabel(640 * 1024), '640 KB/s');
    expect(speedLabel(12.34 * _mb), '12.3 MB/s');

    expect(timeLeftWords(const Duration(seconds: 40)), 'under a minute left');
    expect(
      timeLeftWords(const Duration(minutes: 12, seconds: 30)),
      '12 min left',
    );
    expect(
      timeLeftWords(const Duration(hours: 1, minutes: 5)),
      '1 h 5 min left',
    );
    expect(timeLeftWords(const Duration(hours: 2)), '2 h left');
  });

  group('the line under a download', () {
    test('says where it stands', () {
      expect(downloadStatus(_download()), 'Waiting');
      expect(
        downloadStatus(_download(received: 320 * _mb, size: 2 * _gb)),
        'Waiting · 320 MB of 2.0 GB',
      );
      expect(
        downloadStatus(
          _download(
            state: DownloadState.paused,
            received: 320 * _mb,
            size: 2 * _gb,
          ),
        ),
        'Paused · 320 MB of 2.0 GB',
      );
      expect(
        downloadStatus(
          _download(state: DownloadState.paused, received: 5 * _mb),
        ),
        'Paused · 5 MB',
      );
      expect(
        downloadStatus(
          _download(
            state: DownloadState.failed,
            error: 'Its server no longer has this file.',
          ),
        ),
        'Failed: Its server no longer has this file.',
      );
      expect(
        downloadStatus(_download(state: DownloadState.failed)),
        'Failed: it could not be fetched.',
      );
      expect(
        downloadStatus(
          _download(state: DownloadState.done, size: 2 * _gb, height: 1080),
        ),
        'Saved · 2.0 GB · 1080p',
      );
      expect(downloadStatus(_download(state: DownloadState.done)), 'Saved');
    });

    test('says how its fetch is getting on', () {
      expect(
        downloadStatus(
          _download(received: 10, size: 99),
          activity: const DownloadActivity(
            received: 512 * _mb,
            total: 2 * _gb,
            bytesPerSecond: 12.0 * _mb,
          ),
        ),
        '512 MB of 2.0 GB · 12.0 MB/s · 2 min left',
      );
      // Just started: no speed to go by yet.
      expect(
        downloadStatus(
          _download(),
          activity: const DownloadActivity(received: 0, total: 2 * _gb),
        ),
        '0 B of 2.0 GB',
      );
      // A server that does not say how long the file is.
      expect(
        downloadStatus(
          _download(),
          activity: const DownloadActivity(
            received: 5 * _mb,
            bytesPerSecond: 1.0 * _mb,
          ),
        ),
        '5 MB · 1.0 MB/s',
      );
    });
  });

  test('the button that saves a video says where that stands', () {
    expect(downloadButtonLabel(null), 'Download');
    expect(downloadButtonLabel(_download()), 'Waiting to download');
    expect(
      downloadButtonLabel(
        _download(size: 200),
        activity: const DownloadActivity(received: 85, total: 200),
      ),
      'Downloading 42%',
    );
    expect(
      downloadButtonLabel(
        _download(),
        activity: const DownloadActivity(received: 85),
      ),
      'Downloading',
    );
    expect(
      downloadButtonLabel(_download(state: DownloadState.paused)),
      'Download paused',
    );
    expect(
      downloadButtonLabel(_download(state: DownloadState.failed)),
      'Download failed',
    );
    expect(
      downloadButtonLabel(_download(state: DownloadState.done)),
      'Downloaded',
    );
  });

  test('how much of a download is there', () {
    expect(downloadFraction(_download()), isNull);
    expect(downloadFraction(_download(received: 50, size: 200)), .25);
    expect(
      downloadFraction(
        _download(received: 50, size: 200),
        activity: const DownloadActivity(received: 150, total: 200),
      ),
      .75,
    );
    expect(
      downloadFraction(
        _download(received: 50, size: 200),
        activity: const DownloadActivity(received: 150),
      ),
      isNull,
    );
  });

  test('the server a video is from is found by its address', () {
    Source source(String name, String base) => Source(
      id: name,
      name: name,
      type: SourceType.h5ai,
      category: SourceCategory.mixed,
      baseUrls: [Uri.parse(base)],
    );
    final sources = [
      source('Films', 'http://10.0.0.1/films/'),
      source('Films HD', 'http://10.0.0.1/films/hd/'),
      source('Shows', 'http://10.0.0.1:8096/'),
      source('Alone', 'http://10.0.0.9/media/'),
    ];
    expect(serverNameOf('http://10.0.0.1/films/a.mkv', sources), 'Films');
    // The longest address that fits.
    expect(serverNameOf('http://10.0.0.1/films/hd/a.mkv', sources), 'Films HD');
    expect(
      serverNameOf('http://10.0.0.1:8096/Videos/7/stream', sources),
      'Shows',
    );
    // Elsewhere on a host that only one source is on.
    expect(serverNameOf('http://10.0.0.9/other/a.mkv', sources), 'Alone');
    // Elsewhere on a host two sources share: not to be told.
    expect(serverNameOf('http://10.0.0.1/other/a.mkv', sources), isNull);
    expect(serverNameOf('http://10.0.0.7/a.mkv', sources), isNull);
    expect(serverNameOf('http://[', sources), isNull);
  });

  group('the title bar', () {
    DownloadActivity? none(int id) => null;

    test('says nothing when nothing is on its way', () {
      expect(downloadsSummary(const [], none), isNull);
      expect(
        downloadsSummary([
          _download(state: DownloadState.done, size: 10, received: 10),
          _download(id: 2, state: DownloadState.paused, received: 5, size: 10),
          _download(id: 3, state: DownloadState.failed),
        ], none),
        isNull,
      );
    });

    test('says how many are on their way and how far together', () {
      final one = downloadsSummary([
        _download(received: 250, size: 1000),
        _download(id: 2, state: DownloadState.done, size: 10, received: 10),
      ], none)!;
      expect(one.label, 'Downloading · 25%');
      expect(one.progress, .25);

      final two = downloadsSummary(
        [_download(received: 250, size: 1000), _download(id: 2, size: 1000)],
        // The first is being fetched and is further than was noted.
        (id) =>
            id == 1 ? const DownloadActivity(received: 500, total: 1000) : null,
      )!;
      expect(two.label, 'Downloading 2 · 25%');
      expect(two.progress, .25);
    });

    test('gives no number while a size is not known', () {
      final summary = downloadsSummary([
        _download(received: 250, size: 1000),
        _download(id: 2),
      ], none)!;
      expect(summary.label, 'Downloading 2');
      expect(summary.progress, isNull);
    });
  });
}
