import 'package:flutter/widgets.dart';

import 'map_texture_controller.dart';
import 'map_texture_controller_web.dart';

/// The platform view of the map's canvas element (design D454 of the
/// add-web-map change). Neither the element nor the view takes pointer
/// input, so the map's gesture recognizers and the widgets above it receive
/// it. Without [IgnorePointer], `flutter_map` received no taps over the map
/// in Chrome.
Widget? platformMapView(MapTextureController controller) =>
    controller is WebMapTextureController
    ? IgnorePointer(child: HtmlElementView(viewType: controller.viewType))
    : null;
