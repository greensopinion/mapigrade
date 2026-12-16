import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mapigrade/src/camera_projection.dart';
import 'package:mapigrade/src/style_source.dart';
import 'package:mapigrade/src/map/camera.dart';
import 'package:mapigrade/src/map/mapigrade_frame.dart';
import 'package:mapigrade/src/map/mapigrade_map.dart';
import 'package:mapigrade/src/map/markers.dart';

import 'fake_map_controller.dart';
import 'test_matrix.dart';

const _size = Size(400, 600);
const _center = LatLng(48.2, 16.37);

void main() {
  late FakeMapController map;
  var frameId = 0;

  setUp(() {
    map = FakeMapController();
    debugCreateMapigradeMap = ({
      required pixelRatio,
      required httpHeaders,
      required defaultUserAgent,
      required initialCamera,
      required limits,
      required terrainDrapeMemoryLimitBytes,
    }) async => map;
  });
  tearDown(() => debugCreateMapigradeMap = null);

  Future<void> pumpMarkers(
    WidgetTester tester,
    List<MapigradeMarker> markers,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(800, 800)),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox.fromSize(
              size: _size,
              child: MapigradeMap(
                style: StyleSource.json('{}'),
                initialCamera: const MapigradeCamera(center: _center, zoom: 14),
                children: [MapigradeMarkers(markers: markers)],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<MapigradeFrame> show(
    WidgetTester tester, {
    LatLng center = _center,
    double zoom = 14,
    double bearing = 0,
    double pitch = 0,
    bool globe = false,
  }) async {
    map.finish(
      fakeFrame(
        id: ++frameId,
        latitude: center.latitude,
        longitude: center.longitude,
        zoom: zoom,
        bearing: bearing,
        pitch: pitch,
        logicalSize: _size,
        globe: globe,
        matrix: testMatrix(
          center: center,
          zoom: zoom,
          size: _size,
          bearing: bearing,
          pitch: pitch,
        ),
      ),
    );
    await tester.pump();
    return tester
        .state<MapigradeMapState>(find.byType(MapigradeMap))
        .displayedFrame!;
  }

  RenderMapigradeMarkers markersOf(WidgetTester tester) =>
      tester.renderObject(find.byType(MapigradeMarkers));

  RenderBox boxOf(WidgetTester tester, Key key) =>
      tester.renderObject<RenderBox>(find.byKey(key));

  Offset at(WidgetTester tester, Key key, Offset local) =>
      boxOf(tester, key).localToGlobal(local);

  group('on the drawn ground (terrain-markers D261, D264, D265)', () {
    const coordinate = LatLng(48.201, 16.371);
    const key = Key('pin');

    testWidgets('a marker is placed at its position in the displayed frame', (
      tester,
    ) async {
      map.onMarkerPositions = (frameId, list) => (
        points: Float64List.fromList([150, 220, 900]),
        version: map.markerVersions[list]!,
      );
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: coordinate,
          alignment: Alignment.bottomCenter,
          child: SizedBox(key: key, width: 20, height: 30),
        ),
      ]);
      await show(tester, pitch: 40);
      expect(map.markerLists.values.single, [coordinate]);
      final bottomCenter = at(tester, key, const Offset(10, 30));
      expect((bottomCenter - const Offset(150, 220)).distance, lessThan(1e-6));
    });

    testWidgets('a marker that the frame has no position for is looked up', (
      tester,
    ) async {
      map.onMarkerPositions = (frameId, list) => (
        points: Float64List.fromList([150, 220, 900]),
        version: map.markerVersions[list]! - 1,
      );
      map.onFrameProject = (frameId, c) => (x: 90.0, y: 310.0, elevation: 0.0);
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: coordinate,
          alignment: Alignment.bottomCenter,
          child: SizedBox(key: key, width: 20, height: 30),
        ),
      ]);
      await show(tester, pitch: 40);
      final bottomCenter = at(tester, key, const Offset(10, 30));
      expect((bottomCenter - const Offset(90, 310)).distance, lessThan(1e-6));
    });

    testWidgets('a marker on the map lies flat at the drawn ground\'s height', (
      tester,
    ) async {
      map.onFrameProject = (frameId, c) => (x: 0.0, y: 0.0, elevation: 500.0);
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: coordinate,
          pitchAlignment: MarkerAlignment.map,
          child: SizedBox(key: key, width: 20, height: 20),
        ),
      ]);
      final frame = await show(tester, pitch: 50);
      final expected = frame.positionOfClip(
        frame.clipOf(coordinate, altitude: 500),
      );
      final center = at(tester, key, const Offset(10, 10));
      expect((center - expected).distance, lessThan(0.01));
      final flat = frame.positionOfClip(frame.clipOf(coordinate));
      expect((center - flat).distance, greaterThan(1));
    });

    testWidgets('removing the markers removes their list', (tester) async {
      await pumpMarkers(tester, [
        const MapigradeMarker(coordinate: coordinate, child: SizedBox()),
      ]);
      await show(tester);
      expect(map.markerLists, hasLength(1));
      await pumpMarkers(tester, []);
      await tester.pumpWidget(const SizedBox());
      expect(map.markerLists, isEmpty);
    });
  });

  group('placement', () {
    testWidgets('a child isn\'t rebuilt while frames change, and follows '
        'them', (tester) async {
      var builds = 0;
      const key = Key('pin');
      await pumpMarkers(tester, [
        MapigradeMarker(
          coordinate: const LatLng(48.201, 16.371),
          alignment: Alignment.bottomCenter,
          child: Builder(
            builder: (context) {
              builds++;
              return const SizedBox(key: key, width: 20, height: 30);
            },
          ),
        ),
      ]);
      for (var i = 0; i < 5; ++i) {
        final frame = await show(
          tester,
          center: LatLng(48.2, 16.37 + i * 0.001),
          pitch: 10.0 * i,
          bearing: 5.0 * i,
        );
        final expected = frame.project(const LatLng(48.201, 16.371))!;
        final bottomCenter = at(tester, key, const Offset(10, 30));
        expect((bottomCenter - expected).distance, lessThan(0.5));
        expect(boxOf(tester, key).size, const Size(20, 30));
      }
      expect(builds, 1);
    });

    testWidgets('overlapping markers paint in order of distance', (
      tester,
    ) async {
      const near = Key('near'), far = Key('far');
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: LatLng(48.1995, 16.37),
          child: SizedBox(key: near, width: 200, height: 200),
        ),
        const MapigradeMarker(
          coordinate: LatLng(48.2005, 16.37),
          child: SizedBox(key: far, width: 200, height: 200),
        ),
      ]);
      await show(tester, pitch: 60);
      final painted = markersOf(tester).paintedChildren;
      expect(painted, hasLength(2));
      expect(painted.first, same(boxOf(tester, far)));
      expect(painted.last, same(boxOf(tester, near)));
    });

    testWidgets('perspective scaling shrinks far upright markers', (
      tester,
    ) async {
      const constNear = Key('constNear'), constFar = Key('constFar');
      const scaledNear = Key('scaledNear'), scaledFar = Key('scaledFar');
      MapigradeMarker marker(Key key, LatLng at, bool scaled) =>
          MapigradeMarker(
            coordinate: at,
            scaleWithPerspective: scaled,
            child: SizedBox(key: key, width: 20, height: 20),
          );
      const nearPoint = LatLng(48.197, 16.37), farPoint = LatLng(48.206, 16.37);
      await pumpMarkers(tester, [
        marker(constNear, nearPoint, false),
        marker(constFar, farPoint, false),
        marker(scaledNear, nearPoint, true),
        marker(scaledFar, farPoint, true),
      ]);
      await show(tester, pitch: 60);
      double width(Key key) =>
          (at(tester, key, const Offset(20, 0)) - at(tester, key, Offset.zero))
              .distance;
      expect(width(constNear), closeTo(20, 1e-6));
      expect(width(constFar), closeTo(20, 1e-6));
      expect(width(scaledFar), lessThan(width(scaledNear)));
    });

    testWidgets('a marker is drawn once, in the copy nearest the center', (
      tester,
    ) async {
      const key = Key('pin');
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: LatLng(0, -179),
          child: SizedBox(key: key, width: 10, height: 10),
        ),
      ]);
      await show(tester, center: const LatLng(0, 179), zoom: 6);
      expect(markersOf(tester).paintedChildren, hasLength(1));
      expect(at(tester, key, const Offset(5, 5)).dx, greaterThan(200));
    });
  });

  group('alignment with the map', () {
    testWidgets('a ground marker\'s corners are the projections of its ground '
        'corners, and a tap on it reaches its child', (tester) async {
      const key = Key('arrow');
      var taps = 0;
      const coordinate = LatLng(48.199, 16.371);
      await pumpMarkers(tester, [
        MapigradeMarker(
          coordinate: coordinate,
          pitchAlignment: MarkerAlignment.map,
          rotationAlignment: MarkerAlignment.map,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox(key: key, width: 40, height: 20),
          ),
        ),
      ]);
      final frame = await show(tester, bearing: 90, pitch: 60);
      final world = mercator(coordinate.latitude, coordinate.longitude);
      final unit = 1 / worldSize(14);
      for (final corner in const [
        Offset(0, 0),
        Offset(40, 0),
        Offset(40, 20),
        Offset(0, 20),
      ]) {
        // The center of the child is at the coordinate; east is the child's
        // right and south its down.
        final groundWorld = world + (corner - const Offset(20, 10)) * unit;
        final ground = _latLngOf(groundWorld);
        final expected = frame.project(ground)!;
        expect(
          (at(tester, key, corner) - expected).distance,
          lessThan(0.5),
          reason: '$corner',
        );
      }
      // Pointing to north at bearing 90 is pointing left, and the pitch
      // shortens it.
      final top = at(tester, key, const Offset(20, 0));
      final bottom = at(tester, key, const Offset(20, 20));
      expect(top.dx, lessThan(bottom.dx));
      await tester.tapAt(frame.project(coordinate)!);
      expect(taps, 1);
    });

    testWidgets('an upright marker with rotation alignment map turns with '
        'the bearing', (tester) async {
      const key = Key('pin');
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: _center,
          rotationAlignment: MarkerAlignment.map,
          child: SizedBox(key: key, width: 20, height: 40),
        ),
      ]);
      await show(tester, bearing: 90, pitch: 60);
      final top = at(tester, key, const Offset(10, 0));
      final bottom = at(tester, key, const Offset(10, 40));
      // The top points to the map's north, which is to the left.
      expect(top.dx, lessThan(bottom.dx - 39));
      expect((top.dy - bottom.dy).abs(), lessThan(1e-6));
    });
  });

  testWidgets('markers outside a MapigradeMap throw a StateError', (
    tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MapigradeMarkers(
          markers: const [
            MapigradeMarker(coordinate: _center, child: SizedBox()),
          ],
        ),
      ),
    );
    expect(
      tester.takeException(),
      isA<StateError>().having(
        (e) => e.message,
        'message',
        contains('below a MapigradeMap'),
      ),
    );
  });

  group('altitude (add-marker-altitude D279-D282)', () {
    const coordinate = LatLng(48.201, 16.371);
    const key = Key('pin');

    test('the altitude is 0 by default and may be negative', () {
      expect(
        const MapigradeMarker(
          coordinate: coordinate,
          child: SizedBox(),
        ).altitude,
        0,
      );
      expect(
        const MapigradeMarker(
          coordinate: coordinate,
          altitude: -20,
          child: SizedBox(),
        ).altitude,
        -20,
      );
    });

    testWidgets('an altitude that isn\'t finite throws an ArgumentError that '
        'names the marker', (tester) async {
      for (final altitude in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        await pumpMarkers(tester, [
          const MapigradeMarker(coordinate: coordinate, child: SizedBox()),
          MapigradeMarker(
            coordinate: coordinate,
            altitude: altitude,
            child: const SizedBox(),
          ),
        ]);
        expect(
          tester.takeException(),
          isA<ArgumentError>().having(
            (e) => e.name,
            'name',
            'markers[1].altitude',
          ),
          reason: '$altitude',
        );
      }
    });

    testWidgets('a marker rebuilt with an altitude that isn\'t finite throws', (
      tester,
    ) async {
      await pumpMarkers(tester, [
        const MapigradeMarker(coordinate: coordinate, child: SizedBox()),
      ]);
      expect(tester.takeException(), isNull);
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: coordinate,
          altitude: double.infinity,
          child: SizedBox(),
        ),
      ]);
      expect(tester.takeException(), isA<ArgumentError>());
    });

    testWidgets('a raised upright marker is where the frame projects its '
        'point, above its ground position', (tester) async {
      map.onMarkerPositions = (frameId, list) => (
        points: Float64List.fromList([150, 220, 300]),
        version: map.markerVersions[list]!,
      );
      map.onFrameProject = (frameId, c) =>
          (x: 150.0, y: 220.0, elevation: 300.0);
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: coordinate,
          altitude: 200,
          alignment: Alignment.bottomCenter,
          child: SizedBox(key: key, width: 20, height: 30),
        ),
      ]);
      final frame = await show(tester, pitch: 60);
      final expected = frame.project(coordinate, altitude: 200)!;
      final bottomCenter = at(tester, key, const Offset(10, 30));
      expect((bottomCenter - expected).distance, lessThan(1e-6));
      final ground = frame.positionOfClip(
        frame.clipOf(coordinate, altitude: 300),
      );
      expect(bottomCenter.dy, lessThan(ground.dy - 1));
    });

    testWidgets('a raised marker on the map lies in the horizontal plane at '
        'its height', (tester) async {
      map.onFrameProject = (frameId, c) => (x: 0.0, y: 0.0, elevation: 500.0);
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: coordinate,
          altitude: 200,
          pitchAlignment: MarkerAlignment.map,
          rotationAlignment: MarkerAlignment.map,
          child: SizedBox(key: key, width: 40, height: 20),
        ),
      ]);
      final frame = await show(tester, bearing: 90, pitch: 60);
      final world = frame.clipOfWorldPoint(coordinate);
      final unit = 1 / worldSize(14);
      for (final corner in const [
        Offset(0, 0),
        Offset(40, 0),
        Offset(40, 20),
        Offset(0, 20),
      ]) {
        final point = world + (corner - const Offset(20, 10)) * unit;
        final expected = frame.positionOfClip(
          frame.clipOfWorld(point.dx, point.dy, 700),
        );
        expect(
          (at(tester, key, corner) - expected).distance,
          lessThan(0.01),
          reason: '$corner',
        );
      }
    });

    testWidgets('a raised marker above a coordinate below the widget is drawn '
        'and hit', (tester) async {
      const south = LatLng(48.185, 16.37);
      var taps = 0;
      await pumpMarkers(tester, [
        MapigradeMarker(
          coordinate: south,
          altitude: 1000,
          alignment: Alignment.bottomCenter,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox(key: key, width: 20, height: 20),
          ),
        ),
      ]);
      final frame = await show(tester, pitch: 60);
      expect(frame.project(south)!.dy, greaterThan(_size.height + 20));
      final raised = frame.project(south, altitude: 1000)!;
      expect(raised.dy, lessThan(_size.height));
      expect(markersOf(tester).paintedChildren, hasLength(1));
      await tester.tapAt(raised - const Offset(0, 10));
      expect(taps, 1);
    });

    testWidgets('a raised marker is ordered and scaled by its point', (
      tester,
    ) async {
      const raised = Key('raised'), ground = Key('ground');
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: coordinate,
          altitude: 1000,
          scaleWithPerspective: true,
          child: SizedBox(key: raised, width: 200, height: 200),
        ),
        const MapigradeMarker(
          coordinate: coordinate,
          scaleWithPerspective: true,
          child: SizedBox(key: ground, width: 200, height: 200),
        ),
      ]);
      final frame = await show(tester, pitch: 60);
      final painted = markersOf(tester).paintedChildren;
      expect(painted.last, same(boxOf(tester, raised)));
      final center = frame.centerWorld;
      final centerW = frame.clipOfWorld(center.dx, center.dy, 0).w;
      final expectedWidth =
          200 * centerW / frame.clipOf(coordinate, altitude: 1000).w;
      final width =
          (at(tester, raised, const Offset(200, 0)) -
                  at(tester, raised, Offset.zero))
              .distance;
      expect(width, closeTo(expectedWidth, 1e-6));
    });
  });

  group('hidden markers', () {
    testWidgets('a marker behind the camera or off screen isn\'t painted or '
        'hit, and keeps its State', (tester) async {
      var taps = 0;
      await pumpMarkers(tester, [
        MapigradeMarker(
          coordinate: const LatLng(48.2, 16.4),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const _Counter(),
          ),
        ),
        const MapigradeMarker(
          coordinate: LatLng(40, 16.37),
          child: SizedBox(width: 10, height: 10),
        ),
      ]);
      var frame = await show(tester, center: const LatLng(48.2, 16.4));
      expect(markersOf(tester).paintedChildren, hasLength(1));
      final state = tester.state<_CounterState>(find.byType(_Counter));
      // Behind the camera at pitch 80.
      frame = await show(tester, center: const LatLng(48.2, 16.4), pitch: 80);
      expect(frame.project(const LatLng(40, 16.37)), isNull);
      expect(markersOf(tester).paintedChildren, hasLength(1));
      // Off screen to the west.
      frame = await show(tester, center: const LatLng(48.2, 16.3));
      expect(markersOf(tester).paintedChildren, isEmpty);
      final hidden = frame.project(const LatLng(48.2, 16.4))!;
      await tester.tapAt(Offset(399, hidden.dy));
      expect(taps, 0);
      // Back on screen: the same State, and hit again.
      frame = await show(tester, center: const LatLng(48.2, 16.4));
      expect(tester.state<_CounterState>(find.byType(_Counter)), same(state));
      expect(state.inits, 1);
      await tester.tapAt(frame.project(const LatLng(48.2, 16.4))!);
      expect(taps, 1);
    });

    testWidgets('a marker beyond the ground that the frame draws isn\'t '
        'drawn', (tester) async {
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: LatLng(70, 16.37),
          child: SizedBox(width: 10, height: 10),
        ),
      ]);
      final frame = await show(tester, pitch: 85);
      expect(frame.withinDepth(frame.clipOf(const LatLng(70, 16.37))), isFalse);
      expect(markersOf(tester).paintedChildren, isEmpty);
    });
  });

  group('on a globe (globe-markers D437)', () {
    // The frame's positions of the markers in list order, as x and y pairs;
    // a null pair is a marker that the globe hides.
    void positions(List<Offset?> points) {
      map.onMarkerPositions = (frameId, list) => (
        points: Float64List.fromList([
          for (final p in points) ...[
            p?.dx ?? double.nan,
            p?.dy ?? double.nan,
            0,
          ],
        ]),
        version: map.markerVersions[list]!,
      );
    }

    double width(WidgetTester tester, Key key) =>
        (at(tester, key, const Offset(20, 0)) - at(tester, key, Offset.zero))
            .distance;

    testWidgets('an upright marker is at its position on the globe, where the '
        'Mercator matrix has it behind the camera', (tester) async {
      const key = Key('pin');
      positions([const Offset(150, 220)]);
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: LatLng(40, 16.37),
          alignment: Alignment.bottomCenter,
          child: SizedBox(key: key, width: 20, height: 30),
        ),
      ]);
      final frame = await show(tester, pitch: 80, globe: true);
      expect(frame.withinDepth(frame.clipOf(const LatLng(40, 16.37))), isFalse);
      final bottomCenter = at(tester, key, const Offset(10, 30));
      expect((bottomCenter - const Offset(150, 220)).distance, lessThan(1e-6));
    });

    testWidgets('a marker that the globe hides isn\'t painted or hit, and '
        'keeps its State', (tester) async {
      var taps = 0;
      await pumpMarkers(tester, [
        MapigradeMarker(
          coordinate: _center,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const _Counter(),
          ),
        ),
      ]);
      positions([null]);
      await show(tester, globe: true);
      expect(markersOf(tester).paintedChildren, isEmpty);
      final state = tester.state<_CounterState>(find.byType(_Counter));
      await tester.tapAt(const Offset(200, 300));
      expect(taps, 0);
      positions([const Offset(200, 300)]);
      await show(tester, globe: true);
      expect(markersOf(tester).paintedChildren, hasLength(1));
      expect(tester.state<_CounterState>(find.byType(_Counter)), same(state));
      expect(state.inits, 1);
      await tester.tapAt(const Offset(200, 300));
      expect(taps, 1);
    });

    testWidgets('a raised marker and a marker on the map aren\'t drawn', (
      tester,
    ) async {
      positions([const Offset(100, 100), const Offset(200, 200)]);
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: _center,
          altitude: 1000,
          child: SizedBox(width: 20, height: 20),
        ),
        const MapigradeMarker(
          coordinate: _center,
          pitchAlignment: MarkerAlignment.map,
          child: SizedBox(width: 20, height: 20),
        ),
      ]);
      await show(tester, globe: true);
      expect(markersOf(tester).paintedChildren, isEmpty);
    });

    testWidgets('perspective scaling draws markers at their child\'s size', (
      tester,
    ) async {
      const near = Key('near'), edge = Key('edge');
      positions([const Offset(200, 300), const Offset(200, 20)]);
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: _center,
          scaleWithPerspective: true,
          child: SizedBox(key: near, width: 20, height: 20),
        ),
        const MapigradeMarker(
          coordinate: LatLng(60, 16.37),
          scaleWithPerspective: true,
          child: SizedBox(key: edge, width: 20, height: 20),
        ),
      ]);
      await show(tester, pitch: 60, globe: true);
      expect(width(tester, near), closeTo(20, 1e-6));
      expect(width(tester, edge), closeTo(20, 1e-6));
    });

    testWidgets('overlapping markers paint in list order', (tester) async {
      const first = Key('first'), second = Key('second');
      positions([const Offset(200, 300), const Offset(210, 310)]);
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: LatLng(48.1995, 16.37),
          child: SizedBox(key: first, width: 200, height: 200),
        ),
        const MapigradeMarker(
          coordinate: LatLng(48.2005, 16.37),
          child: SizedBox(key: second, width: 200, height: 200),
        ),
      ]);
      await show(tester, pitch: 60, globe: true);
      final painted = markersOf(tester).paintedChildren;
      expect(painted, hasLength(2));
      expect(painted.first, same(boxOf(tester, first)));
      expect(painted.last, same(boxOf(tester, second)));
    });

    testWidgets('rotation alignment map turns a marker by the camera\'s '
        'bearing', (tester) async {
      const key = Key('arrow');
      positions([const Offset(200, 300)]);
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: _center,
          rotationAlignment: MarkerAlignment.map,
          child: SizedBox(key: key, width: 20, height: 20),
        ),
      ]);
      await show(tester, bearing: 90, globe: true);
      final right =
          at(tester, key, const Offset(20, 0)) - at(tester, key, Offset.zero);
      expect((right - const Offset(0, -20)).distance, lessThan(1e-6));
    });

    testWidgets('a raised marker is drawn again when the frame draws '
        'Mercator', (tester) async {
      const key = Key('raised');
      positions([const Offset(200, 300)]);
      await pumpMarkers(tester, [
        const MapigradeMarker(
          coordinate: _center,
          altitude: 1000,
          alignment: Alignment.bottomCenter,
          child: SizedBox(key: key, width: 20, height: 30),
        ),
      ]);
      await show(tester, pitch: 40, globe: true);
      expect(markersOf(tester).paintedChildren, isEmpty);
      final frame = await show(tester, pitch: 40);
      expect(markersOf(tester).paintedChildren, hasLength(1));
      final expected = frame.project(_center, altitude: 1000)!;
      final bottomCenter = at(tester, key, const Offset(10, 30));
      expect((bottomCenter - expected).distance, lessThan(0.5));
    });
  });
}

LatLng _latLngOf(Offset world) {
  final n = math.pi - 2 * math.pi * world.dy;
  return LatLng(
    180 / math.pi * math.atan(0.5 * (math.exp(n) - math.exp(-n))),
    world.dx * 360 - 180,
  );
}

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int inits = 0;

  @override
  void initState() {
    super.initState();
    inits++;
  }

  @override
  Widget build(BuildContext context) => const SizedBox(width: 30, height: 30);
}
