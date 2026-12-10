import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'map_texture_controller.dart';
import 'platform_view.dart'
    if (dart.library.js_interop) 'platform_view_web.dart';

/// Displays the map of [controller] in a `Texture` widget that fills the
/// available space, or on web in a platform view of the map's canvas element.
///
/// The widget sends its logical size and the device pixel ratio to the
/// controller, so the map renders one pixel per physical pixel, and the
/// display's refresh rate, which decides when the map renders ahead.
///
/// With [slot], the view displays that display slot's texture, which the
/// caller has chosen with [MapTextureController.selectNewest]. Without it,
/// the view chooses the newest finished frame itself in each build and
/// displays the slot of [MapTextureController.selectedFrame], and rebuilds
/// when a frame has finished.
///
/// The view tells the controller that the map is hidden while Flutter
/// disables tickers for it, as for a route that an opaque route covers, or
/// while [Visibility.of] reports it as not visible, as for a child of an
/// [IndexedStack] that the stack doesn't show
/// ([MapTextureController.setHidden]).
class MapTextureView extends StatefulWidget {
  /// A view of the map of [controller].
  const MapTextureView({super.key, required this.controller, this.slot});

  /// The controller of the map that the view displays.
  final MapTextureController controller;

  /// The display slot to show, an index into
  /// [MapTextureController.textureIds], or null for the view to choose.
  final int? slot;

  @override
  State<MapTextureView> createState() => _MapTextureViewState();
}

class _MapTextureViewState extends State<MapTextureView> {
  StreamSubscription<FrameCamera>? _readyFrames;
  ValueListenable<TickerModeData>? _tickerMode;
  bool _visible = true;
  // The value last given to the controller, or null if none was.
  bool? _hidden;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerMode = TickerMode.getValuesNotifier(context);
    if (!identical(tickerMode, _tickerMode)) {
      _tickerMode?.removeListener(_updateHidden);
      _tickerMode = tickerMode..addListener(_updateHidden);
    }
    _visible = Visibility.of(context);
    _updateHidden();
  }

  @override
  void didUpdateWidget(MapTextureView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.controller, oldWidget.controller)) {
      _hidden = null;
      _updateHidden();
    }
    if (!identical(widget.controller, oldWidget.controller) ||
        (widget.slot == null) != (oldWidget.slot == null)) {
      _readyFrames?.cancel();
      _readyFrames = null;
      _listen();
    }
  }

  void _updateHidden() {
    final controller = widget.controller;
    if (controller.isDisposed) return;
    final hidden = !_tickerMode!.value.enabled || !_visible;
    if (hidden == _hidden) return;
    _hidden = hidden;
    controller.setHidden(hidden);
  }

  void _listen() {
    if (widget.slot != null || widget.controller.isDisposed) return;
    _readyFrames = widget.controller.readyFrames.listen((_) => setState(() {}));
  }

  @override
  void dispose() {
    _tickerMode?.removeListener(_updateHidden);
    _readyFrames?.cancel();
    super.dispose();
  }

  int _chooseSlot(MapTextureController controller) {
    if (!controller.isDisposed) controller.selectNewest();
    return controller.selectedFrame?.slot ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    if (!controller.isDisposed) {
      controller.setDisplayRefreshRate(View.of(context).display.refreshRate);
    }
    final slot = widget.slot ?? _chooseSlot(controller);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (size.isFinite && !size.isEmpty && !controller.isDisposed) {
          controller.resize(size, pixelRatio);
        }
        return platformMapView(controller) ??
            Texture(textureId: controller.textureIds[slot]);
      },
    );
  }
}
