// Covers `test/native/core/overlay_state_test.cpp`.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/texture/overlay/overlay.dart';
import 'package:mapigrade/src/texture/overlay/overlay_state.dart';

const style = StyleSnapshot(
  [
    StyleLayer('background', 'background'),
    StyleLayer('roads', 'line'),
    StyleLayer('labels', 'symbol'),
  ],
  {'openmaptiles'},
);

const top = Placement(PlacementKind.top);

Uint8List bytes(String text) => Uint8List.fromList(utf8.encode(text));

List<OverlayOp> setJsonSource(
  OverlayState state,
  int id,
  String sourceId, [
  String json = '{raster}',
]) => state.setSource(id, sourceId, SourceKind.json, json, null);

// [data] null keeps the source's data.
List<OverlayOp> setGeoJson(
  OverlayState state,
  int id,
  String sourceId,
  String? data, [
  String json = '{geojson}',
]) => state.setSource(
  id,
  sourceId,
  SourceKind.geoJson,
  json,
  data == null ? null : bytes(data),
);

// A layer whose JSON is its ID, or [json].
OverlayLayerSpec layer(String id, [String source = 's', String? json]) =>
    OverlayLayerSpec(id, source, json ?? id);

void setLayers(
  OverlayState state,
  int id,
  List<OverlayLayerSpec> layers, [
  Placement placement = top,
  OrderKey order = const OrderKey(),
]) {
  expect(state.setLayers(id, layers, placement, order), isEmpty);
}

List<OverlayOp> setImage(
  OverlayState state,
  int id,
  String imageId, [
  String pixels = 'p',
]) => state.setImage(
  id,
  imageId,
  OverlayImage(
    pixels: bytes(pixels),
    width: 1,
    height: 1,
    pixelRatio: 1,
    sdf: false,
  ),
);

String describe(OverlayOp op) => switch (op.kind) {
  OverlayOpKind.removeLayer => 'remove layer ${op.id}',
  OverlayOpKind.removeSource => 'remove source ${op.id}',
  OverlayOpKind.removeImage => 'remove image ${op.id}',
  OverlayOpKind.report => 'report ${op.failure.index} ${op.id}',
  OverlayOpKind.setImage => 'image ${op.id} ${utf8.decode(op.image!.pixels)}',
  OverlayOpKind.addSource => 'add source ${op.id} ${op.json}',
  OverlayOpKind.setSourceData => 'data ${op.id} ${utf8.decode(op.data!)}',
  OverlayOpKind.restoreFeatureState => 'restore ${op.id}',
  OverlayOpKind.addLayer => 'add layer ${op.id} ${op.json} before ${op.before}',
  OverlayOpKind.moveLayer => 'move layer ${op.id} before ${op.before}',
  OverlayOpKind.setLayerProperty => 'property ${op.id} ${op.name}=${op.json}',
};

List<String> ops(List<OverlayOp> ops) => ops.map(describe).toList();

List<String> planOps(OverlayPlan plan) => ops(plan.ops);

// The style after the plan's layer and source operations.
StyleSnapshot perform(StyleSnapshot style, OverlayPlan plan) {
  final layers = [...style.layers];
  final sources = {...style.sources};
  for (final op in plan.ops) {
    switch (op.kind) {
      case OverlayOpKind.removeLayer:
        layers.removeWhere((l) => l.id == op.id);
      case OverlayOpKind.addLayer || OverlayOpKind.moveLayer:
        layers.removeWhere((l) => l.id == op.id);
        final at = op.before.isEmpty
            ? layers.length
            : layers.indexWhere((l) => l.id == op.before);
        layers.insert(at, StyleLayer(op.id, 'line'));
      case OverlayOpKind.addSource:
        sources.add(op.id);
      case OverlayOpKind.removeSource:
        sources.remove(op.id);
      default:
    }
  }
  return StyleSnapshot(layers, sources);
}

List<String> ids(StyleSnapshot style) => [
  for (final layer in style.layers) layer.id,
];

// The version that the plan's operation on [id] names.
int versionOf(OverlayPlan plan, String id) => plan.ops
    .firstWhere(
      (op) => op.id == id && op.version != 0,
      orElse: () => OverlayOp(OverlayOpKind.report, id),
    )
    .version;

