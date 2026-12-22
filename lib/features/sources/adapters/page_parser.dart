import 'dart:async';
import 'dart:isolate';

import 'package:dhara/features/sources/adapters/source_adapter.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

/// How long a page of a server may take to be parsed. A listing of the
/// largest size that is read takes a few seconds on a slow PC.
const pageParseLimit = Duration(seconds: 10);

/// The page a server sent, parsed.
///
/// The parser takes ever longer the deeper a page is nested: a page of a
/// few kilobytes on the wire can keep it busy for minutes. So it works in
/// an isolate of its own that is ended after [limit], and neither the
/// window nor the library waits for it.
///
/// Throws a [SourceReadException] for a page that takes longer, or that
/// the parser gives up on.
Future<Document> parsePage(
  String body, {
  Duration limit = pageParseLimit,
}) async => await _parsed(body, false, limit) as Document;

/// A piece of a page (what a site sends to be put into one), parsed like
/// [parsePage].
Future<DocumentFragment> parsePageFragment(
  String body, {
  Duration limit = pageParseLimit,
}) async => await _parsed(body, true, limit) as DocumentFragment;

Future<Node> _parsed(String body, bool fragment, Duration limit) async {
  final answers = ReceivePort();
  Isolate? parser;
  try {
    parser = await Isolate.spawn(
      _parse,
      (body, fragment, answers.sendPort),
      onError: answers.sendPort,
      onExit: answers.sendPort,
    );
    // The parsed page, or word that the isolate failed or is gone.
    final answer = await answers.first.timeout(limit);
    if (answer is Node) return answer;
    throw const SourceReadException('The page could not be read.');
  } on TimeoutException {
    throw const SourceReadException('The page took too long to read.');
  } on IsolateSpawnException {
    throw const SourceReadException('The page could not be read.');
  } finally {
    parser?.kill(priority: Isolate.immediate);
    answers.close();
  }
}

void _parse((String, bool, SendPort) work) {
  final (body, fragment, to) = work;
  Isolate.exit(to, fragment ? html.parseFragment(body) : html.parse(body));
}
