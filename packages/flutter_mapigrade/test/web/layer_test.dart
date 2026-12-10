// The scenario "Layer in a browser" of the map-layer spec in Chrome (task
// 1.1 of the add-web-layer-and-demo change). test/web/modules links to
// mapigrade's assets/web/, which scripts/fetch_web_ffi.sh fills.
//
// A capture of the widget tree doesn't contain the map's canvas element, so
// the test compares the position at which the displayed map frame draws a
// coordinate with the position of a marker at that coordinate.
@TestOn('browser')
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:flutter_mapigrade/src/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mapigrade/mapigrade.dart'
    show MapigradeController, QueriedFeature, StyleSource;
// ignore: implementation_imports
import 'package:mapigrade/src/integration.dart' show MapTextureController;
// ignore: implementation_imports
import 'package:mapigrade/src/texture/web/web_runtime.dart';

const _style =
    '{"version":8,"sources":{},"layers":[{"id":"background",'
    '"type":"background","paint":{"background-color":"#2060a0"}}]}';

// The page loads the module once and keeps the future of the first load,
// which a test's fake-async zone would own; a load in real time doesn't
// depend on it.
Future<void> _loadModule(WidgetTester tester) => tester.runAsync(loadWebModule);

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  required String reason,
}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('$reason not met');
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 16)),
    );
    // Advances the test's clock too, for flutter_map's double-tap timeout.
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  setUpAll(() {
    moduleDirectoryOverride = (backend) =>
        Uri.base.resolve('/web/modules/${backend.name}/').toString();
  });

  for (final asChild in [false, true]) {
    final variant = asChild ? 'a child of the layer' : 'a layer after it';
    testWidgets('the map follows the camera, and a marker in $variant stays '
        'on its coordinate', (tester) async {
      await _loadModule(tester);
      const point = LatLng(37.80, -122.40);
      const markerKey = Key('marker');
      final mapController = fm.MapController();
      MapTextureController? controller;
      int? frameId;
      fm.MapCamera? childCamera;
      final markers = fm.MarkerLayer(
        markers: [
          fm.Marker(
            point: point,
            width: 10,
            height: 10,
            child: const SizedBox(key: markerKey),
          ),
        ],
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: 400,
              height: 300,
              child: fm.FlutterMap(
                mapController: mapController,
                options: const fm.MapOptions(
                  initialCenter: LatLng(37.77, -122.42),
                  initialZoom: 11,
                ),
                children: [
                  MapTextureLayer(
                    style: StyleSource.json(_style),
                    onController: (c) => controller = c,
                    onChildCamera: (id, camera) {
                      frameId = id;
                      childCamera = camera;
                    },
                    children: [if (asChild) markers],
                  ),
                  if (!asChild) markers,
                ],
              ),
            ),
          ),
        ),
      );
      await _pumpUntil(tester, () => frameId != null, reason: 'a frame');

      mapController.moveAndRotate(const LatLng(37.79, -122.43), 12.3, 20);
      final target = mapController.camera;
      // At rest, the layer displays a frame of the camera it last sent.
      await _pumpUntil(tester, () {
        final camera = controller?.selectedFrame?.camera;
        return camera != null &&
            (camera.latitude - target.center.latitude).abs() < 1e-9 &&
            (camera.longitude - target.center.longitude).abs() < 1e-9 &&
            // MapLibre's zoom is of 512-pixel tiles, flutter_map's of 256.
            (camera.zoom - (target.zoom - 1)).abs() < 1e-9 &&
            (camera.bearing + target.rotation).abs() < 1e-6;
      }, reason: 'the frame of the moved camera');
      await tester.pump();

      expect(childCamera!.center, target.center);
      final drawn = controller!.frameProject(frameId!, point)!;
      final mapOrigin = tester.getTopLeft(find.byType(fm.FlutterMap));
      final marker = tester.getCenter(find.byKey(markerKey)) - mapOrigin;
      expect((marker - Offset(drawn.x, drawn.y)).distance, lessThan(1));
    });
  }

  testWidgets('a query at a position finds the feature drawn there', (
    tester,
  ) async {
    await _loadModule(tester);
    const point = LatLng(37.78, -122.41);
    final style =
        '{"version":8,"sources":{"dots":{"type":"geojson","data":'
        '{"type":"Feature","id":7,"properties":{"name":"dot"},"geometry":'
        '{"type":"Point","coordinates":[${point.longitude},'
        '${point.latitude}]}}}},"layers":[{"id":"background","type":'
        '"background","paint":{"background-color":"#ffffff"}},{"id":"dot",'
        '"type":"circle","source":"dots","paint":{"circle-radius":20}}]}';
    final mapController = fm.MapController();
    final controller = MapigradeController();
    int? frameId;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 400,
            height: 300,
            child: fm.FlutterMap(
              mapController: mapController,
              options: const fm.MapOptions(
                initialCenter: LatLng(37.77, -122.42),
                initialZoom: 12,
                initialRotation: 15,
              ),
              children: [
                MapTextureLayer(
                  style: StyleSource.json(style),
                  controller: controller,
                  onChildCamera: (id, _) => frameId = id,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await _pumpUntil(tester, () => frameId != null, reason: 'a frame');
    final position = mapController.camera.latLngToScreenOffset(point);
    List<QueriedFeature>? all;
    List<QueriedFeature>? ofLayer;
    await _pumpUntil(tester, () {
      if (all?.isNotEmpty ?? false) return ofLayer != null;
      all = null;
      ofLayer = null;
      controller.queryRenderedFeatures(position).then((r) => all = r);
      controller
          .queryRenderedFeatures(position, layerIds: ['dot'])
          .then((r) => ofLayer = r);
      return false;
    }, reason: 'the dot');
    expect(all!.single.properties['name'], 'dot');
    expect(ofLayer!.single.properties['name'], 'dot');
  });

  testWidgets('a tap on the map reaches flutter_map', (tester) async {
    await _loadModule(tester);
    LatLng? tapped;
    int? frameId;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 400,
            height: 300,
            child: fm.FlutterMap(
              options: fm.MapOptions(
                initialCenter: const LatLng(37.77, -122.42),
                initialZoom: 11,
                onTap: (_, point) => tapped = point,
              ),
              children: [
                MapTextureLayer(
                  style: StyleSource.json(_style),
                  onChildCamera: (id, _) => frameId = id,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await _pumpUntil(tester, () => frameId != null, reason: 'a frame');
    await tester.tapAt(tester.getCenter(find.byType(fm.FlutterMap)));
    await _pumpUntil(tester, () => tapped != null, reason: 'the tap');
    expect(tapped!.latitude, closeTo(37.77, 1e-6));
  });
}
