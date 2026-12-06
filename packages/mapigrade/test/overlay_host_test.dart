// Unit tests of OverlayHost against a map controller without a native map:
// what each change of an overlay sends (designs D334, D338 and D339 of the
// add-style-overlay change).
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/mapigrade_exception.dart';
import 'package:mapigrade/src/overlay_host.dart';
import 'package:mapigrade/src/overlay_placement.dart';
import 'package:mapigrade/src/style_overlay/overlay_source.dart';
import 'package:mapigrade/src/texture/map_texture_controller.dart';

import 'map/fake_map_controller.dart';

const _belowLabels = OverlayPlacement.belowLabels();

Map<String, Object?> _line(
  String id, {
  String source = 'route',
  Map<String, Object?>? paint,
  Object? filter,
  int? minzoom,
  String type = 'line',
}) => {
  'id': id,
  'type': type,
  'source': source,
  'paint': ?paint,
  'filter': ?filter,
  'minzoom': ?minzoom,
};

void main() {
  late FakeMapController map;
  late List<MapigradeException> errors;
  late OverlayHost host;
  final data = <String, Object?>{'type': 'FeatureCollection', 'features': []};

  setUp(() {
    map = FakeMapController();
    errors = [];
    host = OverlayHost(report: errors.add);
  });

  OverlayRegistration overlay({
    Map<String, OverlaySource>? sources,
    List<Map<String, Object?>>? layers,
    Set<String> imageIds = const {},
    OverlayPlacement placement = _belowLabels,
    int childIndex = 0,
  }) => host.register(childIndex: childIndex)
    ..update(
      sources: sources ?? {'route': OverlaySource.geoJsonMap(data)},
      layers: layers ?? [_line('route-line')],
      imageIds: imageIds,
      placement: placement,
    );

  group('sending', () {
    test('an overlay updated before the map exists is sent when it does, the '
        'source before the layers', () {
      overlay(placement: const OverlayPlacement.belowLayer('water'));
      expect(map.overlayLog, isEmpty);

      host.attach(map);
      expect(map.overlayLog, ['set_source 1 route', 'set_layers 1']);
      final source = map.overlayCalls.first;
      expect(source.geoJson, isTrue);
      expect(jsonDecode(utf8.decode(source.data!)), data);
      expect((jsonDecode(source.json!) as Map)['type'], 'geojson');
      final layers = map.overlayCalls.last;
      expect(jsonDecode(layers.json!), [_line('route-line')]);
      expect((layers.placementKind, layers.below), (1, 'water'));
      expect((layers.child, layers.seq), (0, 0));
    });

    test('a registration without an update sends nothing', () {
      host.attach(map);
      host.register(childIndex: 0)
        ..childIndex = 2
        ..remove();
      expect(map.overlayLog, isEmpty);
    });

    test('an update with equal arguments sends nothing', () {
      host.attach(map);
      final registration = overlay(
        sources: {
          'route': OverlaySource.geoJsonMap(data, options: {'cluster': true}),
          'tiles': const OverlaySource.json({
            'type': 'raster',
            'tileSize': 256,
          }),
        },
        layers: [
          _line('route-line', paint: {'line-width': 2}),
        ],
      );
      map.overlayLog.clear();

      registration.update(
        sources: {
          'route': OverlaySource.geoJsonMap(data, options: {'cluster': true}),
          'tiles': const OverlaySource.json({
            'tileSize': 256,
            'type': 'raster',
          }),
        },
        layers: [
          _line('route-line', paint: {'line-width': 2}),
        ],
        placement: const OverlayPlacement.belowLabels(),
      );
      expect(map.overlayLog, isEmpty);
    });

    test('GeoJSON data that is another object is sent without the layers', () {
      host.attach(map);
      final registration = overlay();
      map.overlayLog.clear();

      final bytes = Uint8List.fromList(utf8.encode('{"type":"Point"}'));
      registration.update(
        sources: {'route': OverlaySource.geoJsonBytes(bytes)},
        layers: [_line('route-line')],
        placement: _belowLabels,
      );
      expect(map.overlayLog, ['set_source 1 route']);
      expect(map.overlayCalls.last.data, same(bytes));
    });

    test('changed options of a GeoJSON source send its JSON without data', () {
      host.attach(map);
      final registration = overlay();
      map.overlayLog.clear();

      registration.update(
        sources: {
          'route': OverlaySource.geoJsonMap(data, options: {'cluster': true}),
        },
        layers: [_line('route-line')],
        placement: _belowLabels,
      );
      expect(map.overlayLog, ['set_source 1 route']);
      expect(map.overlayCalls.last.data, isNull);
      expect((jsonDecode(map.overlayCalls.last.json!) as Map)['cluster'], true);
    });

    test('a source that the overlay no longer has is removed after the '
        'layers are set', () {
      host.attach(map);
      final registration = overlay(
        sources: {
          'route': OverlaySource.geoJsonMap(data),
          'stops': OverlaySource.geoJsonMap(data),
        },
        layers: [
          _line('route-line'),
          _line('stops-line', source: 'stops'),
        ],
      );
      map.overlayLog.clear();

      registration.update(
        sources: {'route': OverlaySource.geoJsonMap(data)},
        layers: [_line('route-line')],
        placement: _belowLabels,
      );
      expect(map.overlayLog, ['set_layers 1', 'remove_source 1 stops']);
    });

    test('a placement or child index change sends the layers', () {
      host.attach(map);
      final registration = overlay();
      map.overlayLog.clear();

      registration.update(
        sources: {'route': OverlaySource.geoJsonMap(data)},
        layers: [_line('route-line')],
        placement: const OverlayPlacement.top(),
      );
      registration.childIndex = 3;
      registration.childIndex = 3;
      expect(map.overlayLog, ['set_layers 1', 'set_layers 1']);
      expect(map.overlayCalls.last.placementKind, 2);
      expect(map.overlayCalls.last.child, 3);
    });

    test('remove removes an overlay that was sent, once', () {
      host.attach(map);
      final registration = overlay();
      map.overlayLog.clear();
      registration
        ..remove()
        ..remove()
        ..update(sources: {}, layers: [], placement: _belowLabels);
      expect(map.overlayLog, ['remove 1']);
    });

    test('another map gets every overlay, and a detached host sends '
        'nothing', () {
      host.attach(map);
      final registration = overlay();
      host.attach(map);
      expect(map.overlayLog, hasLength(2));

      final other = FakeMapController();
      host.attach(other);
      expect(other.overlayLog, ['set_source 1 route', 'set_layers 1']);

      host.detach();
      registration.update(
        sources: {'route': OverlaySource.geoJsonMap(data)},
        layers: [
          _line('route-line', paint: {'line-width': 3}),
        ],
        placement: _belowLabels,
      );
      expect(other.overlayLog, hasLength(2));
    });

    test('a failed call is reported as a render exception that names the '
        'call, and a disposed map is not reported', () {
      host.attach(map);
      map.overlayFailure = const MapTextureException('bad source');
      final registration = overlay();
      expect(errors, hasLength(2));
      expect(errors.first, isA<MapigradeRenderException>());
      expect(
        errors.first.message,
        allOf(
          contains('map_texture_overlay_set_source'),
          contains('route'),
          contains('bad source'),
        ),
      );

      errors.clear();
      map.overlayFailure = const MapTextureDisposedException();
      registration.remove();
      expect(errors, isEmpty);
    });
  });

  group('layer changes (D338)', () {
    late OverlayRegistration registration;

    void update(List<Map<String, Object?>> layers) => registration.update(
      sources: {'route': OverlaySource.geoJsonMap(data)},
      layers: layers,
      placement: _belowLabels,
    );

    setUp(() {
      host.attach(map);
      registration = overlay(
        layers: [
          _line('casing', paint: {'line-width': 6, 'line-color': '#fff'}),
          _line('route-line', paint: {'line-width': 4}, minzoom: 5),
        ],
      );
      map.overlayLog.clear();
      map.overlayCalls.clear();
    });

    test('changed paint, filter and zoom members set properties of the '
        'layer, with null for a member that it no longer has', () {
      update([
        _line('casing', paint: {'line-width': 6, 'line-color': '#fff'}),
        _line(
          'route-line',
          paint: {'line-opacity': 0.5},
          filter: ['==', 'kind', 'a'],
        ),
      ]);
      expect(map.overlayLog, ['set_layer_properties 1 route-line']);
      final call = map.overlayCalls.single;
      expect(jsonDecode(call.properties!), {
        'line-width': null,
        'line-opacity': 0.5,
        'filter': ['==', 'kind', 'a'],
        'minzoom': null,
      });
      expect(
        jsonDecode(call.json!),
        _line(
          'route-line',
          paint: {'line-opacity': 0.5},
          filter: ['==', 'kind', 'a'],
        ),
      );
    });

    test('a layout change and a removed paint member set properties', () {
      update([
        {
          ..._line('casing', paint: {'line-width': 6, 'line-color': '#fff'}),
          'layout': {'line-cap': 'round'},
        },
        {'id': 'route-line', 'type': 'line', 'source': 'route', 'minzoom': 5},
      ]);
      expect(map.overlayLog, [
        'set_layer_properties 1 casing',
        'set_layer_properties 1 route-line',
      ]);
      expect(jsonDecode(map.overlayCalls.first.properties!), {
        'line-cap': 'round',
      });
      expect(jsonDecode(map.overlayCalls.last.properties!), {
        'line-width': null,
      });
    });

    test('a change of type or source sends the layers', () {
      update([
        _line('casing', paint: {'line-width': 6, 'line-color': '#fff'}),
        _line('route-line', paint: {'line-width': 4}, minzoom: 5, type: 'fill'),
      ]);
      expect(map.overlayLog, ['set_layers 1']);
    });

    test('an added, removed or reordered layer sends the layers', () {
      final casing = _line(
        'casing',
        paint: {'line-width': 6, 'line-color': '#fff'},
      );
      final line = _line('route-line', paint: {'line-width': 4}, minzoom: 5);
      update([line, casing]);
      update([line]);
      update([line, _line('arrows')]);
      expect(map.overlayLog, ['set_layers 1', 'set_layers 1', 'set_layers 1']);
    });

    test('a property change with a placement change sets the properties and '
        'then the layers', () {
      registration.update(
        sources: {'route': OverlaySource.geoJsonMap(data)},
        layers: [
          _line('casing', paint: {'line-width': 8, 'line-color': '#fff'}),
          _line('route-line', paint: {'line-width': 4}, minzoom: 5),
        ],
        placement: const OverlayPlacement.top(),
      );
      expect(map.overlayLog, ['set_layer_properties 1 casing', 'set_layers 1']);
    });

    test('a layer that the application changes in place is compared with '
        'what was sent', () {
      final layer = _line('only', paint: {'line-width': 1});
      update([layer]);
      map.overlayLog.clear();
      (layer['paint']! as Map)['line-width'] = 2;
      update([layer]);
      expect(map.overlayLog, ['set_layer_properties 1 only']);
    });
  });

  group('images', () {
    final pixels = Uint8List(16);

    test('an image is sent when its pixels are set, before the sources, and '
        'removed when the overlay no longer has its ID', () {
      final registration = overlay(imageIds: {'pin'});
      registration.setImage(
        'pin',
        pixels: pixels,
        width: 2,
        height: 2,
        pixelRatio: 2,
        sdf: true,
      );
      host.attach(map);
      expect(map.overlayLog, [
        'set_image 1 pin',
        'set_source 1 route',
        'set_layers 1',
      ]);
      final call = map.overlayCalls.first;
      expect(call.data, same(pixels));
      expect(
        (call.width, call.height, call.pixelRatio, call.sdf),
        (2, 2, 2.0, true),
      );

      map.overlayLog.clear();
      registration.update(
        sources: {'route': OverlaySource.geoJsonMap(data)},
        layers: [_line('route-line')],
        placement: _belowLabels,
      );
      expect(map.overlayLog, ['remove_image 1 pin']);
    });

    test('pixels for an ID that the overlay does not have are not sent', () {
      host.attach(map);
      final registration = overlay();
      map.overlayLog.clear();
      registration.setImage(
        'pin',
        pixels: pixels,
        width: 2,
        height: 2,
        pixelRatio: 1,
        sdf: false,
      );
      expect(map.overlayLog, isEmpty);
    });

    test('new pixels of an image replace it', () {
      host.attach(map);
      final registration = overlay(imageIds: {'pin'});
      for (var i = 0; i < 2; i++) {
        registration.setImage(
          'pin',
          pixels: pixels,
          width: 2,
          height: 2,
          pixelRatio: 1,
          sdf: false,
        );
      }
      expect(map.overlayCallsOf('set_image'), hasLength(2));
      expect(map.overlayCallsOf('remove_image'), isEmpty);
    });
  });

  group('IDs (D334)', () {
    test('an overlay with an ID of another overlay waits, and is an error '
        'while the other overlay has the ID', () {
      host.attach(map);
      final first = overlay();
      map.overlayLog.clear();

      for (final (kind, second) in [
        ('source', overlay(layers: [])),
        (
          'layer',
          overlay(
            sources: {'other': OverlaySource.geoJsonMap(data)},
            layers: [_line('route-line', source: 'other')],
          ),
        ),
      ]) {
        expect(second.isWaiting, isTrue);
        expect(map.overlayLog, isEmpty);
        expect(
          second.claimWaiting,
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              allOf(
                contains('the $kind ID'),
                contains(kind == 'source' ? '"route"' : '"route-line"'),
              ),
            ),
          ),
        );
        second.remove();
      }
      expect(map.overlayLog, isEmpty);
      expect(first.isWaiting, isFalse);
    });

    test('an image ID of another overlay makes the overlay wait', () {
      overlay(imageIds: {'pin'});
      final second = overlay(sources: {}, layers: [], imageIds: {'pin'});
      expect(second.isWaiting, isTrue);
      expect(
        second.claimWaiting,
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('the image ID "pin"'),
          ),
        ),
      );
    });

    test('a source and a layer can have the same ID', () {
      final registration = overlay(layers: [_line('route')]);
      expect(registration.isWaiting, isFalse);
    });

    test('a waiting overlay is sent once the other overlay is removed, as '
        'for a widget that is replaced in one frame after its replacement '
        'was inserted', () {
      host.attach(map);
      final first = overlay();
      final second = overlay();
      map.overlayLog.clear();

      first.remove();
      second.claimWaiting();
      expect(second.isWaiting, isFalse);
      expect(map.overlayLog, [
        'remove 1',
        'set_source 2 route',
        'set_layers 2',
      ]);
      expect(host.hasLayer('route-line'), isTrue);
    });

    test('an overlay that released its IDs lets another take them, as for a '
        'widget that is deactivated before its replacement is inserted', () {
      host.attach(map);
      final first = overlay();
      map.overlayLog.clear();

      first.release();
      final second = overlay();
      expect(second.isWaiting, isFalse);
      first.remove();
      expect(map.overlayLog, [
        'set_source 2 route',
        'set_layers 2',
        'remove 1',
      ]);
      expect(host.hasLayer('route-line'), isTrue);
    });

    test('an overlay that released its IDs takes them again, or waits when '
        'another overlay took one', () {
      final first = overlay();
      first
        ..release()
        ..retake();
      expect(first.isWaiting, isFalse);
      expect(overlay().isWaiting, isTrue);

      final moved = overlay(sources: {}, layers: [_line('moved')])..release();
      overlay(sources: {}, layers: [_line('moved')]);
      moved.retake();
      expect(moved.isWaiting, isTrue);
    });

    test('an overlay that gives up an ID in an update lets another take '
        'it', () {
      final first = overlay();
      first.update(sources: {}, layers: [], placement: _belowLabels);
      expect(host.hasLayer('route-line'), isFalse);
      expect(overlay().isWaiting, isFalse);
    });

    test('hasLayer names the layers of the overlays', () {
      expect(host.hasLayer('route-line'), isFalse);
      final registration = overlay();
      expect(host.hasLayer('route-line'), isTrue);
      expect(host.hasLayer('route'), isFalse);
      registration.remove();
      expect(host.hasLayer('route-line'), isFalse);
    });
  });

  group('exceptionOf', () {
    test('maps each failure of the map to its exception', () {
      for (final (status, failure) in [
        (0, MapigradeOverlayFailure.idConflict),
        (1, MapigradeOverlayFailure.sourceMissing),
        (2, MapigradeOverlayFailure.anchorMissing),
        (3, MapigradeOverlayFailure.rejected),
      ]) {
        expect(
          host.exceptionOf(OverlayFailed(status, 'x', 'the message')),
          MapigradeOverlayException(failure, 'x', 'the message'),
        );
      }
    });

    test('a missing source that an overlay of the host has is no failure', () {
      overlay();
      expect(host.exceptionOf(const OverlayFailed(1, 'route', 'm')), isNull);
      expect(host.exceptionOf(const OverlayFailed(0, 'route', 'm')), isNotNull);
    });
  });
}
