import 'package:flutter/widgets.dart';

/// An image that a `MapigradeStyleOverlay` adds to the style of a map, for
/// the `icon-image` of a `symbol` layer or a `fill-pattern` or
/// `line-pattern`.
///
/// Two images are equal when their providers are equal and their [sdf] is
/// equal.
@immutable
final class OverlayStyleImage {
  /// The first frame of [image], as a signed distance field when [sdf].
  const OverlayStyleImage(this.image, {this.sdf = false});

  /// Provides the image. The style overlay resolves it with the image
  /// configuration of its position in the widget tree, so an `AssetImage`
  /// chooses the variant for the device pixel ratio. The scale that the
  /// provider reports is the image's pixel ratio in the style: an image of
  /// 64 by 64 pixels with the scale 2 is drawn 32 logical pixels wide at an
  /// `icon-size` of 1.
  final ImageProvider image;

  /// Whether the image is a signed distance field, which a layer colors with
  /// `icon-color`.
  final bool sdf;

  @override
  bool operator ==(Object other) =>
      other is OverlayStyleImage && other.image == image && other.sdf == sdf;

  @override
  int get hashCode => Object.hash(image, sdf);

  @override
  String toString() => 'OverlayStyleImage($image, sdf: $sdf)';
}
