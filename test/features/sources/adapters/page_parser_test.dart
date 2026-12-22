import 'package:dhara/features/sources/adapters/page_parser.dart';
import 'package:dhara/features/sources/adapters/source_adapter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses a page, and a piece of one', () async {
    final page = await parsePage(
      '<html><head><title>Index of /</title></head>'
      '<body><a href="a/">a</a><a href="b.mkv">b.mkv</a></body></html>',
    );
    expect(page.querySelector('title')!.text, 'Index of /');
    expect(page.querySelectorAll('a[href]'), hasLength(2));

    final piece = await parsePageFragment(
      '<article data-card-type="movie"><a href="/x">x</a></article>'
      '<article data-card-type="movie"><a href="/y">y</a></article>',
    );
    expect(piece.querySelectorAll('article'), hasLength(2));
  });

  test('parses whatever it is given, like the parser itself', () async {
    for (final body in ['', 'no page at all', '<<<>>>', '\u0000\u0001']) {
      expect(await parsePage(body), isNotNull, reason: body);
    }
  });

  test('gives up on a page that keeps the parser busy for too long: the '
      'deeper a page is nested, the longer it takes, and a few kilobytes '
      'on the wire are enough for minutes', () async {
    final clock = Stopwatch()..start();

    await expectLater(
      parsePage('<div>' * 60000, limit: const Duration(milliseconds: 300)),
      throwsA(
        isA<SourceReadException>().having(
          (error) => error.message,
          'message',
          'The page took too long to read.',
        ),
      ),
    );

    // It is not waited out.
    expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
    // And the next page is read as ever.
    expect(
      (await parsePage('<a href="a/">a</a>')).querySelectorAll('a'),
      hasLength(1),
    );
  });
}
