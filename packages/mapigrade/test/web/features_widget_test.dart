// Polylines, style overlays, queries and their failures through MapigradeMap
// on web (add-web-map-features change).
@TestOn('browser')
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/mapigrade.dart';

import 'web_test_support.dart';

const _center = LatLng(10, 20);

void main() {
  setUpWebTests();

  testWidgets('a polyline and a style overlay are drawn, and a missing source '
      'is reported once', (tester) async {
    final controller = MapigradeController();
    final errors = <MapigradeException>[];
    var loaded = false;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 400,
            height: 300,
            child: MapigradeMap(
              style: StyleSource.json(backgroundStyle()),
              initialCamera: const MapigradeCamera(center: _center, zoom: 10),
              controller: controller,
              onStyleLoaded: () => loaded = true,
              onError: errors.add,
              children: [
                MapigradePolylineLayer(
                  polylines: [
                    MapigradePolyline(
                      points: const [LatLng(10, 19.8), LatLng(10, 20.2)],
                      strokeWidth: 8,
                    ),
                  ],
                ),
                MapigradeStyleOverlay(
                  sources: {
                    'dots': OverlaySource.geoJsonMap({
                      'type': 'Feature',
                      'properties': {'name': 'dot'},
                      'geometry': {
                        'type': 'Point',
                        'coordinates': [_center.longitude, _center.latitude],
                      },
                    }),
                  },
                  layers: const [
                    {
                      'id': 'dots-circles',
                      'type': 'circle',
                      'source': 'dots',
                      'paint': {'circle-radius': 10},
                    },
                  ],
                ),
                MapigradeStyleOverlay(
                  layers: const [
                    {'id': 'orphan', 'type': 'circle', 'source': 'missing'},
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await pumpUntil(tester, () => loaded, reason: 'style loaded');
    List<QueriedFeature>? features;
    await pumpUntil(tester, () {
      controller
          .queryRenderedFeatures(const Offset(200, 150))
          .then((f) => features = f);
      final sources = {...?features?.map((f) => f.sourceId)};
      return sources.contains('dots') && sources.length >= 2;
    }, reason: 'the polyline and the dot');
    expect(
      features!.firstWhere((f) => f.sourceId == 'dots').properties['name'],
      'dot',
    );
    await pumpFor(tester, const Duration(milliseconds: 300));
    final failure = errors.whereType<MapigradeOverlayException>().single;
    expect(failure.failure, MapigradeOverlayFailure.sourceMissing);
    expect(failure.id, 'missing');
    expect(errors, hasLength(1));
  });
}
