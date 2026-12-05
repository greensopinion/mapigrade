import 'package:flutter/foundation.dart';

/// One attribution entry that a source of the loaded style requires, such as
/// `© OpenStreetMap contributors` with the link to its copyright page.
/// `MapigradeController.attribution` lists them.
@immutable
final class MapigradeAttribution {
  /// An entry with [text] and [link].
  const MapigradeAttribution(this.text, {this.link});

  /// The text to show, without HTML, never empty.
  final String text;

  /// The page to open when the entry is tapped: an `http` or `https` URI, or
  /// null when the source gives no link.
  final Uri? link;

  @override
  bool operator ==(Object other) =>
      other is MapigradeAttribution && other.text == text && other.link == link;

  @override
  int get hashCode => Object.hash(text, link);

  @override
  String toString() => 'MapigradeAttribution($text, link: $link)';
}

/// The entries of the attribution HTML of a source (design D326 of the
/// add-attribution-api change): each `a` element with an `href` starts an
/// entry, which also takes the text since the end of the previous one; the
/// text after the last such element ends the last entry.
List<MapigradeAttribution> attributionEntriesOf(String html) {
  final entries = <({StringBuffer text, String? href})>[];
  var pending = StringBuffer();
  var inLink = false;
  var i = 0;
  while (i < html.length) {
    final open = html.indexOf('<', i);
    final textEnd = open < 0 ? html.length : open;
    if (textEnd > i) {
      (inLink ? entries.last.text : pending).write(html.substring(i, textEnd));
    }
    if (open < 0) break;
    final close = html.indexOf('>', open);
    if (close < 0) {
      // A `<` without a `>` is text.
      (inLink ? entries.last.text : pending).write(html.substring(open));
      break;
    }
    final tag = html.substring(open + 1, close);
    i = close + 1;
    if (!inLink && _linkStart.hasMatch(tag)) {
      final href = _href.firstMatch(tag);
      if (href == null) continue;
      entries.add((
        text: pending,
        href: href.group(1) ?? href.group(2) ?? href.group(3),
      ));
      pending = StringBuffer();
      inLink = true;
    } else if (inLink && _linkEnd.hasMatch(tag)) {
      inLink = false;
    }
  }
  if (entries.isEmpty) {
    entries.add((text: pending, href: null));
  } else {
    entries.last.text.write(pending);
  }
  return [
    for (final entry in entries)
      if (_textOf(entry.text.toString()) case final text when text.isNotEmpty)
        MapigradeAttribution(text, link: _linkOf(entry.href)),
  ];
}

final _linkStart = RegExp(r'^a(\s|/?$)', caseSensitive: false);
final _linkEnd = RegExp(r'^/a\s*$', caseSensitive: false);
final _href = RegExp(
  r'''\shref\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))''',
  caseSensitive: false,
);
final _whiteSpace = RegExp(r'\s+');
final _edges = RegExp(r'^[\s|·,;]+|[\s|·,;]+$');

String _textOf(String raw) =>
    _decode(raw).replaceAll(_whiteSpace, ' ').replaceAll(_edges, '');

// Only an absolute http or https URI is a link (design D327), so that a style
// can't make an application open a `javascript:` or `file:` URI.
Uri? _linkOf(String? href) {
  if (href == null) return null;
  final uri = Uri.tryParse(_decode(href).trim());
  if (uri == null || uri.host.isEmpty) return null;
  return uri.isScheme('http') || uri.isScheme('https') ? uri : null;
}

final _reference = RegExp(r'&(#[0-9]+|#[xX][0-9a-fA-F]+|[a-zA-Z]+);');

String _decode(String text) => text.replaceAllMapped(_reference, (match) {
  final name = match.group(1)!;
  final int? code;
  if (name.startsWith('#x') || name.startsWith('#X')) {
    code = int.tryParse(name.substring(2), radix: 16);
  } else if (name.startsWith('#')) {
    code = int.tryParse(name.substring(1));
  } else {
    code = _namedReferences[name];
  }
  if (code == null || code > 0x10FFFF) return match.group(0)!;
  return String.fromCharCode(code);
});

const _namedReferences = {
  'amp': 0x26,
  'lt': 0x3C,
  'gt': 0x3E,
  'quot': 0x22,
  'apos': 0x27,
  'nbsp': 0xA0,
  'copy': 0xA9,
  'reg': 0xAE,
  'trade': 0x2122,
  'middot': 0xB7,
  'ndash': 0x2013,
  'mdash': 0x2014,
  'hellip': 0x2026,
  'bull': 0x2022,
};
