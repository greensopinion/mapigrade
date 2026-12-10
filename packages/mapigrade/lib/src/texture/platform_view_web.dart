import 'package:flutter/widgets.dart';

import 'map_texture_controller.dart';
import 'map_texture_controller_web.dart';

/// The platform view of the map's canvas element (design D454 of the
/// add-web-map change). The element doesn't take pointer input, so the map's
/// gesture recognizers and the widgets above it receive it.
Widget? platformMapView(MapTextureController controller) =>
    controller is WebMapTextureController
    ? HtmlElementView(viewType: controller.viewType)
    : null;
