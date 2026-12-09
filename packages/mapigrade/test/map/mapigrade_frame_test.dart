import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mapigrade/src/map/mapigrade_frame.dart';

import 'fake_map_controller.dart';
import 'test_matrix.dart';

void main() {
  test('the center projects to the middle of the frame', () {
    final frame = testFrame(pitch: 45, bearing: 30);
    final p = frame.project(const LatLng(48.2, 16.37))!;
    expect(p.dx, closeTo(200, 1e-6));
    expect(p.dy, closeTo(300, 1e-6));
  });

  for (final pitch in [0.0, 45.0, 80.0]) {
    test('a coordinate round-trips within 0.5 pixels at pitch $pitch', () {
      final frame = testFrame(pitch: pitch, bearing: 20);
      for (final position in [
        const Offset(200, 300),
        const Offset(10, 590),
        const Offset(390, 400),
        const Offset(50, 320),
      ]) {
        final coordinate = frame.unproject(position);
        expect(coordinate, isNotNull, reason: '$position');
        final back = frame.project(coordinate!)!;
        expect((back - position).distance, lessThan(0.5), reason: '$position');
      }
    });
  }

  test('a scale of 512 * 2^zoom pixels per world at pitch 0', () {
    final frame = testFrame(center: const LatLng(0, 0), zoom: 2);
    // 90 degrees of longitude is a quarter of a 2048-pixel world.
    final p = frame.project(const LatLng(0, 90))!;
    expect(p.dx - 200, closeTo(512, 1e-6));
  });

  test('a coordinate behind the camera has no position', () {
    final frame = testFrame(pitch: 80);
    // At pitch 80 the camera is south of the center; far south of it is
    // behind the camera.
    expect(frame.project(const LatLng(40, 16.37)), isNull);
    expect(frame.project(const LatLng(48.21, 16.37)), isNotNull);
  });

  test('a position above the horizon has no coordinate', () {
    final frame = testFrame(pitch: 80);
    expect(frame.unproject(const Offset(200, 0)), isNull);
    expect(frame.unproject(const Offset(200, 599)), isNotNull);
  });

  test('the copy of the world nearest the center is chosen', () {
    final frame = testFrame(center: const LatLng(0, 179), zoom: 6);
    final east = frame.project(const LatLng(0, -179))!;
    final west = frame.project(const LatLng(0, 177))!;
    // -179 is 2 degrees east of the center, across the antimeridian.
    expect(east.dx - 200, closeTo(200 - west.dx, 1e-6));
    expect(east.dx, greaterThan(200));
    final back = frame.unproject(east)!;
    expect(back.longitude, closeTo(-179, 1e-9));
  });

  group('on the drawn ground (terrain-markers D262, D263)', () {
    const summit = LatLng(48.21, 16.37);

    test('a coordinate converts to where the map draws it', () {
      final ground = FakeMapController()
        ..onFrameProject = (frameId, coordinate) {
          expect(frameId, 7);
          return (x: 123.0, y: 45.0, elevation: 800.0);
        };
      final frame = testFrame(pitch: 60, id: 7, ground: ground);
      expect(frame.project(summit), const Offset(123, 45));
    });

    test('an altitude is above the drawn ground', () {
      final ground = FakeMapController()
        ..onFrameProject = (_, _) => (x: 123.0, y: 45.0, elevation: 800.0);
      final frame = testFrame(pitch: 60, ground: ground);
      final expected = frame.positionOfClip(
        frame.clipOf(summit, altitude: 850),
      );
      final p = frame.project(summit, altitude: 50)!;
      expect((p - expected).distance, lessThan(1e-9));
    });

    test('a coordinate behind the camera has no position', () {
      final ground = FakeMapController()
        ..onFrameProject = (_, _) => (x: 1.0, y: 2.0, elevation: 0.0);
      final frame = testFrame(pitch: 80, ground: ground);
      expect(frame.project(const LatLng(47, 16.37)), isNull);
    });

    test('a position converts to the coordinate on the drawn ground', () {
      final ground = FakeMapController()
        ..onFrameUnproject = (frameId, position) => summit;
      final frame = testFrame(pitch: 60, ground: ground);
      expect(frame.unproject(const Offset(200, 300)), summit);
    });

    test('without a result from the map, a position below the horizon uses '
        'the plane at altitude 0', () {
      final plain = testFrame(pitch: 60);
      final frame = testFrame(pitch: 60, ground: FakeMapController());
      const position = Offset(200, 400);
      expect(frame.unproject(position), plain.unproject(position));
    });

    test('a position above the horizon has no coordinate', () {
      final frame = testFrame(pitch: 85, ground: FakeMapController());
      expect(frame.unproject(const Offset(200, 1)), isNull);
    });
  });

  group('on a globe (globe-markers D435)', () {
    const madrid = LatLng(40.4168, -3.7038);

    test('a coordinate converts to where the map draws it, even where the '
        'Mercator matrix has it behind the camera', () {
      final ground = FakeMapController()
        ..onFrameProject = (frameId, coordinate) {
          expect(frameId, 7);
          return (x: 123.0, y: 45.0, elevation: 0.0);
        };
      final frame = testFrame(pitch: 80, id: 7, globe: true, ground: ground);
      expect(frame.project(const LatLng(47, 16.37)), const Offset(123, 45));
    });

    test('a coordinate that the globe hides has no position', () {
      final ground = FakeMapController()
        ..onFrameProject = (_, _) =>
            (x: double.nan, y: double.nan, elevation: 0.0);
      final frame = testFrame(globe: true, ground: ground);
      expect(frame.project(madrid), isNull);
    });

    test('an altitude other than 0 has no position', () {
      final ground = FakeMapController()
        ..onFrameProject = (_, _) => (x: 123.0, y: 45.0, elevation: 0.0);
      final frame = testFrame(globe: true, ground: ground);
      expect(frame.project(madrid, altitude: 1000), isNull);
      expect(frame.project(madrid, altitude: -5), isNull);
    });

    test('a position converts to the coordinate on the globe', () {
      final ground = FakeMapController()..onFrameUnproject = (_, _) => madrid;
      final frame = testFrame(globe: true, ground: ground);
      expect(frame.unproject(const Offset(10, 20)), madrid);
    });

    test('a position outside the globe has no coordinate, without the plane '
        'at altitude 0', () {
      final frame = testFrame(globe: true, ground: FakeMapController());
      expect(frame.unproject(const Offset(200, 400)), isNull);
    });

    test('without a map, nothing converts', () {
      final frame = testFrame(globe: true);
      expect(frame.project(madrid), isNull);
      expect(frame.unproject(const Offset(200, 300)), isNull);
    });

    test('a globe frame differs from the same Mercator frame', () {
      expect(testFrame(globe: true), isNot(testFrame()));
      expect(testFrame(globe: true), testFrame(globe: true));
    });
  });
}
