import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/mapigrade_attribution.dart';

MapigradeAttribution entry(String text, [String? link]) =>
    MapigradeAttribution(text, link: link == null ? null : Uri.parse(link));

void main() {
  test('a link with a character reference', () {
    expect(
      attributionEntriesOf(
        '<a href="https://www.openstreetmap.org/copyright">&copy; OpenStreetMap contributors</a>',
      ),
      [
        entry(
          '© OpenStreetMap contributors',
          'https://www.openstreetmap.org/copyright',
        ),
      ],
    );
  });

  test('several links', () {
    expect(
      attributionEntriesOf(
        '<a href="https://openfreemap.org">OpenFreeMap</a> '
        '<a href="https://www.openmaptiles.org/">&copy; OpenMapTiles</a> '
        'Data from <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>',
      ),
      [
        entry('OpenFreeMap', 'https://openfreemap.org'),
        entry('© OpenMapTiles', 'https://www.openmaptiles.org/'),
        entry(
          'Data from OpenStreetMap',
          'https://www.openstreetmap.org/copyright',
        ),
      ],
    );
  });

  test('separators between links', () {
    expect(
      attributionEntriesOf(
        '<a href="https://a.example">A</a> | <a href="https://b.example">B</a>',
      ),
      [entry('A', 'https://a.example'), entry('B', 'https://b.example')],
    );
    expect(
      attributionEntriesOf(
        '<a href="https://a.example">A</a>, <a href="https://b.example">B</a>; '
        '&middot; <a href="https://c.example">C</a>',
      ).map((e) => e.text),
      ['A', 'B', 'C'],
    );
  });

  test('text after the last link', () {
    expect(
      attributionEntriesOf(
        'Map data &copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors',
      ),
      [
        entry(
          'Map data © OpenStreetMap contributors',
          'https://www.openstreetmap.org/copyright',
        ),
      ],
    );
  });

  test('plain text', () {
    expect(attributionEntriesOf('© Example Tiles'), [entry('© Example Tiles')]);
  });

  test('a link that is not http or https', () {
    expect(attributionEntriesOf('<a href="javascript:alert(1)">Example</a>'), [
      entry('Example'),
    ]);
    expect(attributionEntriesOf('<a href="file:///etc/passwd">F</a>'), [
      entry('F'),
    ]);
    expect(attributionEntriesOf('<a href="/copyright">R</a>'), [entry('R')]);
  });

  test('numeric character references', () {
    expect(attributionEntriesOf('&#169; A &#xA9; B &amp; C &unknown; D'), [
      entry('© A © B & C &unknown; D'),
    ]);
  });

  test('other tags are removed and white space collapses', () {
    expect(
      attributionEntriesOf(
        '<span class="x">Tiles\n  by</span> <A HREF=\'https://e.example\' '
        'target="_blank"><b>Example</b></A>',
      ),
      [entry('Tiles by Example', 'https://e.example')],
    );
  });

  test('an a element without href starts no entry', () {
    expect(
      attributionEntriesOf(
        '<a name="x">A</a> <a href="https://b.example">B</a>',
      ),
      [entry('A B', 'https://b.example')],
    );
  });

  test('an a element without an end tag ends at the end of the text', () {
    expect(attributionEntriesOf('<a href="https://a.example">A'), [
      entry('A', 'https://a.example'),
    ]);
  });

  test('a nested link keeps its text and loses its link', () {
    expect(
      attributionEntriesOf(
        '<a href="https://a.example">A <a href="https://b.example">B</a></a>',
      ),
      [entry('A B', 'https://a.example')],
    );
  });

  test('empty entries are left out', () {
    expect(attributionEntriesOf(''), isEmpty);
    expect(attributionEntriesOf(' | '), isEmpty);
    expect(attributionEntriesOf('<a href="https://a.example"> </a>'), isEmpty);
  });

  test('equality', () {
    expect(entry('A', 'https://a.example'), entry('A', 'https://a.example'));
    expect(entry('A'), isNot(entry('A', 'https://a.example')));
    expect(entry('A').hashCode, MapigradeAttribution('A').hashCode);
  });
}
