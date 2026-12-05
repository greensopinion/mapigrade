import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'styles.dart';
import 'terrain_style.dart';

/// The attribution of [style], as links, for a map without `flutter_map`;
/// with [terrain], also that of Mapterhorn's terrain.
class StyleAttribution extends StatelessWidget {
  const StyleAttribution(this.style, {super.key, this.terrain = false});

  final DemoStyle style;
  final bool terrain;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.8),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Wrap(
      alignment: WrapAlignment.end,
      children: [
        for (final (text, url) in [
          ...attributionEntriesOf(style),
          if (terrain) mapterhornAttribution,
        ])
          TextButton(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              textStyle: const TextStyle(fontSize: 11),
            ),
            onPressed: () => launchUrl(Uri.parse(url)),
            child: Text(text),
          ),
      ],
    ),
  );
}
