// Covers `test/native/core/overlay_test.cpp`, and the OverlayLayersOf,
// OverlayLayerPropertiesOf, InvalidOverlaySource and OverlayImageOf tests of
// `test/native/core/abi_conversion_test.cpp`.
//
// The Dart parsers decode JSON with jsonDecode and encode each layer and
// property value again with jsonEncode, so the expected JSON text has no
// spaces, and of members with the same key only the last one is kept.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/texture/overlay/overlay.dart';

import 'style_layer_fixtures.dart';

const belowLabels = Placement(PlacementKind.belowLabels);
const top = Placement(PlacementKind.top);

Placement belowLayer(String id) => Placement(PlacementKind.belowLayer, id);

int indexOf(List<StyleLayer> layers, String id) =>
    layers.indexWhere((layer) => layer.id == id);

// Checks that [anchor] is a layer after every non-symbol layer and before
// every label of [layers].
void expectBelowLabelsAnchor(List<StyleLayer> layers, String anchor) {
  final index = indexOf(layers, anchor);
  expect(index, greaterThanOrEqualTo(0));
  for (var i = 0; i < layers.length; ++i) {
    if (layers[i].type != 'symbol') expect(i, lessThan(index));
  }
  expect(layers[index].type, 'symbol');
}

List<String> layerIdsOf(int id, int count) => [
  for (var i = 0; i < count; ++i) 'o$id-$i',
];

OverlayLayout layout(
  int id,
  int order, [
  int layers = 2,
  Placement placement = belowLabels,
]) => OverlayLayout(id, OrderKey(order, id), placement, layerIdsOf(id, layers));

OverlayLayout withOrder(OverlayLayout overlay, OrderKey order) =>
    OverlayLayout(overlay.id, order, overlay.placement, overlay.layerIds);

OverlayLayout withLayers(OverlayLayout overlay, List<String> layerIds) =>
    OverlayLayout(overlay.id, overlay.order, overlay.placement, layerIds);

LayerPlan plan(List<StyleLayer> current, List<OverlayLayout> overlays) =>
    planLayers(current, {
      for (final overlay in overlays) ...overlay.layerIds,
    }, overlays);

// Applies [plan] to [current] as the map's commands would, and returns the
// layer list that results.
List<StyleLayer> apply(
  List<StyleLayer> current,
  LayerPlan plan,
  List<OverlayLayout> overlays,
) {
  final layers = [...current];
  for (final step in plan.steps) {
    final overlay = overlays.where((o) => o.id == step.overlay).firstOrNull;
    expect(overlay, isNotNull);
    expect(step.index, lessThan(overlay!.layerIds.length));
    expect(overlay.layerIds[step.index], step.id);
    final present = indexOf(layers, step.id) >= 0;
    expect(present, step.action == LayerAction.move);
    layers.removeWhere((layer) => layer.id == step.id);
    final at = step.before.isEmpty
        ? layers.length
        : indexOf(layers, step.before);
    expect(at, greaterThanOrEqualTo(0));
    layers.insert(at, StyleLayer(step.id, 'line'));
  }
  return layers;
}

List<String> ids(List<StyleLayer> layers) => [
  for (final layer in layers) layer.id,
];

const style = [
  StyleLayer('background', 'background'),
  StyleLayer('water', 'fill'),
  StyleLayer('road', 'line'),
  StyleLayer('road_label', 'symbol'),
  StyleLayer('poi', 'symbol'),
];

List<String>? layerIdsIn(String layersJson) => overlayLayersOf(
  layersJson,
  PlacementKind.top.index,
  null,
)?.layers.map((layer) => layer.id).toList();

String? idOf(String layerJson) => layerIdsIn('[$layerJson]')?.single;

// A unicode escape, written apart so that no tool reads it as one.
const u = r'\u';

