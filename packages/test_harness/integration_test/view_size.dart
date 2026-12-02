import 'dart:math' as math;
import 'dart:ui';

/// The logical size of the app's view, in whole logical pixels.
Size viewSize() {
  final view = PlatformDispatcher.instance.views.first;
  final size = view.physicalSize / view.devicePixelRatio;
  return Size(size.width.floorToDouble(), size.height.floorToDouble());
}

/// [size], limited to the app's view, so that a widget of that size isn't
/// constrained to a smaller one on a narrow screen.
Size fitView(Size size) {
  final view = viewSize();
  return Size(
    math.min(size.width, view.width),
    math.min(size.height, view.height),
  );
}