// Installs overlay 1 with the source "s" and the top layers "a" and "b" in
// [style], and returns the style after.
StyleSnapshot install(OverlayState state) {
  setJsonSource(state, 1, 's');
  setLayers(state, 1, [layer('a'), layer('b')]);
  state.styleLoaded();
  return perform(style, state.plan(style));
}

void main() {
  test('overlays need no style lists before a style loads', () {
    final state = OverlayState();
    setJsonSource(state, 1, 's');
    setLayers(state, 1, [layer('a')]);
    expect(state.needsStyleLists, isFalse);
    state.styleLoaded();
    expect(state.needsStyleLists, isTrue);
    state.styleListsRequested();
    expect(state.needsStyleLists, isFalse);
    state.markDirty();
    expect(state.needsStyleLists, isTrue);
  });

  test('overlays without work need no style lists', () {
    final state = OverlayState()..styleLoaded();
    expect(state.needsStyleLists, isFalse);
    expect(state.remove(7), isEmpty);
    expect(state.removeSource(7, 's'), isEmpty);
    expect(state.removeImage(7, 'i'), isEmpty);
    expect(state.setLayerProperties(7, 'a', '{}', const []), isEmpty);
    state.markDirty();
    expect(state.needsStyleLists, isFalse);
    expect(state.plan(style).ops, isEmpty);
  });

  group('application IDs', () {
    test('install adds the source, then the layers with their IDs', () {
      final state = OverlayState();
      expect(setJsonSource(state, 1, 'radar', '{raster}'), isEmpty);
      setLayers(state, 1, [
        layer('radar-low', 'radar'),
        layer('radar-high', 'radar'),
      ]);
      state.styleLoaded();
      final plan = state.plan(style);
      expect(planOps(plan), [
        'add source radar {raster}',
        'restore radar',
        'add layer radar-high radar-high before ',
        'add layer radar-low radar-low before radar-high',
      ]);
      for (final op in plan.ops) {
        if (op.kind == OverlayOpKind.addSource ||
            op.kind == OverlayOpKind.addLayer) {
          expect(op.overlayId, 1);
          expect(op.version, isNot(0));
        }
      }
      final after = perform(style, plan);
      expect(ids(after), [
        'background',
        'roads',
        'labels',
        'radar-low',
        'radar-high',
      ]);
      // Planned against the result, nothing is left to do.
      expect(state.plan(after).ops, isEmpty);
      expect(state.sourceKinds(), {'radar': SourceKind.json});
    });

    test('a source set again with the same JSON changes nothing', () {
      final state = OverlayState();
      final after = install(state);
      state.styleListsRequested();
      expect(setJsonSource(state, 1, 's'), isEmpty);
      expect(state.needsStyleLists, isFalse);
      // Data for a source that isn't a GeoJSON source is ignored.
      expect(
        state.setSource(1, 's', SourceKind.json, '{raster}', bytes('d')),
        isEmpty,
      );
      expect(state.needsStyleLists, isFalse);
      expect(state.plan(after).ops, isEmpty);
    });

    test('changed source JSON replaces the source and its layers', () {
      final state = OverlayState();
      var current = install(state);
      expect(setJsonSource(state, 1, 's', '{raster 2}'), isEmpty);
      expect(state.needsStyleLists, isTrue);
      var plan = state.plan(current);
      expect(planOps(plan), [
        'remove layer a',
        'remove layer b',
        'remove source s',
        'add source s {raster 2}',
        'restore s',
        'add layer b b before ',
        'add layer a a before b',
      ]);
      current = perform(current, plan);
      expect(ids(current), ['background', 'roads', 'labels', 'a', 'b']);
      // The kind changes with the same JSON.
      setGeoJson(state, 1, 's', 'd', '{raster 2}');
      plan = state.plan(current);
      expect(plan.ops, hasLength(8));
      // A source that is no longer a GeoJSON source gets no data.
      setJsonSource(state, 1, 's', '{raster 2}');
      expect(planOps(state.plan(perform(current, plan))), [
        'remove layer a',
        'remove layer b',
        'remove source s',
        'add source s {raster 2}',
        'restore s',
        'add layer b b before ',
        'add layer a a before b',
      ]);
    });
  });

  group('GeoJSON sources', () {
    test('a GeoJSON source is added, then gets its data', () {
      final state = OverlayState();
      expect(setGeoJson(state, 1, 's', 'd1'), isEmpty);
      setLayers(state, 1, [layer('a')]);
      state.styleLoaded();
      final plan = state.plan(style);
      expect(planOps(plan), [
        'add source s {geojson}',
        'restore s',
        'data s d1',
        'add layer a a before ',
      ]);
      final after = perform(style, plan);
      state.styleListsRequested();
      // New data of the installed source is set at once, with the source's
      // version.
      final now = setGeoJson(state, 1, 's', 'd2');
      expect(ops(now), ['data s d2']);
      expect(now.single.overlayId, 1);
      expect(now.single.version, versionOf(plan, 's'));
      expect(state.needsStyleLists, isFalse);
      expect(state.plan(after).ops, isEmpty);
      // No data keeps the data.
      expect(setGeoJson(state, 1, 's', null), isEmpty);
      expect(state.needsStyleLists, isFalse);
      expect(state.sourceKinds(), {'s': SourceKind.geoJson});
    });

    test('a GeoJSON source without data gets none', () {
      final state = OverlayState();
      setGeoJson(state, 1, 's', null);
      state.styleLoaded();
      expect(planOps(state.plan(style)), [
        'add source s {geojson}',
        'restore s',
      ]);
    });

    test('data before the source is installed waits for the plan', () {
      final state = OverlayState()..styleLoaded();
      expect(setGeoJson(state, 1, 's', 'd1'), isEmpty);
      expect(setGeoJson(state, 1, 's', 'd2'), isEmpty);
      expect(state.needsStyleLists, isTrue);
      final plan = state.plan(style);
      expect(planOps(plan), [
        'add source s {geojson}',
        'restore s',
        'data s d2',
      ]);
      final after = perform(style, plan);
      // Changed options and data: the data waits for the source's
      // replacement.
      state.styleListsRequested();
      expect(setGeoJson(state, 1, 's', 'd3', '{geojson 2}'), isEmpty);
      expect(state.needsStyleLists, isTrue);
      expect(planOps(state.plan(after)), [
        'remove source s',
        'add source s {geojson 2}',
        'restore s',
        'data s d3',
      ]);
    });

    test('changed GeoJSON options keep the data', () {
      final state = OverlayState()..styleLoaded();
      setGeoJson(state, 1, 's', 'd1');
      final after = perform(style, state.plan(style));
      setGeoJson(state, 1, 's', null, '{geojson 2}');
      expect(planOps(state.plan(after)), [
        'remove source s',
        'add source s {geojson 2}',
        'restore s',
        'data s d1',
      ]);
    });
  });

  group('source dependencies', () {
    test('layers of a style source are added without a source', () {
      final state = OverlayState();
      setLayers(state, 1, [layer('a', 'openmaptiles'), layer('bg', '')]);
      state.styleLoaded();
      expect(planOps(state.plan(style)), [
        'add layer bg bg before ',
        'add layer a a before bg',
      ]);
    });

    test('layers of a style source stay when another layer changes', () {
      final state = OverlayState();
      setLayers(state, 1, [layer('a', 'openmaptiles'), layer('bg', '')]);
      state.styleLoaded();
      final after = perform(style, state.plan(style));
      setLayers(state, 1, [layer('a', 'openmaptiles'), layer('bg', '', 'bg2')]);
      expect(planOps(state.plan(after)), [
        'remove layer bg',
        'add layer bg bg2 before ',
      ]);
      // The removed overlay's layers are all that is left to remove.
      state
        ..styleListsRequested()
        ..remove(1);
      expect(state.needsStyleLists, isTrue);
      // An overlay that the state doesn't have leaves the change pending.
      state.remove(9);
      expect(state.needsStyleLists, isTrue);
    });

    test('layers wait for the source of another overlay', () {
      final state = OverlayState();
      setLayers(state, 1, [layer('a', 'shared')]);
      state.styleLoaded();
      var plan = state.plan(style);
      expect(planOps(plan), ['report 1 shared']);
      expect(plan.ops.first.failure, OverlayFailure.sourceMissing);
      // Reported once.
      state.markDirty();
      expect(state.plan(style).ops, isEmpty);

      setJsonSource(state, 2, 'shared');
      plan = state.plan(style);
      expect(planOps(plan), [
        'add source shared {raster}',
        'restore shared',
        'add layer a a before ',
      ]);
      var current = perform(style, plan);
      expect(state.plan(current).ops, isEmpty);

      // The source leaves: the layer first, then the source.
      state.removeSource(2, 'shared');
      plan = state.plan(current);
      expect(planOps(plan), ['remove layer a', 'remove source shared']);
      current = perform(current, plan);
      expect(ids(current), ids(style));
      // The source returns: so does the layer.
      setJsonSource(state, 2, 'shared');
      expect(planOps(state.plan(current)), [
        'add source shared {raster}',
        'restore shared',
        'add layer a a before ',
      ]);
    });

    test('an overlay missing one source gets no layers', () {
      final state = OverlayState();
      setJsonSource(state, 1, 's');
      setLayers(state, 1, [
        layer('a', 's'),
        layer('b', 'other'),
        layer('c', 'more'),
      ]);
      state.styleLoaded();
      // The overlay's own source is added; the first missing source is
      // reported.
      expect(planOps(state.plan(style)), [
        'report 1 other',
        'add source s {raster}',
        'restore s',
      ]);
    });

    test('the source of an overlay that is not installed is not reported', () {
      final state = OverlayState();
      // Overlay 2 has the source, and a layer ID that the style has.
      setJsonSource(state, 2, 'shared');
      setLayers(state, 2, [layer('roads', 'shared')]);
      setLayers(state, 1, [layer('a', 'shared')]);
      state.styleLoaded();
      expect(planOps(state.plan(style)), ['report 0 roads']);
    });

    test('a source that another overlay installed is not a style source', () {
      final state = OverlayState();
      setJsonSource(state, 2, 'shared');
      setLayers(state, 1, [layer('a', 'shared')]);
      state.styleLoaded();
      final current = perform(style, state.plan(style));
      expect(current.sources, contains('shared'));
      // Overlay 2 leaves: the style's list still has its source, which
      // doesn't make the layer's source exist.
      // The removal of a source's overlay is reported at the next style load.
      state.remove(2);
      final plan = state.plan(current);
      expect(planOps(plan), ['remove layer a', 'remove source shared']);
      state.markDirty();
      expect(state.plan(perform(current, plan)).ops, isEmpty);
      state.styleLoaded();
      expect(planOps(state.plan(style)), ['report 1 shared']);
    });
  });

  group('ID collisions with the style', () {
    test('a layer ID of the style is a conflict', () {
      final state = OverlayState();
      setJsonSource(state, 1, 's');
      setLayers(state, 1, [layer('a'), layer('roads')]);
      setJsonSource(state, 2, 't');
      state.styleLoaded();
      var plan = state.plan(style);
      // Nothing of overlay 1 is added; overlay 2 is.
      expect(planOps(plan), [
        'report 0 roads',
        'add source t {raster}',
        'restore t',
      ]);
      expect(plan.ops.first.failure, OverlayFailure.idConflict);
      state.markDirty();
      expect(state.plan(perform(style, plan)).ops, isEmpty);
      // The next style has no such layer.
      state.styleLoaded();
      const other = StyleSnapshot([StyleLayer('background', 'background')], {});
      plan = state.plan(other);
      expect(planOps(plan), [
        'add source s {raster}',
        'restore s',
        'add source t {raster}',
        'restore t',
        'add layer roads roads before ',
        'add layer a a before roads',
      ]);
      // Its own layers in the style's list are no conflict.
      state.markDirty();
      expect(state.plan(perform(other, plan)).ops, isEmpty);
    });

    test('a source ID of the style is a conflict', () {
      final state = OverlayState();
      setJsonSource(state, 1, 'openmaptiles');
      setLayers(state, 1, [layer('a', 'openmaptiles')]);
      state.styleLoaded();
      expect(planOps(state.plan(style)), ['report 0 openmaptiles']);
    });

    test('a conflict after install removes the overlay', () {
      final state = OverlayState();
      final current = install(state);
      // The overlay gains a layer with an ID of the style.
      setLayers(state, 1, [layer('a'), layer('b'), layer('labels')]);
      expect(planOps(state.plan(current)), [
        'report 0 labels',
        'remove layer a',
        'remove layer b',
        'remove source s',
      ]);
    });
  });

  group('style images', () {
    test('images are checked once per style load after the sprites settle', () {
      final state = OverlayState();
      setImage(state, 1, 'pin');
      expect(state.takeImagesToCheck(), isEmpty);
      state
        ..setSpritesSettled(false)
        ..styleLoaded();
      expect(state.takeImagesToCheck(), isEmpty);
      state
        ..styleListsRequested()
        ..setSpritesSettled(false);
      expect(state.needsStyleLists, isFalse);
      state.setSpritesSettled(true);
      expect(state.needsStyleLists, isTrue);
      expect(state.takeImagesToCheck(), ['pin']);
      expect(state.takeImagesToCheck(), isEmpty);
      state.styleLoaded();
      expect(state.takeImagesToCheck(), ['pin']);
    });

    test('an overlay waits for its images to be checked', () {
      final state = OverlayState();
      setJsonSource(state, 1, 's');
      setLayers(state, 1, [layer('a')]);
      expect(setImage(state, 1, 'pin', 'p1'), isEmpty);
      state.styleLoaded();
      // Not asked for yet, then pending.
      expect(state.plan(style).ops, isEmpty);
      expect(state.takeImagesToCheck(), ['pin']);
      expect(state.plan(style).ops, isEmpty);
      state
        ..styleListsRequested()
        ..imageChecked('other', false);
      expect(state.needsStyleLists, isFalse);
      state.imageChecked('pin', false);
      expect(state.needsStyleLists, isTrue);
      final plan = state.plan(style);
      expect(planOps(plan), [
        'image pin p1',
        'add source s {raster}',
        'restore s',
        'add layer a a before ',
      ]);
      expect(plan.ops.first.overlayId, 1);
      expect(plan.ops.first.version, isNot(0));
      final current = perform(style, plan);
      expect(state.plan(current).ops, isEmpty);
      // The installed image isn't checked again.
      expect(state.takeImagesToCheck(), isEmpty);

      // New pixels of the installed image are set at once.
      state.styleListsRequested();
      final now = setImage(state, 1, 'pin', 'p2');
      expect(ops(now), ['image pin p2']);
      expect(state.needsStyleLists, isFalse);
      expect(state.plan(current).ops, isEmpty);

      // A second image: the overlay stays while the image is checked.
      expect(setImage(state, 1, 'flag', 'f'), isEmpty);
      expect(state.plan(current).ops, isEmpty);
      expect(state.takeImagesToCheck(), ['flag']);
      expect(state.plan(current).ops, isEmpty);
      state.imageChecked('flag', false);
      expect(planOps(state.plan(current)), ['image flag f']);

      state.removeImage(1, 'pin');
      expect(planOps(state.plan(current)), ['remove image pin']);
      // An image that the overlay doesn't have.
      state
        ..styleListsRequested()
        ..removeImage(1, 'pin');
      expect(state.needsStyleLists, isFalse);
    });

    test(
      'an overlay with something installed stays while an image is checked',
      () {
        final state = OverlayState()..styleLoaded();
        // Overlay 1 has a source; overlay 2 only layers of the style's
        // source; overlay 3 only an image.
        setJsonSource(state, 1, 's');
        setLayers(state, 2, [layer('a', 'openmaptiles')]);
        setImage(state, 3, 'pin');
        state
          ..takeImagesToCheck()
          ..imageChecked('pin', false);
        var current = perform(style, state.plan(style));
        expect(ids(current), ['background', 'roads', 'labels', 'a']);
        // Each gets an image that isn't checked yet: nothing is removed.
        setImage(state, 2, 'flag-2');
        setImage(state, 3, 'flag-3');
        expect(state.plan(current).ops, isEmpty);
        // An overlay with nothing installed waits.
        setJsonSource(state, 4, 't');
        setImage(state, 4, 'flag-4');
        expect(state.plan(current).ops, isEmpty);
        expect(state.takeImagesToCheck(), ['flag-2', 'flag-3', 'flag-4']);
        for (final id in ['flag-2', 'flag-3', 'flag-4']) {
          state.imageChecked(id, false);
        }
        expect(planOps(state.plan(current)), [
          'image flag-2 p',
          'image flag-3 p',
          'image flag-4 p',
          'add source t {raster}',
          'restore t',
        ]);
        // The image is all that is left to remove.
        for (final id in [1, 2, 4]) {
          state.remove(id);
        }
        state.removeImage(3, 'flag-3');
        current = perform(current, state.plan(current));
        state.remove(3);
        expect(state.needsStyleLists, isTrue);
        expect(planOps(state.plan(current)), ['remove image pin']);
      },
    );

    test('an image ID of the style is a conflict', () {
      final state = OverlayState();
      setJsonSource(state, 1, 's');
      setImage(state, 1, 'pin');
      state.styleLoaded();
      expect(state.takeImagesToCheck(), ['pin']);
      state.imageChecked('pin', true);
      expect(planOps(state.plan(style)), ['report 0 pin']);
      // The next style has no such image.
      state.styleLoaded();
      expect(state.takeImagesToCheck(), ['pin']);
      state.imageChecked('pin', false);
      expect(planOps(state.plan(style)), [
        'image pin p',
        'add source s {raster}',
        'restore s',
      ]);
    });

    test('the image of another overlay is not set at once', () {
      final state = OverlayState()..styleLoaded();
      setImage(state, 1, 'pin', 'p1');
      state
        ..takeImagesToCheck()
        ..imageChecked('pin', false);
      expect(planOps(state.plan(style)), ['image pin p1']);
      // Overlay 2 sets an image with the ID that overlay 1 installed.
      state.styleListsRequested();
      expect(setImage(state, 2, 'pin', 'p2'), isEmpty);
      expect(state.needsStyleLists, isTrue);
      expect(planOps(state.plan(style)), ['image pin p2']);
    });
  });

  group('layer changes', () {
    test('properties of an installed layer are set at once', () {
      final state = OverlayState();
      final current = install(state);
      state.styleListsRequested();
      final now = state.setLayerProperties(1, 'b', 'b2', const [
        ('line-color', '"red"'),
        ('minzoom', '3'),
      ]);
      expect(ops(now), ['property b line-color="red"', 'property b minzoom=3']);
      expect(now, hasLength(2));
      expect(now[0].overlayId, 1);
      expect(now[0].version, isNot(0));
      expect(now[0].version, now[1].version);
      // The layer isn't removed or added.
      expect(state.needsStyleLists, isFalse);
      state.markDirty();
      expect(state.plan(current).ops, isEmpty);
      // A style load adds the layer with its new JSON.
      state.styleLoaded();
      expect(planOps(state.plan(style)), [
        'add source s {raster}',
        'restore s',
        'add layer b b2 before ',
        'add layer a a before b',
      ]);
      // A layer that the overlay doesn't have.
      state.styleListsRequested();
      expect(
        state.setLayerProperties(1, 'z', 'z2', const [('a', '1')]),
        isEmpty,
      );
      expect(state.needsStyleLists, isFalse);
    });

    test('properties of a layer that is not installed wait for the plan', () {
      final state = OverlayState();
      setJsonSource(state, 1, 's');
      setLayers(state, 1, [layer('a')]);
      state
        ..styleLoaded()
        ..styleListsRequested();
      expect(
        state.setLayerProperties(1, 'a', 'a2', const [('p', '1')]),
        isEmpty,
      );
      expect(state.needsStyleLists, isTrue);
      final current = perform(style, state.plan(style));
      expect(ids(current), ['background', 'roads', 'labels', 'a']);

      // The layer is replaced, and before the plan runs its properties
      // change: the plan adds the layer with the last JSON.
      setLayers(state, 1, [layer('a', 's', 'a3')]);
      expect(
        state.setLayerProperties(1, 'a', 'a4', const [('p', '2')]),
        isEmpty,
      );
      expect(planOps(state.plan(current)), [
        'remove layer a',
        'add layer a a4 before ',
      ]);
    });

    test('a changed layer is replaced and the others stay', () {
      final state = OverlayState();
      var current = install(state);
      setLayers(state, 1, [layer('a', 's', 'a2'), layer('b')]);
      var plan = state.plan(current);
      expect(planOps(plan), ['remove layer a', 'add layer a a2 before b']);
      current = perform(current, plan);
      expect(ids(current), ['background', 'roads', 'labels', 'a', 'b']);

      // A layer leaves, one arrives.
      setLayers(state, 1, [layer('b'), layer('c')]);
      plan = state.plan(current);
      expect(planOps(plan), ['remove layer a', 'add layer c c before ']);
      current = perform(current, plan);
      expect(ids(current), ['background', 'roads', 'labels', 'b', 'c']);

      // The same layers: nothing to do.
      setLayers(state, 1, [layer('b'), layer('c')]);
      expect(state.plan(current).ops, isEmpty);
    });

    test('unchanged layers with a new placement are moved', () {
      final state = OverlayState();
      final current = install(state);
      setLayers(state, 1, [
        layer('a'),
        layer('b'),
      ], const Placement(PlacementKind.belowLayer, 'labels'));
      final plan = state.plan(current);
      expect(planOps(plan), [
        'move layer b before labels',
        'move layer a before b',
      ]);
      expect(ids(perform(current, plan)), [
        'background',
        'roads',
        'a',
        'b',
        'labels',
      ]);
    });

    test('overlays at one anchor are added in order', () {
      final state = OverlayState();
      setJsonSource(state, 1, 's');
      setLayers(state, 2, [layer('late')], top, const OrderKey(2));
      setLayers(state, 1, [layer('early')], top, const OrderKey(1));
      state.styleLoaded();
      expect(ids(perform(style, state.plan(style))), [
        'background',
        'roads',
        'labels',
        'early',
        'late',
      ]);
    });

    test('a missing anchor is reported once per style load', () {
      final state = OverlayState();
      setJsonSource(state, 1, 's');
      setLayers(state, 1, [
        layer('a'),
      ], const Placement(PlacementKind.belowLayer, 'gone'));
      state.styleLoaded();
      final plan = state.plan(style);
      expect(planOps(plan), [
        'report 2 gone',
        'add source s {raster}',
        'restore s',
        'add layer a a before ',
      ]);
      expect(plan.ops.first.failure, OverlayFailure.anchorMissing);
      final current = perform(style, plan);
      state.markDirty();
      expect(state.plan(current).ops, isEmpty);
      state.styleLoaded();
      expect(planOps(state.plan(style)).first, 'report 2 gone');
    });
  });

  group('removal', () {
    test('a removed overlay loses layers, then sources, then images', () {
      final state = OverlayState();
      setImage(state, 1, 'pin');
      var current = install(state);
      state
        ..takeImagesToCheck()
        ..imageChecked('pin', false);
      current = perform(current, state.plan(current));
      expect(ids(current), ['background', 'roads', 'labels', 'a', 'b']);
      state
        ..styleListsRequested()
        ..remove(1);
      expect(state.needsStyleLists, isTrue);
      final plan = state.plan(current);
      expect(planOps(plan), [
        'remove layer a',
        'remove layer b',
        'remove source s',
        'remove image pin',
      ]);
      current = perform(current, plan);
      expect(ids(current), ids(style));
      // Nothing is left to do or to remove.
      state.markDirty();
      expect(state.needsStyleLists, isFalse);
      expect(state.sourceKinds(), isEmpty);
    });

    test('a removed source is removed after its layers', () {
      final state = OverlayState();
      final current = install(state);
      state
        ..styleListsRequested()
        ..removeSource(1, 's');
      expect(state.needsStyleLists, isTrue);
      expect(planOps(state.plan(current)), [
        'remove layer a',
        'remove layer b',
        'remove source s',
      ]);
      // A source that the overlay doesn't have.
      state
        ..styleListsRequested()
        ..removeSource(1, 's');
      expect(state.needsStyleLists, isFalse);
    });

    test('a style load installs the overlays again', () {
      final state = OverlayState();
      install(state);
      state
        ..styleListsRequested()
        ..styleLoaded();
      expect(state.needsStyleLists, isTrue);
      expect(planOps(state.plan(style)), [
        'add source s {raster}',
        'restore s',
        'add layer b b before ',
        'add layer a a before b',
      ]);
    });

    test('a style load forgets what to remove', () {
      final state = OverlayState();
      install(state);
      state
        ..remove(1)
        ..styleLoaded();
      expect(state.needsStyleLists, isFalse);
      expect(state.plan(style).ops, isEmpty);
    });
  });

  group('rejections', () {
    test('a rejected overlay is removed until it changes', () {
      final state = OverlayState();
      setJsonSource(state, 1, 's');
      setLayers(state, 1, [layer('a'), layer('b')]);
      setJsonSource(state, 2, 't');
      state.styleLoaded();
      var plan = state.plan(style);
      var current = perform(style, plan);
      state.styleListsRequested();

      // MapLibre rejects the layer "b": reported once, with a new plan.
      final version = versionOf(plan, 'b');
      expect(state.rejected(1, 'b', version), isTrue);
      expect(state.needsStyleLists, isTrue);
      expect(state.rejected(1, 'b', version), isFalse);
      expect(state.rejected(1, 'a', versionOf(plan, 'a')), isFalse);
      // The overlay leaves the style, and the other overlay stays.
      plan = state.plan(current);
      expect(planOps(plan), [
        'remove layer a',
        'remove layer b',
        'remove source s',
      ]);
      current = perform(current, plan);
      state.markDirty();
      expect(state.plan(current).ops, isEmpty);

      // A change installs it again.
      setLayers(state, 1, [layer('a'), layer('b', 's', 'b2')]);
      plan = state.plan(current);
      expect(planOps(plan), [
        'add source s {raster}',
        'restore s',
        'add layer b b2 before ',
        'add layer a a before b',
      ]);
      expect(state.rejected(1, 'b', versionOf(plan, 'b')), isTrue);
    });

    test('a rejection of another version is ignored', () {
      final state = OverlayState();
      setJsonSource(state, 1, 's');
      setLayers(state, 1, [layer('a')]);
      setImage(state, 1, 'pin');
      state
        ..styleLoaded()
        ..takeImagesToCheck()
        ..imageChecked('pin', false);
      final plan = state.plan(style);
      final layerVersion = versionOf(plan, 'a');
      final sourceVersion = versionOf(plan, 's');
      final imageVersion = versionOf(plan, 'pin');
      expect(layerVersion, isNot(0));
      expect(sourceVersion, isNot(0));
      expect(imageVersion, isNot(0));
      state.styleListsRequested();
      // An overlay, an item or a version that the state doesn't have.
      expect(state.rejected(9, 'a', layerVersion), isFalse);
      expect(state.rejected(1, 'z', layerVersion), isFalse);
      expect(state.rejected(1, 'a', layerVersion + 100), isFalse);
      expect(state.rejected(1, 's', sourceVersion + 100), isFalse);
      expect(state.rejected(1, 'pin', imageVersion + 100), isFalse);
      expect(state.needsStyleLists, isFalse);
      // A source and an image are rejected as a layer is.
      expect(state.rejected(1, 's', sourceVersion), isTrue);
      setJsonSource(state, 1, 's', '{raster 2}');
      expect(state.rejected(1, 's', sourceVersion), isFalse);
      expect(state.rejected(1, 'pin', imageVersion), isTrue);
    });

    test('a style load ends a rejection', () {
      final state = OverlayState();
      setJsonSource(state, 1, 's');
      setLayers(state, 1, [layer('a')]);
      state.styleLoaded();
      var plan = state.plan(style);
      expect(state.rejected(1, 'a', versionOf(plan, 'a')), isTrue);
      state.styleLoaded();
      plan = state.plan(style);
      expect(planOps(plan), [
        'add source s {raster}',
        'restore s',
        'add layer a a before ',
      ]);
      // Rejected again after the style load: reported again.
      expect(state.rejected(1, 'a', versionOf(plan, 'a')), isTrue);
    });
  });
}
