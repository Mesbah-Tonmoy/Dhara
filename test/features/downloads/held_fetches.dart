import 'dart:async';

import 'package:dhara/core/db/library_db.dart';
import 'package:dhara/core/db/library_isolate.dart';
import 'package:dhara/features/downloads/download_fetch.dart';
import 'package:dhara/features/downloads/download_store.dart';

/// The library of a test, in which a fetch never touches the network or
/// the disk: it is held until the test ends it, and taking a download out
/// only takes its row out.
class HeldFetches implements LibraryWorker {
  HeldFetches(this._db) : _local = LocalLibrary(_db);

  final LibraryDb _db;
  final LocalLibrary _local;

  /// The fetches that were started and have not ended, by download.
  final held = <int, Completer<FetchEnd>>{};

  @override
  Future<R> run<A, R>(LibraryWork<A, R> work, A argument) {
    if (identical(work, fetchDownload)) {
      final fetch = Completer<FetchEnd>();
      held[(argument as FetchRequest).id] = fetch;
      return fetch.future as Future<R>;
    }
    if (identical(work, removeDownload)) {
      return Future.value(DownloadStore(_db).remove(argument as int) as R);
    }
    return _local.run(work, argument);
  }

  @override
  Future<void> close() => _local.close();
}
