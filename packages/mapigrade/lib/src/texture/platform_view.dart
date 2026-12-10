import 'package:flutter/widgets.dart';

import 'map_texture_controller.dart';

/// The view of a map that displays without a texture, or null for a map that
/// displays a texture, as on the platforms other than web.
Widget? platformMapView(MapTextureController controller) => null;