void main() {
  group('overlay placement', () {
    test('the below-labels anchor in Liberty', () {
      const liberty = libertyLayers;
      final anchor = computeAnchor(liberty, belowLabels);
      expect(anchor.missing, isFalse);
      // The 3D buildings, which are above the bridge layers that follow the
      // one-way arrows and below the last non-symbol layer boundary_disputed.
      expect(anchor.before, 'building-3d');
      expect(liberty[indexOf(liberty, anchor.before)].type, 'fill-extrusion');
      expect(
        indexOf(liberty, 'road_one_way_arrow'),
        lessThan(indexOf(liberty, 'bridge_motorway')),
      );
      expect(
        indexOf(liberty, 'bridge_motorway'),
        lessThan(indexOf(liberty, anchor.before)),
      );
      expect(
        indexOf(liberty, anchor.before),
        lessThan(indexOf(liberty, 'boundary_disputed')),
      );
    });

    test('below labels anchors on the first extrusion before the labels', () {
      const layers = [
        StyleLayer('road', 'line'),
        StyleLayer('arrow', 'symbol'),
        StyleLayer('building', 'fill'),
        StyleLayer('building-3d', 'fill-extrusion'),
        StyleLayer('bridge', 'line'),
        StyleLayer('towers-3d', 'fill-extrusion'),
        StyleLayer('boundary', 'line'),
        StyleLayer('label', 'symbol'),
      ];
      expect(computeAnchor(layers, belowLabels), const Anchor('building-3d'));
      // An extrusion among the labels is above the anchor and doesn't change
      // it.
      const extrusionAfter = [
        StyleLayer('road', 'line'),
        StyleLayer('label', 'symbol'),
        StyleLayer('building-3d', 'fill-extrusion'),
        StyleLayer('poi', 'symbol'),
      ];
      expect(
        computeAnchor(extrusionAfter, belowLabels),
        const Anchor('building-3d'),
      );
      // The last non-symbol layer is an extrusion: the overlay goes below it.
      const extrusionLast = [
        StyleLayer('road', 'line'),
        StyleLayer('building-3d', 'fill-extrusion'),
      ];
      expect(
        computeAnchor(extrusionLast, belowLabels),
        const Anchor('building-3d'),
      );
    });

    test('the below-labels anchor in Bright', () {
      const bright = brightLayers;
      final anchor = computeAnchor(bright, belowLabels);
      expect(anchor.missing, isFalse);
      expect(
        indexOf(bright, anchor.before),
        indexOf(bright, 'boundary_disputed') + 1,
      );
      expect(anchor.before, 'road_oneway');
      expectBelowLabelsAnchor(bright, anchor.before);
    });

    test('the below-labels anchor in Positron', () {
      const positron = positronLayers;
      final anchor = computeAnchor(positron, belowLabels);
      expect(anchor.missing, isFalse);
      expect(
        indexOf(positron, anchor.before),
        indexOf(positron, 'boundary_disputed') + 1,
      );
      expect(anchor.before, 'waterway_line_label');
      expectBelowLabelsAnchor(positron, anchor.before);
    });

    test('below labels with only symbol layers is below all', () {
      const layers = [StyleLayer('a', 'symbol'), StyleLayer('b', 'symbol')];
      expect(computeAnchor(layers, belowLabels), const Anchor('a'));
    });

    test('below labels without symbol layers is top', () {
      const layers = [StyleLayer('a', 'background'), StyleLayer('b', 'line')];
      expect(computeAnchor(layers, belowLabels), const Anchor());
      expect(computeAnchor(const [], belowLabels), const Anchor());
    });

    test('below layer anchors on that layer', () {
      expect(
        computeAnchor(libertyLayers, belowLayer('water')),
        const Anchor('water'),
      );
      expect(
        computeAnchor(libertyLayers, belowLayer('background')),
        const Anchor('background'),
      );
    });

    test('a missing below layer is top and missing', () {
      expect(
        computeAnchor(libertyLayers, belowLayer('road-label')),
        const Anchor('', true),
      );
      expect(
        computeAnchor(const [], belowLayer('water')),
        const Anchor('', true),
      );
    });

    test('top is the empty anchor', () {
      expect(computeAnchor(libertyLayers, top), const Anchor());
      expect(computeAnchor(const [], top), const Anchor());
    });
  });

  group('layer plans', () {
    test('a single overlay is added before the anchor', () {
      final overlays = [layout(1, 0)];
      final layerPlan = plan(style, overlays);
      expect(layerPlan.missingLayerIds, isEmpty);
      // From the top layer down, each before the one above it.
      expect(layerPlan.steps, const [
        LayerStep(LayerAction.add, 1, 1, 'o1-1', 'road_label'),
        LayerStep(LayerAction.add, 1, 0, 'o1-0', 'o1-1'),
      ]);
      final after = apply(style, layerPlan, overlays);
      expect(ids(after), [
        'background',
        'water',
        'road',
        'o1-0',
        'o1-1',
        'road_label',
        'poi',
      ]);
      expect(plan(after, overlays).steps, isEmpty);
    });

    test('overlays at the same anchor follow the order key', () {
      // Registered in the order 3, 1, 2; drawn in the order of their keys.
      final overlays = [layout(3, 30, 1), layout(1, 10, 1), layout(2, 20, 1)];
      var after = apply(style, plan(style, overlays), overlays);
      expect(ids(after), [
        'background',
        'water',
        'road',
        'o1-0',
        'o2-0',
        'o3-0',
        'road_label',
        'poi',
      ]);
      expect(plan(after, overlays).steps, isEmpty);
      // The same child index: the registration sequence number sets the
      // order.
      final sameChild = [layout(2, 5, 1), layout(1, 5, 1)];
      after = apply(style, plan(style, sameChild), sameChild);
      expect(ids(after), [
        'background',
        'water',
        'road',
        'o1-0',
        'o2-0',
        'road_label',
        'poi',
      ]);
    });

    test('an overlay added later goes between existing ones', () {
      final installed = [layout(1, 10), layout(3, 30)];
      final current = apply(style, plan(style, installed), installed);
      final overlays = [...installed, layout(2, 20)];
      final layerPlan = plan(current, overlays);
      // The layers in the style are neither added again nor moved.
      expect(layerPlan.steps, hasLength(2));
      for (final step in layerPlan.steps) {
        expect(step.action, LayerAction.add);
        expect(step.overlay, 2);
      }
      final after = apply(current, layerPlan, overlays);
      expect(ids(after), [
        'background',
        'water',
        'road',
        'o1-0',
        'o1-1',
        'o2-0',
        'o2-1',
        'o3-0',
        'o3-1',
        'road_label',
        'poi',
      ]);
      expect(plan(after, overlays).steps, isEmpty);
    });

    test('an order key change moves layers', () {
      final overlays = [layout(1, 10), layout(2, 20)];
      final current = apply(style, plan(style, overlays), overlays);
      overlays[0] = withOrder(overlays[0], const OrderKey(30, 1));
      final layerPlan = plan(current, overlays);
      expect(layerPlan.steps, hasLength(2));
      for (final step in layerPlan.steps) {
        expect(step.action, LayerAction.move);
        expect(step.overlay, 1);
      }
      final after = apply(current, layerPlan, overlays);
      expect(ids(after), [
        'background',
        'water',
        'road',
        'o2-0',
        'o2-1',
        'o1-0',
        'o1-1',
        'road_label',
        'poi',
      ]);
      expect(plan(after, overlays).steps, isEmpty);
    });

    test('overlays at different anchors are independent', () {
      final overlays = [
        layout(1, 10, 1),
        layout(2, 20, 1, belowLayer('water')),
        layout(3, 5, 1, top),
      ];
      var after = apply(style, plan(style, overlays), overlays);
      expect(ids(after), [
        'background',
        'o2-0',
        'water',
        'road',
        'o1-0',
        'road_label',
        'poi',
        'o3-0',
      ]);
      // A change at one anchor doesn't change the others.
      overlays.add(layout(4, 1, 1, top));
      final layerPlan = plan(after, overlays);
      expect(layerPlan.steps, const [
        LayerStep(LayerAction.add, 4, 0, 'o4-0', 'o3-0'),
      ]);
      after = apply(after, layerPlan, overlays);
      expect(ids(after), [
        'background',
        'o2-0',
        'water',
        'road',
        'o1-0',
        'road_label',
        'poi',
        'o4-0',
        'o3-0',
      ]);
    });

    test('a layer added to an overlay leaves the others in place', () {
      final overlays = [layout(1, 10)];
      var current = apply(style, plan(style, overlays), overlays);
      overlays[0] = withLayers(overlays[0], ['o1-0', 'o1-new', 'o1-1']);
      var layerPlan = plan(current, overlays);
      expect(layerPlan.steps, const [
        LayerStep(LayerAction.add, 1, 1, 'o1-new', 'o1-1'),
      ]);
      // The order of an overlay's layers changes: one layer is moved.
      current = apply(current, layerPlan, overlays);
      overlays[0] = withLayers(overlays[0], ['o1-new', 'o1-0', 'o1-1']);
      layerPlan = plan(current, overlays);
      expect(layerPlan.steps, hasLength(1));
      expect(ids(apply(current, layerPlan, overlays)), [
        'background',
        'water',
        'road',
        'o1-new',
        'o1-0',
        'o1-1',
        'road_label',
        'poi',
      ]);
    });

    test('overlay layers are ignored by placement', () {
      // An overlay's line layer on top of the style: the anchor is still the
      // first label, and the layer is moved there.
      final overlays = [layout(1, 10, 1)];
      final current = [...style, const StyleLayer('o1-0', 'line')];
      var layerPlan = plan(current, overlays);
      expect(layerPlan.steps, const [
        LayerStep(LayerAction.move, 1, 0, 'o1-0', 'road_label'),
      ]);
      // An overlay's layer can't be a belowLayer anchor.
      final below = [layout(1, 10, 1), layout(2, 20, 1, belowLayer('o1-0'))];
      layerPlan = plan(apply(current, layerPlan, overlays), below);
      expect(layerPlan.missingLayerIds, ['o1-0']);
      // A layer with an overlay's ID that the style has is a style layer.
      expect(planLayers(current, const {}, below).missingLayerIds, isEmpty);
    });

    test('a missing below layer is placed on top and reported', () {
      final overlays = [
        layout(1, 10, 1, belowLayer('road-label')),
        layout(2, 20, 1, belowLayer('road-label')),
        layout(3, 5, 1, top),
      ];
      final layerPlan = plan(style, overlays);
      expect(layerPlan.missingLayerIds, ['road-label']);
      final after = apply(style, layerPlan, overlays);
      expect(ids(after), [
        'background',
        'water',
        'road',
        'road_label',
        'poi',
        'o3-0',
        'o1-0',
        'o2-0',
      ]);
    });

    test('an overlay without layers gets no step', () {
      final overlays = [layout(1, 10, 0), layout(2, 20, 1)];
      final layerPlan = plan(style, overlays);
      expect(layerPlan.steps, hasLength(1));
      expect(layerPlan.steps.single.overlay, 2);
    });
  });

  // The C++ tests of the JSON scanner, adapted to the parsers that replace it.
  group('layer and property JSON', () {
    test('a JSON object array is split into objects', () {
      final empty = overlayLayersOf(' [ ] ', PlacementKind.top.index, null);
      expect(empty?.layers, isEmpty);
      final two = overlayLayersOf(
        r'''[{"id": "a", "filter": ["==", ["get", "r"], 0], "paint": {"line-color": "}]\""}} ,
      {"id":"b","layout":{}}] ''',
        PlacementKind.top.index,
        null,
      )?.layers;
      expect(two, hasLength(2));
      expect(two![0].json, startsWith('{'));
      expect(two[0].json, endsWith('}'));
      expect(two[0].json, contains('line-color'));
      expect(jsonDecode(two[0].json), {
        'id': 'a',
        'filter': [
          '==',
          ['get', 'r'],
          0,
        ],
        'paint': {'line-color': '}]"'},
      });
      expect(two[1].json, '{"id":"b","layout":{}}');
      for (final text in [
        '{}',
        '[1]',
        '[{"id": "a"}',
        '[{"id": "a"},]',
        '[{"id": "a"}] x',
        '',
      ]) {
        expect(layerIdsIn(text), isNull, reason: text);
      }
    });

    test('the string member id is found', () {
      expect(
        idOf(
          '''{"type": "line", "metadata": {"nested": {"id": "wrong"}},
            "ids": ["id"], "id": "route-casing", "paint": {"line-width": 2}}''',
        ),
        'route-casing',
      );
      expect(idOf('{"type": "line"}'), isNull);
      expect(idOf('{"id": 7}'), isNull);
      expect(idOf(r'{"id": "a\"b"}'), 'a"b');
      expect(idOf('{"${u}0069d": "x"}'), 'x');
      expect(idOf('{"id" "a"}'), isNull);
    });

    test('a JSON object array rejects truncated and trailing text', () {
      for (final text in [
        '[',
        '[ ] x',
        '[{"id": "a"},',
        '[{"id": "a"',
        '[{"id": "a", "b": "c}]',
        '[{"id": "a"} x]',
        '[{"id": "a"}',
      ]) {
        expect(layerIdsIn(text), isNull, reason: text);
      }
      expect(layerIdsIn('\t[\r\n{"id": "a"}\t,\r{"id": "b"}\n]\r\n'), [
        'a',
        'b',
      ]);
    });

    test('the string member id rejects malformed objects', () {
      for (final text in [
        '',
        '[]',
        '{a: 1}',
        '{"id"',
        '{"id" 1}',
        '{"id":',
        '{"x": {"y": 1',
        '{"x": "a"',
        '{"x": 1',
        '{"x": 1]}',
      ]) {
        expect(overlayLayerPropertiesOf(text), isNull, reason: text);
      }
      expect(idOf('{"id": 12}'), isNull);
      // Values that end at a space, a newline, a return, a tab or the end of
      // the object.
      expect(
        idOf('{"a": 1 , "b": 2\n, "c": 3\r, "d": 4\t, "e": [5], "id": "x"}'),
        'x',
      );
      expect(idOf('{"a": 1 "id": "x"}'), isNull);
    });

    test('JSON object members are read in order', () {
      expect(overlayLayerPropertiesOf(' { } '), isEmpty);
      // Of the two members "a", the last one's value is kept, at the first
      // one's position.
      expect(
        overlayLayerPropertiesOf(' {"a": 1, "b" : {"c": [1, "}"]}, "a": "x"} '),
        [('a', '"x"'), ('b', '{"c":[1,"}"]}')],
      );
      for (final text in [
        '',
        '[]',
        '{',
        '{} x',
        '{"a": 1} x',
        '{"a":}',
        '{"a": }',
        '{"a": 1,}',
        '{"a": 1',
        '{"a": [1}',
        '{"a" 1}',
        '{"a',
      ]) {
        expect(overlayLayerPropertiesOf(text), isNull, reason: text);
      }
    });

    test('JSON string values replace escapes', () {
      expect(idOf(r'{"id": "a\"\\\/\b\f\n\r\tz"}'), 'a"\\/\b\f\n\r\tz');
      // One, two, three and four bytes of UTF-8; a surrogate pair is one code
      // point; digits in either case.
      expect(
        idOf('{"id": "${u}0041${u}00e9${u}20AC${u}d83d${u}DE00"}'),
        'Aé€\u{1F600}',
      );
      // A surrogate without its pair stays a lone UTF-16 code unit.
      final high = String.fromCharCode(0xD83D);
      expect(idOf('{"id": "${u}d83dx"}'), '${high}x');
      expect(idOf('{"id": "${u}d83dxabcdef"}'), '${high}xabcdef');
      expect(idOf('{"id": "${u}d83d${u}0041"}'), '${high}A');
      expect(idOf('{"id": "${u}d83d${u}e000"}'), '$high');
      expect(idOf('{"id": "${u}d83d\\n"}'), '$high\n');
      expect(idOf('{"id": "${u}d83d\\nabcdef"}'), '$high\nabcdef');
      expect(idOf('{"id": "${u}d83d\\\\abcdef"}'), '$high\\abcdef');
      expect(idOf('{"id": "${u}d83d${u}zzzz"}'), isNull);
      expect(idOf('{"id": "${u}de00"}'), String.fromCharCode(0xDE00));
      for (final value in ['"', 'a', '"a', 'a"', '"a"b"', r'"\"', r'"\x"']) {
        expect(idOf('{"id": $value}'), isNull, reason: value);
      }
      for (final digits in [
        '12',
        '12g4',
        '123',
        '00:0',
        '00G0',
        '00`0',
        '00@0',
        '00/0',
      ]) {
        expect(idOf('{"id": "$u$digits"}'), isNull, reason: digits);
      }
    });
  });

  group('arguments', () {
    test('overlay layers are read with their IDs and sources', () {
      const json =
          '''[{"id": "route-casing", "type": "line", "source": "route"},
          {"source": "openmaptiles", "id": "water"},
          {"id": "bg", "type": "background"}]''';
      final read = overlayLayersOf(
        json,
        PlacementKind.belowLayer.index,
        'road',
      );
      expect(read, isNotNull);
      final layers = read!.layers;
      expect(layers, hasLength(3));
      expect(layers[0].id, 'route-casing');
      expect(layers[0].source, 'route');
      expect(
        layers[0].json,
        '{"id":"route-casing","type":"line","source":"route"}',
      );
      expect(layers[1].id, 'water');
      expect(layers[1].source, 'openmaptiles');
      expect(layers[2].id, 'bg');
      expect(layers[2].source, isEmpty);
      expect(read.placement, const Placement(PlacementKind.belowLayer, 'road'));
      // Other placements ignore the below layer ID.
      final onTop = overlayLayersOf('[]', PlacementKind.top.index, 'road');
      expect(onTop?.layers, isEmpty);
      expect(onTop?.placement, top);
      final labels = overlayLayersOf(
        '[]',
        PlacementKind.belowLabels.index,
        null,
      );
      expect(labels?.placement, belowLabels);
    });

    test('overlay layers reject invalid arguments', () {
      const one = '[{"id": "a", "source": "s"}]';
      final topKind = PlacementKind.top.index;
      final belowLayerKind = PlacementKind.belowLayer.index;
      expect(overlayLayersOf(one, topKind, null), isNotNull);
      expect(overlayLayersOf(one, -1, null), isNull);
      expect(overlayLayersOf(one, PlacementKind.values.length, null), isNull);
      expect(overlayLayersOf(one, belowLayerKind, null), isNull);
      expect(overlayLayersOf(one, belowLayerKind, ''), isNull);
      expect(overlayLayersOf('{}', topKind, null), isNull);
      // A layer that isn't a well-formed object.
      expect(
        overlayLayersOf('[{"id": "a" "source": "s"}]', topKind, null),
        isNull,
      );
      // No ID, an empty ID or an ID that isn't a string.
      expect(overlayLayersOf('[{"source": "s"}]', topKind, null), isNull);
      expect(overlayLayersOf('[{"id": ""}]', topKind, null), isNull);
      expect(overlayLayersOf('[{"id": 7}]', topKind, null), isNull);
      // The same ID twice.
      expect(
        overlayLayersOf(
          '[{"id": "a"}, {"id": "b"}, {"id": "a"}]',
          topKind,
          null,
        ),
        isNull,
      );
      // A source that isn't a string.
      expect(
        overlayLayersOf(
          '[{"id": "a", "source": {"type": "geojson"}}]',
          topKind,
          null,
        ),
        isNull,
      );
    });

    test('overlay layer properties are read as names and JSON values', () {
      expect(
        overlayLayerPropertiesOf(
          '{"line-color": "red", "filter": ["==", ["get", "a"], 1], "minzoom": 3}',
        ),
        [
          ('line-color', '"red"'),
          ('filter', '["==",["get","a"],1]'),
          ('minzoom', '3'),
        ],
      );
      expect(overlayLayerPropertiesOf('{}'), isEmpty);
      expect(overlayLayerPropertiesOf('[]'), isNull);
      expect(overlayLayerPropertiesOf('{"": 1}'), isNull);
      expect(overlayLayerPropertiesOf(r'{"a\x": 1}'), isNull);
    });

    test('overlay source arguments are checked', () {
      final data = Uint8List.fromList(utf8.encode('{}'));
      expect(invalidOverlaySource('s', false, '{}', null), isNull);
      expect(invalidOverlaySource('s', true, '{}', null), isNull);
      expect(invalidOverlaySource('s', true, '{}', data), isNull);
      expect(invalidOverlaySource('', false, '{}', null), isNotNull);
      expect(invalidOverlaySource('s', false, '', null), isNotNull);
      expect(invalidOverlaySource('s', false, '{}', data), isNotNull);
      expect(invalidOverlaySource('s', true, '{}', Uint8List(0)), isNotNull);
    });

    test('overlay image arguments are checked', () {
      final pixels = Uint8List(2 * 3 * 4)..fillRange(0, 24, 7);
      expect(validOverlayImage(pixels, 2, 3, 2), isTrue);
      expect(validOverlayImage(pixels, 3, 2, 1), isTrue);
      expect(validOverlayImage(pixels, 0, 3, 1), isFalse);
      expect(validOverlayImage(pixels, 2, 0, 1), isFalse);
      expect(validOverlayImage(pixels, -2, -3, 1), isFalse);
      expect(validOverlayImage(Uint8List(23), 2, 3, 1), isFalse);
      expect(validOverlayImage(pixels, 2, 3, 0), isFalse);
      expect(validOverlayImage(pixels, 2, 3, -1), isFalse);
      expect(validOverlayImage(pixels, 2, 3, double.nan), isFalse);
      expect(validOverlayImage(pixels, 2, 3, double.infinity), isFalse);
    });
  });
}
