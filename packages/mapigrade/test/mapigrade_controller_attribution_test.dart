// Unit tests of MapigradeController.attribution on a fake map controller.
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/mapigrade_attribution.dart';
import 'package:mapigrade/src/mapigrade_controller.dart';
import 'package:mapigrade/src/overlay_host.dart';

import 'map/fake_map_controller.dart';

const _osm =
    '<a href="https://www.openstreetmap.org/copyright">&copy; OpenStreetMap contributors</a>';
final _osmEntry = MapigradeAttribution(
  '© OpenStreetMap contributors',
  link: Uri.parse('https://www.openstreetmap.org/copyright'),
);

void main() {
  late MapigradeController controller;
  late int notifications;

  setUp(() {
    controller = MapigradeController();
    notifications = 0;
    controller.attribution.addListener(() => notifications++);
  });

  void attach(Object owner, FakeMapController map) {
    bindControllerWithWorld(
      controller,
      owner,
      (_) => null,
      onConflict: (_) {},
      overlays: OverlayHost(report: (_) {}),
    );
    setControllerMap(controller, owner, map);
  }

  test('is empty while detached', () {
    expect(controller.attribution.value, isEmpty);
  });

  test('attaching to a map with attribution takes it, and notifies once '
      'after the lifecycle call', () async {
    final map = FakeMapController()..attributionTexts.value = [_osm];
    attach(Object(), map);
    expect(controller.attribution.value, [_osmEntry]);
    expect(notifications, 0);
    await pumpEventQueue();
    expect(notifications, 1);
  });

  test('follows the map and notifies only on change', () async {
    final map = FakeMapController();
    attach(Object(), map);
    await pumpEventQueue();
    expect(notifications, 0);

    map.attributionTexts.value = [_osm];
    expect(controller.attribution.value, [_osmEntry]);
    expect(notifications, 1);

    // Another text with the same entries changes nothing.
    map.attributionTexts.value = [_osm, _osm];
    expect(notifications, 1);

    map.attributionTexts.value = ['© Example Tiles', _osm];
    expect(controller.attribution.value, [
      const MapigradeAttribution('© Example Tiles'),
      _osmEntry,
    ]);
    expect(notifications, 2);
  });

  test('leaves out duplicate entries across sources', () {
    final map = FakeMapController()
      ..attributionTexts.value = [
        _osm,
        '<a href="https://a.example">A</a> $_osm',
        'A',
      ];
    attach(Object(), map);
    expect(controller.attribution.value, [
      _osmEntry,
      MapigradeAttribution('A', link: Uri.parse('https://a.example')),
      const MapigradeAttribution('A'),
    ]);
  });

  test('detaching empties the value, notifies, and stops following the '
      'map', () async {
    final owner = Object();
    final map = FakeMapController()..attributionTexts.value = [_osm];
    attach(owner, map);
    await pumpEventQueue();
    expect(notifications, 1);

    releaseController(controller, owner);
    expect(controller.attribution.value, isEmpty);
    await pumpEventQueue();
    expect(notifications, 2);

    map.attributionTexts.value = ['B'];
    expect(controller.attribution.value, isEmpty);
    expect(notifications, 2);
  });

  test('re-attaching takes the new map\'s attribution', () async {
    final first = Object();
    attach(first, FakeMapController()..attributionTexts.value = ['A']);
    releaseController(controller, first);
    final second = FakeMapController()..attributionTexts.value = ['B'];
    attach(Object(), second);
    expect(controller.attribution.value, [const MapigradeAttribution('B')]);
    await pumpEventQueue();
    expect(notifications, 1);
    second.attributionTexts.value = ['C'];
    expect(controller.attribution.value, [const MapigradeAttribution('C')]);
  });

  test('a detach and re-attach to the same attribution notifies '
      'nothing', () async {
    final first = Object();
    final map = FakeMapController()..attributionTexts.value = ['A'];
    attach(first, map);
    await pumpEventQueue();
    expect(notifications, 1);
    releaseController(controller, first);
    attach(Object(), map);
    await pumpEventQueue();
    expect(notifications, 1);
  });
}
